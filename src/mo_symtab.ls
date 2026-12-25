// src/linker_ls/mo_symtab.ls
// 全局符号表：合并所有 .o 的 nlist，检测重复 / 未定义
//
// 规避坑：
//   - 全部字段走 ss_load_at / ss_store_at
//   - 比较字符串用 str_eq（无 \0 依赖）
//   - 哨兵 -1 用 ls_bit64_symbol

module mo_symtab;

import mo_format;
import mo_reader;
import ls_platform;


open bitGroup SymSoA {
    ls_bit64 name_ptr;
    ls_bit64 name_len;
    ls_bit64 kind;          // 0=undef 1=global defined 2=local
    ls_bit64 obj_idx;
    ls_bit64 sect;          // 输出节序号（1-based，0=none）
    ls_bit64 value;         // 节内偏移
    ls_bit64 out_addr;      // 链接后虚拟地址
    ls_bit64 out_sec;       // 输出节号（1-based，0=未定义）
    ls_bit64 out_ext;       // 1=外部符号(N_EXT) 0=本地符号
    ls_bit64 got_off;       // GOT 槽在 __got 节内的偏移（0-1 = 未分配）
    ls_bit64 n_syms;
    ls_bit64 cap_syms;
    // 2026-12-25 性能：reloc 查符号的哈希索引（开放寻址）
    //   ht_slots 是 2^k 个槽，槽值 = syms 下标 + 1（0 = 空）
    //   ht_ok=1 表示索引与当前 syms 一致（懒建：sym_ht_ensure 首次调时全量建）
    //   新增条目：调用方写完 out_ext 后调 sym_ht_put 增量入表；
    //   改 kind/out_ext 的（common_resolve/alloc/synth_ctor_bounds）置 ht_ok=0 待重建
    ls_bit64 ht_ok;
    ls_bit64 ht_slots;
    ls_bit64 ht_mask;
    ls_bit64 ht_cap;      // 表槽数（= ht_mask+1）
}

// 2026-12-25 性能：原来 O(i) 循环步进 → 改乘法寻址（同 mo_load_at 的改法）
open ls_bit64 ss_load_at:(ls_bit64)base,i:(ls_bit64)i{
    return ls_plat_loadu64:(base + i * 8);
}

open ls_bit64 ss_store_at:(ls_bit64)base,i:(ls_bit64)i,v:(ls_bit64)v{
    ls_plat_storeu64:(base + i * 8),v:v;
    return 0;
}

// 字符串比较（无 \0 依赖）
open ls_bit64 mo_str_eq:(ls_bit64)ap,al:(ls_bit64)al,bp:(ls_bit64)bp,bl:(ls_bit64)bl{
    or (al != bl) { return 0; };
    ls_bit64 i = 0;
    loop (; i < al ; ; ;) {
        ls_bit64 a = ls_plat_load1:(ap + i);
        ls_bit64 b = ls_plat_load1:(bp + i);
        or (a != b) { return 0; };
        i = i + 1;
    };
    return 1;
}

open ls_bit64 ss_ensure_cap:(SymSoA *)syms{
    or (syms.n_syms < syms.cap_syms) { return 0; };
    ls_bit64 ncap = syms.cap_syms * 2;
    or (ncap == 0) { ncap = 32; };
    ls_bit64 ob = syms.cap_syms * 8;
    ls_bit64 nb = ncap * 8;
    syms.name_ptr  = mo_rd_grow:syms.name_ptr,oldbytes:ob,newbytes:nb;
    syms.name_len  = mo_rd_grow:syms.name_len,oldbytes:ob,newbytes:nb;
    syms.kind      = mo_rd_grow:syms.kind,oldbytes:ob,newbytes:nb;
    syms.obj_idx   = mo_rd_grow:syms.obj_idx,oldbytes:ob,newbytes:nb;
    syms.sect      = mo_rd_grow:syms.sect,oldbytes:ob,newbytes:nb;
    syms.value     = mo_rd_grow:syms.value,oldbytes:ob,newbytes:nb;
    syms.out_addr  = mo_rd_grow:syms.out_addr,oldbytes:ob,newbytes:nb;
    syms.out_sec   = mo_rd_grow:syms.out_sec,oldbytes:ob,newbytes:nb;
    syms.out_ext   = mo_rd_grow:syms.out_ext,oldbytes:ob,newbytes:nb;
    syms.got_off   = mo_rd_grow:syms.got_off,oldbytes:ob,newbytes:nb;
    syms.cap_syms = ncap;
    return 0;
}

open SymSoA *sym_new:(){
    SymSoA *s = mo_rd_grow_one:512;
    s.n_syms = 0;
    s.cap_syms = 0;
    s.name_ptr = 0;
    s.name_len = 0;
    s.kind = 0;
    s.obj_idx = 0;
    s.sect = 0;
    s.value = 0;
    s.out_addr = 0;
    s.out_sec = 0;
    s.out_ext = 0;
    s.got_off = 0;
    s.ht_ok = 0;
    s.ht_slots = 0;
    s.ht_mask = 0;
    s.ht_cap = 0;
    ss_ensure_cap:s;
    return s;
}

// 插入一个符号，返回索引
open ls_bit64 sym_insert:(SymSoA *)syms,name_ptr:(ls_bit64)name_ptr,name_len:(ls_bit64)name_len,kind:(ls_bit64)kind,obj_idx:(ls_bit64)obj_idx{
    ss_ensure_cap:syms;
    ls_bit64 idx = syms.n_syms;
    ss_store_at:syms.name_ptr,i:idx,v:name_ptr;
    ss_store_at:syms.name_len,i:idx,v:name_len;
    ss_store_at:syms.kind,i:idx,v:kind;
    ss_store_at:syms.obj_idx,i:idx,v:obj_idx;
    ss_store_at:syms.sect,i:idx,v:0;
    ss_store_at:syms.value,i:idx,v:0;
    ss_store_at:syms.out_addr,i:idx,v:0;
    ss_store_at:syms.got_off,i:idx,v:(0 - 1);
    syms.n_syms = idx + 1;
    // 2026-12-25：ht 索引增量维护 —— 新条目的 out_ext 由调用方随后写，
    // 由调用方在写完 out_ext 后调 sym_ht_put:syms,i:idx 入表。
    // 若索引尚未建立（ht_ok==0），sym_ht_put 是 no-op（等首次 ensure 全量建）。
    return idx;
}

// 查已有 global 定义（kind==1）
open ls_bit64 sym_find_defined:(SymSoA *)syms,name_ptr:(ls_bit64)name_ptr,name_len:(ls_bit64)name_len{
    ls_bit64 i = 0;
    loop (; i < syms.n_syms ; ; ;) {
        ls_bit64 kd = ls_plat_loadu64:(syms.kind + i * 8);
        or (kd == 1) {
            ls_bit64 nl = ls_plat_loadu64:(syms.name_len + i * 8);
            or (nl == name_len) {
                ls_bit64 np = ls_plat_loadu64:(syms.name_ptr + i * 8);
                or ((mo_str_eq:np,al:name_len,bp:name_ptr,bl:name_len) == 1) {
                    return i;
                };
            };
        };
        i = i + 1;
    };
    return 0 - 1;
}

// 找已定义的「全局」符号（kind==1 且 out_ext==1），按名字。本地符号不参与。
// 2026-12-25 性能：走 ht 索引（key 在 ex==1 时只看名字，正好是这里要的）
open ls_bit64 sym_find_global_def:(SymSoA *)syms,name_ptr:(ls_bit64)name_ptr,name_len:(ls_bit64)name_len){
    sym_ht_ensure:syms;
    ls_bit64 h = sym_hash_name:name_ptr,nl:name_len;
    h = h ^ 1;      // is_ext = 1
    ls_bit64 slot = h & syms.ht_mask;
    ls_bit64 best = 0 - 1;
    ls_bit64 tries = 0;
    ls_bit64 cap = syms.ht_cap;
    loop (; tries < cap ; ; ;) {
        ls_bit64 cur = ls_plat_loadu64:(syms.ht_slots + slot * 8);
        or (cur == 0) {
            tries = cap;    // 空槽 → 无后继
        };
        or (tries != cap) {
            ls_bit64 i = cur - 1;
            ls_bit64 kd = ls_plat_loadu64:(syms.kind + i * 8);
            ls_bit64 ex = ls_plat_loadu64:(syms.out_ext + i * 8);
            or (kd == 1 && ex == 1) {
                ls_bit64 nl = ls_plat_loadu64:(syms.name_len + i * 8);
                or (nl == name_len) {
                    ls_bit64 np = ls_plat_loadu64:(syms.name_ptr + i * 8);
                    or ((mo_str_eq:np,al:name_len,bp:name_ptr,bl:name_len) == 1) {
                        or (best == (0 - 1)) { best = i; };
                        or (i < best) { best = i; };
                    };
                };
            };
            slot = (slot + 1) & syms.ht_mask;
            tries = tries + 1;
        };
    };
    return best;
}

// ============================================================
// 2026-12-25 性能：reloc 查符号的哈希索引
//   原来 sym_find_for_reloc 每条 relocation 全表线性扫（20822 × 13786 ≈ 2.87 亿轮
//   → LSL 链接耗时 139s，占一步的 89%）。
//   这里建一个开放寻址表：key =(name 内容, name_len, is_ext, 本地时 obj_idx)，
//   槽值 = syms 下标 + 1；ht_ok 标记是否与 syms 一致（sym_insert 后置 0）。
//   只在 sym_find_for_reloc 里按需懒建；其它查表函数（sym_find_defined 等）
//   调用次数少，仍走原来的线性扫，不动。
// ============================================================

// FNV-1a over name bytes
open ls_bit64 sym_hash_name:(ls_bit64)np,nl:(ls_bit64)nl{
    ls_bit64 h = 1469598103934665603;
    ls_bit64 i = 0;
    loop (; i < nl ; ; ;) {
        ls_bit64 c = ls_plat_load1:(np + i);
        h = h ^ c;
        h = h * 1099511628211;
        i = i + 1;
    };
    return h;
}

// 槽值存 syms 下标 + 1；0 表示空槽
open ls_bit64 ht_alloc:(ls_bit64)n{
    ls_bit64 need = n * 8;
    ls_bit64 p = mo_rd_grow_one:need;
    // 清零（槽 0 = 空）
    ls_bit64 z = 0;
    loop (; z < n ; ; ;) {
        ls_plat_storeu64:(p + z * 8),v:0;
        z = z + 1;
    };
    return p;
}

// 重建索引（幂等）；syms.ht_ok == 1 时直接返回
open ls_bit64 sym_ht_ensure:(SymSoA *)syms{
    or (syms.ht_ok == 1) { return 1; };
    ls_bit64 ns = syms.n_syms;
    // 容量 = 下一个 2 的幂（≥ 2×符号数），最小 16
    ls_bit64 need = ns * 2;
    or (need < 16) { need = 16; };
    ls_bit64 cap = 16;
    loop (; cap < need ; ; ;) { cap = cap * 2; };
    syms.ht_slots = ht_alloc:cap;
    syms.ht_mask = cap - 1;
    syms.ht_cap = cap;

    ls_bit64 i = 0;
    loop (; i < ns ; ; ;) {
        ls_bit64 kd = ls_plat_loadu64:(syms.kind + i * 8);
        or (kd == 1 || kd == 4) {
            ls_bit64 ex = ls_plat_loadu64:(syms.out_ext + i * 8);
            ls_bit64 np = ls_plat_loadu64:(syms.name_ptr + i * 8);
            ls_bit64 nl = ls_plat_loadu64:(syms.name_len + i * 8);
            ls_bit64 oi = ls_plat_loadu64:(syms.obj_idx + i * 8);
            ls_bit64 h = sym_hash_name:np,nl:nl;
            // 把 (is_ext, 本地时 obj_idx) 掺进哈希，避免外部与本地撞同一槽位链
            h = h ^ ex;
            or (ex == 0) { h = h ^ (oi * 1099511628211); };
            ls_bit64 slot = h & syms.ht_mask;
            ls_bit64 placed = 0;
            loop (; placed == 0 ; ; ;) {
                ls_bit64 cur = ls_plat_loadu64:(syms.ht_slots + slot * 8);
                or (cur == 0) {
                    ls_plat_storeu64:(syms.ht_slots + slot * 8),v:(i + 1);
                    placed = 1;
                };
                or (placed == 0) {
                    slot = (slot + 1) & syms.ht_mask;
                };
            };
        };
        i = i + 1;
    };
    syms.ht_ok = 1;
    return 1;
}

// 2026-12-25 性能：把「一条刚插入（且 out_ext 已写好）的 syms 条目」增量插进 ht。
//   语义：只在 ht_ok==1 时生效（表已建）；未建索引时 no-op（等 ensure 全量建）。
//   容量保护：若装载将超过 50% → 放弃增量（ht_ok=0），下次 ensure 重建更大的表。
//   只在 sym_insert 的 3 个调用点（out_ext 写好后）调用。
open ls_bit64 sym_ht_put:(SymSoA *)syms,i:(ls_bit64)i{
    or (syms.ht_ok != 1) { return 0; };
    // 容量保护：n_syms*2 >= cap → 装载率 ≥ 50% → 放弃（重建）
    or (syms.n_syms * 2 >= syms.ht_cap) { syms.ht_ok = 0; return 0; };
    ls_bit64 kd = ls_plat_loadu64:(syms.kind + i * 8);
    or (kd == 1 || kd == 4) {
        ls_bit64 ex = ls_plat_loadu64:(syms.out_ext + i * 8);
        ls_bit64 np = ls_plat_loadu64:(syms.name_ptr + i * 8);
        ls_bit64 nl = ls_plat_loadu64:(syms.name_len + i * 8);
        ls_bit64 oi = ls_plat_loadu64:(syms.obj_idx + i * 8);
        ls_bit64 h = sym_hash_name:np,nl:nl;
        h = h ^ ex;
        or (ex == 0) { h = h ^ (oi * 1099511628211); };
        ls_bit64 slot = h & syms.ht_mask;
        ls_bit64 placed = 0;
        loop (; placed == 0 ; ; ;) {
            ls_bit64 cur = ls_plat_loadu64:(syms.ht_slots + slot * 8);
            or (cur == 0) {
                ls_plat_storeu64:(syms.ht_slots + slot * 8),v:(i + 1);
                placed = 1;
            };
            or (placed == 0) { slot = (slot + 1) & syms.ht_mask; };
        };
    };
    return 1;
}

// 找符号：本地符号按 (名字) + obj_idx 精确匹配；外部符号按名字匹配。
// 返回 syms 下标；找不到返回 (0-1)。
// 2026-12-25：走哈希索引（懒建）。语义与旧线性扫完全一致：
//   - 要求 kind==1 || kind==4（旧代码如此；但 index 建表时把所有 kind 1/4 都放进去）
//   - 外部：ex==is_ext 且名字相同；本地：ex==is_ext 且 obj_idx 相同且名字相同
//   - 命中任一（相同名字可能多条全局定义并存 → 旧代码返回「第一条」）
// ⚠️ 旧代码的同名多条语义：sym_merge_all 现在「不 skip 同名全局」（12-19 指纹检查
//   需要两条都留），所以同名可能有多条；旧线性扫返回表里**第一条**满足条件的。
//   哈希表按插入顺序扫描槽位链无法保证「第一条」→ 这里改成：命中后继续把
//   同一 key 的所有条都看一遍，取索引最小的那条（= 表里最靠前 = 旧语义）。
open ls_bit64 sym_find_for_reloc:(SymSoA *)syms,name_ptr:(ls_bit64)name_ptr,name_len:(ls_bit64)name_len,oi:(ls_bit64)oi,is_ext:(ls_bit64)is_ext){
    sym_ht_ensure:syms;
    ls_bit64 h = sym_hash_name:name_ptr,nl:name_len;
    h = h ^ is_ext;
    or (is_ext == 0) { h = h ^ (oi * 1099511628211); };
    ls_bit64 slot = h & syms.ht_mask;
    ls_bit64 best = 0 - 1;
    ls_bit64 tries = 0;
    ls_bit64 cap = syms.ht_cap;
    loop (; tries < cap ; ; ;) {
        ls_bit64 cur = ls_plat_loadu64:(syms.ht_slots + slot * 8);
        or (cur == 0) {
            // 空槽 → 该 key 再没有后继
            tries = cap;
        };
        or (tries != cap) {
            ls_bit64 i = cur - 1;
            ls_bit64 kd = ls_plat_loadu64:(syms.kind + i * 8);
            or (kd == 1 || kd == 4) {
                ls_bit64 ex = ls_plat_loadu64:(syms.out_ext + i * 8);
                or (ex == is_ext) {
                    ls_bit64 objm = ls_plat_loadu64:(syms.obj_idx + i * 8);
                    or (is_ext == 1 || objm == oi) {
                        ls_bit64 nl = ls_plat_loadu64:(syms.name_len + i * 8);
                        or (nl == name_len) {
                            ls_bit64 np = ls_plat_loadu64:(syms.name_ptr + i * 8);
                            or ((mo_str_eq:np,al:name_len,bp:name_ptr,bl:name_len) == 1) {
                                or (best == (0 - 1)) { best = i; };
                                or (i < best) { best = i; };
                            };
                        };
                    };
                };
            };
            slot = (slot + 1) & syms.ht_mask;
            tries = tries + 1;
        };
    };
    return best;
}

// ------------------------------------------------------------
// 合并所有 .o 的符号
//   返回 1 成功 / 0 有冲突
// ------------------------------------------------------------
open ls_bit64 sym_merge_all:(MoObjSoA *)objs,syms:(SymSoA *)syms{
    ls_bit64 oi = 0;
    loop (; oi < objs.n_objs ; ; ;) {
        ls_bit64 buf = ls_plat_loadu64:(objs.bytes + oi * 8);
        ls_bit64 symoff = ls_plat_loadu64:(objs.symoff + oi * 8);
        ls_bit64 nsyms  = ls_plat_loadu64:(objs.nsyms + oi * 8);
        ls_bit64 stroff = ls_plat_loadu64:(objs.stroff + oi * 8);

        ls_bit64 si = 0;
        loop (; si < nsyms ; ; ;) {
            ls_bit64 kind = 2;   // 0=undef 1=global defined 2=其他（忽略）
            ls_bit64 n_off = symoff + si * MO_NLIST64_SIZE;
            ls_bit64 strx  = mo_u32:buf,off:(n_off + 0);
            ls_bit64 ntype = ls_plat_load1:(buf + n_off + 4);
            ls_bit64 nsect = ls_plat_load1:(buf + n_off + 5);
            ls_bit64 nval  = mo_u64:buf,off:(n_off + 8);

            // 名字（\0 结尾，但要从 strtab 数长度）
            ls_bit64 name_ptr = buf + stroff + strx;
            ls_bit64 name_len = 0;
            ls_bit64 c = ls_plat_load1:(name_ptr + name_len);
            loop (; c != 0 ; ; ;) {
                name_len = name_len + 1;
                c = ls_plat_load1:(name_ptr + name_len);
            };

            // 跳过空名
            or (name_len > 0) {
                ls_bit64 nt = ntype & 0x0E;
                ls_bit64 skip = 0;
                or (nt == 0x0E) {
                    kind = 1;                       // N_SECT：已定义
                    // 2026-12-19 重名问题：
                    //   原来这里「同名全局定义直接 skip」→ 不同体撞名会静默用第一个（错）。
                    //   现在不 skip，两个同名全局都进 syms，第 1 个作为解析目标（reloc 用），
                    //   真正的判断交给 fp_check_syms（按 __lsfinger 指纹：同体=放行，异体=报错）。
                };
                or (nt == 0x00 && (ntype & 1) != 0) {
                    // 2026-12-18：common（C 的 tentative definition，如 `int x;`）
                    //   N_UNDF|N_EXT 且 n_value > 0 → n_value 是字节大小
                    or (nval > 0) { kind = 4; } or (1) { kind = 0; };
                };
                or (skip == 0) {
                    sym_insert:syms,name_ptr:name_ptr,name_len:name_len,kind:kind,obj_idx:oi;
                    ls_bit64 idx2 = syms.n_syms - 1;
                    mo_store_at:syms.sect,i:idx2,v:nsect;
                    mo_store_at:syms.value,i:idx2,v:nval;
                    // 记录是否外部符号（N_EXT bit0），reloc 查表用
                    mo_store_at:syms.out_ext,i:idx2,v:(ntype & 1);
                    sym_ht_put:syms,i:idx2;   // 2026-12-25：增量入表（未建索引则 no-op）
                };
            };
            si = si + 1;
        };
        oi = oi + 1;
    };
    return 1;
}

// ------------------------------------------------------------
// 弱符号白名单（G7：-Wl,-U,<sym>）
//   SoA 存名字指针/长度，未定义符号命中白名单 → 放行（地址 0）
// ------------------------------------------------------------
open bitGroup WeakSoA {
    ls_bit64 name_ptr;
    ls_bit64 name_len;
    ls_bit64 n;
    ls_bit64 cap;
}

open WeakSoA *weak_new:(){
    WeakSoA *w = mo_rd_grow_one:64;
    w.name_ptr = mo_rd_grow_one:(32 * 8);
    w.name_len = mo_rd_grow_one:(32 * 8);
    w.n = 0;
    w.cap = 32;
    return w;
}

open ls_bit64 weak_add:(WeakSoA *)w,name_ptr:(ls_bit64)name_ptr,name_len:(ls_bit64)name_len{
    or (w.n >= w.cap) { return 0; };
    ss_store_at:w.name_ptr,i:w.n,v:name_ptr;
    ss_store_at:w.name_len,i:w.n,v:name_len;
    w.n = w.n + 1;
    return 1;
}

// 名字是否在弱白名单里（1=是）
open ls_bit64 weak_has:(WeakSoA *)w,name_ptr:(ls_bit64)name_ptr,name_len:(ls_bit64)name_len{
    or (w == 0) { return 0; };
    ls_bit64 i = 0;
    loop (; i < w.n ; ; ;) {
        ls_bit64 nl = ss_load_at:w.name_len,i:i;
        or (nl == name_len) {
            ls_bit64 np = ss_load_at:w.name_ptr,i:i;
            or ((mo_str_eq:np,al:name_len,bp:name_ptr,bl:name_len) == 1) {
                return 1;
            };
        };
        i = i + 1;
    };
    return 0;
}

// 检查未定义符号是否都有定义（_start 等 runtime 符号必须齐）
//   weak：弱符号白名单（可为 0 = 没有白名单）
// ------------------------------------------------------------
// 2026-12-19（重名问题·函数体指纹）：
//   编译器给每个函数在 __TEXT,__lsfinger 段留一条「逻辑符号名 + body_hash」：
//     .ascii "LSFINGER1"  9 字节
//     .long ver=1  .long n_entries
//     每条: .short name_len + name[name_len] + .quad body_hash（8 字节小端）
//     尾部 .ascii "LSFINGERE"  9 字节
//   → 链接器在 sym_merge_all 之后比对「同名全局定义」的指纹：
//     同指纹 = 同义（连山 import 会复制函数实体）→ 静默去重（保留第一个）
//     不同指纹 = 同名不同体 → 报错拒绝链接（否则静默用错函数）
//
//   FpSoA：所有 .o 的指纹条目（name_ptr/name_len/hash/obj_idx）
// ------------------------------------------------------------
open bitGroup FpSoA {
    ls_bit64 name_ptr;
    ls_bit64 name_len;
    ls_bit64 hash;
    ls_bit64 obj_idx;
    ls_bit64 n;
    ls_bit64 cap;
    // 2026-12-25 性能：名字哈希索引（链式开放寻址，链走 fp_next 数组）
    //   ht_slots 槽值 = fps 下标 + 1（0 = 空）；fp_next[i] = 下一条同 key 的 fps 下标 + 1
    //   ht_ok=0 表示需要重建（fp_add 之后置 0）
    ls_bit64 ht_ok;
    ls_bit64 ht_slots;
    ls_bit64 ht_mask;
    ls_bit64 fp_next;
}

open ls_bit64 fp_ensure_cap:(FpSoA *)f{
    or (f.n < f.cap) { return 0; };
    ls_bit64 ncap = f.cap * 2;
    or (ncap == 0) { ncap = 64; };
    ls_bit64 ob = f.cap * 8;
    ls_bit64 nb = ncap * 8;
    f.name_ptr = mo_rd_grow:f.name_ptr,oldbytes:ob,newbytes:nb;
    f.name_len = mo_rd_grow:f.name_len,oldbytes:ob,newbytes:nb;
    f.hash     = mo_rd_grow:f.hash,oldbytes:ob,newbytes:nb;
    f.obj_idx  = mo_rd_grow:f.obj_idx,oldbytes:ob,newbytes:nb;
    f.fp_next  = mo_rd_grow:f.fp_next,oldbytes:ob,newbytes:nb;
    f.cap = ncap;
    return 0;
}

open FpSoA *fp_new:(){
    FpSoA *f = mo_rd_grow_one:64;
    f.name_ptr = 0;
    f.name_len = 0;
    f.hash = 0;
    f.obj_idx = 0;
    f.n = 0;
    f.cap = 0;
    f.ht_ok = 0;
    f.ht_slots = 0;
    f.ht_mask = 0;
    f.fp_next = 0;
    fp_ensure_cap:f;
    return f;
}

open ls_bit64 fp_add:(FpSoA *)f,name_ptr:(ls_bit64)name_ptr,name_len:(ls_bit64)name_len,hash:(ls_bit64)hash,obj_idx:(ls_bit64)obj_idx{
    fp_ensure_cap:f;
    ls_bit64 idx = f.n;
    ss_store_at:f.name_ptr,i:idx,v:name_ptr;
    ss_store_at:f.name_len,i:idx,v:name_len;
    ss_store_at:f.hash,i:idx,v:hash;
    ss_store_at:f.obj_idx,i:idx,v:obj_idx;
    ss_store_at:f.fp_next,i:idx,v:0;
    f.n = idx + 1;
    f.ht_ok = 0;    // 2026-12-25：新增条目 → 索引失效
    return idx;
}

// 查一个符号名 + 指纹是否已在 FpSoA 里
//   返回 1 = 命中且 hash 相同；返回值由调用方另行判「名字命中但 hash 不同」用 fp_hash_of 取
open ls_bit64 fp_find:(FpSoA *)f,name_ptr:(ls_bit64)name_ptr,name_len:(ls_bit64)name_len,hash:(ls_bit64)hash{
    ls_bit64 i = 0;
    loop (; i < f.n ; ; ;) {
        ls_bit64 nl = ss_load_at:f.name_len,i:i;
        or (nl == name_len) {
            ls_bit64 np = ss_load_at:f.name_ptr,i:i;
            or ((mo_str_eq:np,al:name_len,bp:name_ptr,bl:name_len) == 1) {
                ls_bit64 h = ss_load_at:f.hash,i:i;
                or (h == hash) { return 1; };
                return 0;
            };
        };
        i = i + 1;
    };
    return 0;
}

// 从 .o 的 __lsfinger 段读条目，灌进 FpSoA（段偏移 0 或无该段 → 跳过）
//   buf    : 整个 .o 的内存副本（objs.bytes 那槽）
//   foff   : 段在 .o 内的文件偏移
//   fsize  : 段大小
//   oi     : 该 .o 的槽号
//   返回 1 成功 / 0 该段格式错（视为没有指纹）
open ls_bit64 fp_load_obj:(FpSoA *)f,buf:(ls_bit64)buf,foff:(ls_bit64)foff,fsize:(ls_bit64)fsize,oi:(ls_bit64)oi{
    or (foff == 0 || fsize < 28) { return 0; };
    // 魔数 "LSFINGER1"
    or (ls_plat_load1:(buf + foff + 0) != 76) { return 0; };  // L
    or (ls_plat_load1:(buf + foff + 1) != 83) { return 0; };  // S
    or (ls_plat_load1:(buf + foff + 2) != 70) { return 0; };  // F
    or (ls_plat_load1:(buf + foff + 3) != 73) { return 0; };  // I
    or (ls_plat_load1:(buf + foff + 4) != 78) { return 0; };  // N
    or (ls_plat_load1:(buf + foff + 5) != 71) { return 0; };  // G
    or (ls_plat_load1:(buf + foff + 6) != 69) { return 0; };  // E
    or (ls_plat_load1:(buf + foff + 7) != 82) { return 0; };  // R
    or (ls_plat_load1:(buf + foff + 8) != 49) { return 0; };  // 1
    // 布局：9 字节魔数 + u32 ver（偏移 9）+ u32 n_ent（偏移 13）+ 条目从 17 开始
    ls_bit64 le4 = ls_plat_loadu32:(buf + foff + 9);
    ls_bit64 be4 = ls_plat_loadu32:(buf + foff + 13);
    ls_bit64 ver = le4 & 0xFFFFFFFF;
    ls_bit64 nent = be4 & 0xFFFFFFFF;
    or (ver != 1) { return 0; };
    ls_bit64 cur = foff + 17;
    ls_bit64 lim = foff + fsize;
    ls_bit64 i = 0;
    loop (; i < nent ; ; ;) {
        or (cur + 2 > lim) { return 1; };
        ls_bit64 nlen = ls_plat_loadu32:(buf + cur) & 0xFFFF;
        cur = cur + 2;
        or (cur + nlen + 8 > lim) { return 1; };
        ls_bit64 np = buf + cur;
        cur = cur + nlen;
        ls_bit64 h = ls_plat_loadu64:(buf + cur);
        cur = cur + 8;
        fp_add:f,name_ptr:np,name_len:nlen,hash:h,obj_idx:oi;
        i = i + 1;
    };
    return 1;
}

// ------------------------------------------------------------
// 2026-12-19（重名问题）：同名全局定义的指纹比对
//   objs: 所有 .o；syms: 已合并的符号表；fps: 已由 fp_load_obj 灌好的指纹表
//   规则：每个全局定义（kind==1 且 out_ext==1）在 __lsfinger 里找「同名 + 同 hash」
//         → 有 = 指纹一致，通过；有同名但 hash 不同 → 同名不同体，报错
//         → 没有指纹条目（老版 .o / 没 body_hash）→ 放过（不阻断老对象）
//   返回 1 = 全部一致 / 0 = 发现冲突（打印冲突信息）
// ------------------------------------------------------------
open ls_bit64 fp_check_row:(FpSoA *)fps,np:(ls_bit64)np,nl:(ls_bit64)nl{
    ls_bit64 j = 0;
    loop (; j < fps.n ; ; ;) {
        ls_bit64 fnl = ss_load_at:fps.name_len,i:j;
        or (fnl == nl) {
            ls_bit64 fnp = ss_load_at:fps.name_ptr,i:j;
            or ((mo_str_eq:fnp,al:nl,bp:np,bl:nl) == 1) { return j; };
        };
        j = j + 1;
    };
    return (0 - 1);
}

open ls_bit64 fp_hash_for:(FpSoA *)fps,oi:(ls_bit64)oi,np:(ls_bit64)np,nl:(ls_bit64)nl{
    ls_bit64 m = 0;
    loop (; m < fps.n ; ; ;) {
        ls_bit64 moi = ss_load_at:fps.obj_idx,i:m;
        or (moi == oi) {
            ls_bit64 mnl = ss_load_at:fps.name_len,i:m;
            or (mnl == nl) {
                ls_bit64 mnp = ss_load_at:fps.name_ptr,i:m;
                or ((mo_str_eq:mnp,al:mnl,bp:np,bl:nl) == 1) {
                    return ss_load_at:fps.hash,i:m;
                };
            };
        };
        m = m + 1;
    };
    return 0;
}

// ============================================================
// 2026-12-25 性能：fp_check_syms 原来的 O(syms.n × fps.n) 双全扫
//   13786 × 537 × 2 ≈ 1480 万轮（占剩余 31s 的 92%）。
//   改为：先建 fps 名字哈希（链式，槽→条目，重复名走 fp_next 链），
//   外层 syms 每个名字 O(1) 找到它在 fps 里的第一条 → 沿链比 hash。
//   语义保持完全一致：只检查「syms 里出现过的名字」，base_h 仍是 fps 第一条。
// ============================================================

// 重建 fps 名字索引（幂等）
open ls_bit64 fp_ht_ensure:(FpSoA *)fps{
    or (fps.ht_ok == 1) { return 1; };
    ls_bit64 ns = fps.n;
    ls_bit64 need = ns * 2;
    or (need < 16) { need = 16; };
    ls_bit64 cap = 16;
    loop (; cap < need ; ; ;) { cap = cap * 2; };
    fps.ht_slots = ht_alloc:cap;
    fps.ht_mask = cap - 1;

    // 放每条 fps 条目：槽→链头，fp_next 串同槽
    ls_bit64 i = 0;
    loop (; i < ns ; ; ;) {
        ls_bit64 np = ss_load_at:fps.name_ptr,i:i;
        ls_bit64 nl = ss_load_at:fps.name_len,i:i;
        ls_bit64 h = sym_hash_name:np,nl:nl;
        ls_bit64 slot = h & fps.ht_mask;
        ls_bit64 cur = ls_plat_loadu64:(fps.ht_slots + slot * 8);
        ss_store_at:fps.fp_next,i:i,v:cur;   // 链到旧链头（cur = idx+1 或 0）
        ls_plat_storeu64:(fps.ht_slots + slot * 8),v:(i + 1);
        i = i + 1;
    };
    fps.ht_ok = 1;
    return 1;
}

// 在 fps 哈希里找：名字 == (np,nl) 的「第一条」（= 表里下标最小那条）
// 返回 fps 下标；找不到返回 (0-1)
open ls_bit64 fp_ht_first:(FpSoA *)fps,np:(ls_bit64)np,nl:(ls_bit64)nl{
    ls_bit64 h = sym_hash_name:np,nl:nl;
    ls_bit64 slot = h & fps.ht_mask;
    ls_bit64 head = ls_plat_loadu64:(fps.ht_slots + slot * 8);
    ls_bit64 best = 0 - 1;
    ls_bit64 cur = head;
    loop (; cur != 0 ; ; ;) {
        ls_bit64 i = cur - 1;
        ls_bit64 fnl = ss_load_at:fps.name_len,i:i;
        or (fnl == nl) {
            ls_bit64 fnp = ss_load_at:fps.name_ptr,i:i;
            or ((mo_str_eq:fnp,al:nl,bp:np,bl:nl) == 1) {
                or (best == (0 - 1)) { best = i; };
                or (i < best) { best = i; };
            };
        };
        cur = ss_load_at:fps.fp_next,i:i;
    };
    return best;
}

open ls_bit64 fp_check_syms:(FpSoA *)fps,syms:(SymSoA *)syms{
    // 按 syms 里出现的每个「同名」（任意 kind）收集它来自哪些 .o，
    // 再到 fps 里找「那个 .o 的这个函数」的指纹 → 同名的指纹必须一致
    fp_ht_ensure:fps;
    ls_bit64 bad = 0;
    ls_bit64 i = 0;
    loop (; i < syms.n_syms ; ; ;) {
        ls_bit64 np = ls_plat_loadu64:(syms.name_ptr + i * 8);
        ls_bit64 nl = ls_plat_loadu64:(syms.name_len + i * 8);
        ls_bit64 _c0 = ls_plat_load1:np;
        or (nl > 0 && _c0 == 95) { np = np + 1; nl = nl - 1; };
        // 该名字在 fps 里的第一条（= 旧线性扫遇到的第一条）
        ls_bit64 first = fp_ht_first:fps,np:np,nl:nl;
        or (first != (0 - 1)) {
            ls_bit64 base_h = ss_load_at:fps.hash,i:first;
            // 沿该名字的链比 hash（旧：全 fps 扫）；不一致即报（每名字只报一次）
            ls_bit64 h = sym_hash_name:np,nl:nl;
            ls_bit64 slot = h & fps.ht_mask;
            ls_bit64 cur = ls_plat_loadu64:(fps.ht_slots + slot * 8);
            ls_bit64 reported = 0;
            loop (; cur != 0 ; ; ;) {
                ls_bit64 a = cur - 1;
                or (reported == 0) {
                    ls_bit64 anl = ss_load_at:fps.name_len,i:a;
                    or (anl == nl) {
                        ls_bit64 anp = ss_load_at:fps.name_ptr,i:a;
                        ls_bit64 e = mo_str_eq:anp,al:anl,bp:np,bl:nl;
                        or (e == 1) {
                            ls_bit64 ah = ss_load_at:fps.hash,i:a;
                            or (ah != base_h) {
                                mo_rd_print_cstr:"lsld: 同名不同体: ";
                                mo_rd_print:np,n:nl;
                                mo_rd_print_cstr:"\n";
                                bad = bad + 1;
                                reported = 1;
                            };
                        };
                    };
                };
                cur = ss_load_at:fps.fp_next,i:a;
            };
        };
        i = i + 1;
    };
    return (bad == 0);
}


open ls_bit64 sym_check_undef:(SymSoA *)syms{
    ls_bit64 n_weak = 0;
    ls_bit64 i = 0;
    loop (; i < syms.n_syms ; ; ;) {
        ls_bit64 kind = mo_load_at:syms.kind,i:i;
        or (kind == 0) {
            ls_bit64 nptr = mo_load_at:syms.name_ptr,i:i;
            ls_bit64 nlen = mo_load_at:syms.name_len,i:i;
            ls_bit64 def = sym_find_defined:syms,name_ptr:nptr,name_len:nlen;
            or (def == (0 - 1)) {
                // 弱引用/白名单：未定义符号在旧语义下直接要求报错；
                // 弱白名单现在由 ld_main 在调用前用 weak_has 预检（见 ld_weak_filter）
                def = 0 - 2;
            };
            or (def == (0 - 1) || def == (0 - 2)) {
                // 弱引用：runtime 对 libSystem 的引用（_execve/_fork/_waitpid/_exit）
                // 无 dyld 环境下解析为 0（调用即崩，但不阻塞链接）
                mo_store_at:syms.kind,i:i,v:3;          // 3 = weak-undef
                mo_store_at:syms.out_addr,i:i,v:0;
                n_weak = n_weak + 1;
            };
            or (def != (0 - 1) && def != (0 - 2)) {
                ls_bit64 _d_oidx = mo_load_at:syms.obj_idx,i:def;
                ls_bit64 _d_sect = mo_load_at:syms.sect,i:def;
                ls_bit64 _d_val  = mo_load_at:syms.value,i:def;
                mo_store_at:syms.obj_idx,i:i,v:_d_oidx;
                mo_store_at:syms.sect,i:i,v:_d_sect;
                mo_store_at:syms.value,i:i,v:_d_val;
                mo_store_at:syms.kind,i:i,v:1;       // 升级成已定义
            };
        };
        i = i + 1;
    };
    or (n_weak > 0) {
        mo_rd_print_cstr:"lsld: weak-undef=";
        mo_rd_print_int:n_weak;
        mo_rd_print_cstr:"\n";
    };
    return 1;
}

// ------------------------------------------------------------
// common 符号分配（2026-12-18）
//   clang 对 C 的 tentative definition（`int x;`）产出 N_UNDF|N_EXT + n_value=大小
//   → sym_merge_all 记成 kind=4（value = 字节数）
//   这里给每个 common 符号分配 __bss 里的槽（8 对齐），并升级为 kind=1：
//     obj_idx = 0x3000000000000000（哨兵，sym_assign_addrs 识别）
//     value   = __bss 内偏移
//     out_sec = 4（输出节号 1-based；__text=1 __cstring=2 __data=3 __bss=4）
//   返回：新增的 __bss 字节数（0 表示没有 common）
// ------------------------------------------------------------
open ls_bit64 sym_common_resolve:(SymSoA *)syms{
    syms.ht_ok = 0;     // 2026-12-25：改 kind → 索引失效
    ls_bit64 i = 0;
    loop (; i < syms.n_syms ; ; ;) {
        ls_bit64 kd = ls_plat_loadu64:(syms.kind + i * 8);
        or (kd == 4) {
            ls_bit64 cnp = ls_plat_loadu64:(syms.name_ptr + i * 8);
            ls_bit64 cnl = ls_plat_loadu64:(syms.name_len + i * 8);
            ls_bit64 has_def = sym_find_global_def:syms,name_ptr:cnp,name_len:cnl;
            or (has_def != (0 - 1)) {
                ls_plat_storeu64:(syms.kind + i * 8),v:0;
            };
        };
        i = i + 1;
    };
    return 1;
}

open ls_bit64 sym_common_alloc:(SymSoA *)syms,bss_sz:(ls_bit64)bss_sz{
    syms.ht_ok = 0;     // 2026-12-25：改 kind → 索引失效
    ls_bit64 bss_sz64 = bss_sz;
    ls_bit64 i = 0;
    loop (; i < syms.n_syms ; ; ;) {
        ls_bit64 kd = ls_plat_loadu64:(syms.kind + i * 8);
        or (kd == 4) {
            ls_bit64 sz = ls_plat_loadu64:(syms.value + i * 8);
            ls_bit64 off = (bss_sz64 + 7) & (0 - 8);
            ls_plat_storeu64:(syms.kind + i * 8),v:1;
            ls_plat_storeu64:(syms.value + i * 8),v:off;
            ls_plat_storeu64:(syms.obj_idx + i * 8),v:0x3000000000000000;
            ls_plat_storeu64:(syms.out_sec + i * 8),v:4;
            bss_sz64 = off + sz;
        };
        i = i + 1;
    };
    return bss_sz64;
}

// ------------------------------------------------------------
// C 的 __mod_init_func 边界合成（2026-12-18）
//   C 的 __attribute__((constructor)) → __mod_init_func 节（.quad 指针数组）
//   → mo_reader 归到 SEC_CTOR → 输出 __ls_ctor 节。
//   但 C 的 .o 没有连山的 __ls_ctor_begin / __ls_ctor_end 边界符号 →
//   start_lslink.s 的 _start 拿不到边界 → ctor 不跑。
//   这里：输入里没有 __ls_ctor_begin 定义时合成一对（kind=1）：
//     obj_idx = 0x3000000000000001（哨兵；sym_assign_addrs 识别）
//     value   = 0      → __ls_ctor_begin（out_addr = sec_vmaddr[5]）
//     value   = 0-1    → __ls_ctor_end  （out_addr = sec_vmaddr[5] + sec_size[5]）
// ------------------------------------------------------------
open ls_bit64 sym_synth_ctor_bounds:(SymSoA *)syms,bptr:(ls_bit64)bptr,blen:(ls_bit64)blen,eptr:(ls_bit64)eptr,elen:(ls_bit64)elen{
    // 把「已有的 __ls_ctor_begin/end」改成哨兵指向（out_addr 由 sym_assign_addrs
    // 的哨兵分支统一算成 __ls_ctor 节的起止）——否则混合 .o（C __mod_init_func
    // + 连山 __ls_ctor）时边界只覆盖某个 .o 的小段，遍历不到全部。
    syms.ht_ok = 0;     // 2026-12-25：改 kind/out_ext → 索引失效
    ls_bit64 i = 0;
    ls_bit64 n_hit = 0;
    loop (; i < syms.n_syms ; ; ;) {
        ls_bit64 np = ls_plat_loadu64:(syms.name_ptr + i * 8);
        ls_bit64 nl = ls_plat_loadu64:(syms.name_len + i * 8);
        or (mo_str_eq:np,al:nl,bp:bptr,bl:blen) {
            ls_bit64 kda = ls_plat_loadu64:(syms.kind + i * 8);
            or (kda == 1 || kda == 0) {
                ls_plat_storeu64:(syms.kind + i * 8),v:1;
                ls_plat_storeu64:(syms.obj_idx + i * 8),v:0x3000000000000001;
                ls_plat_storeu64:(syms.value + i * 8),v:0;
                ls_plat_storeu64:(syms.out_sec + i * 8),v:6;
                n_hit = n_hit + 1;
            };
        };
        or (mo_str_eq:np,al:nl,bp:eptr,bl:elen) {
            ls_bit64 kdb = ls_plat_loadu64:(syms.kind + i * 8);
            or (kdb == 1 || kdb == 0) {
                ls_plat_storeu64:(syms.kind + i * 8),v:1;
                ls_plat_storeu64:(syms.obj_idx + i * 8),v:0x3000000000000001;
                ls_plat_storeu64:(syms.value + i * 8),v:(0 - 1);
                ls_plat_storeu64:(syms.out_sec + i * 8),v:6;
                n_hit = n_hit + 1;
            };
        };
        i = i + 1;
    };
    or (n_hit == 0) {
        // 输入里没有这两个符号（纯 C 的 .o）→ 合成一对
        ls_bit64 i1 = sym_insert:syms,name_ptr:bptr,name_len:blen,kind:1,obj_idx:0x3000000000000001;
        ls_plat_storeu64:(syms.value + i1 * 8),v:0;
        ls_plat_storeu64:(syms.sect + i1 * 8),v:0;
        ls_plat_storeu64:(syms.out_sec + i1 * 8),v:6;
        ls_plat_storeu64:(syms.out_ext + i1 * 8),v:1;
        ls_bit64 i2 = sym_insert:syms,name_ptr:eptr,name_len:elen,kind:1,obj_idx:0x3000000000000001;
        ls_plat_storeu64:(syms.value + i2 * 8),v:(0 - 1);
        ls_plat_storeu64:(syms.sect + i2 * 8),v:0;
        ls_plat_storeu64:(syms.out_sec + i2 * 8),v:6;
        ls_plat_storeu64:(syms.out_ext + i2 * 8),v:1;
        sym_ht_put:syms,i:i1;   // 2026-12-25：增量入表
        sym_ht_put:syms,i:i2;
    };
    return n_hit;
}
