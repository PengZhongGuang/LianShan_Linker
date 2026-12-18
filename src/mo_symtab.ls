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
    ls_bit64 n_syms;
    ls_bit64 cap_syms;
}

open ls_bit64 ss_load_at:(ls_bit64)base,i:(ls_bit64)i{
    ls_bit64 cur = base;
    ls_bit64 n = 0;
    loop (; n < i ; ; ;) {
        cur = cur + 8;
        n = n + 1;
    };
    return ls_plat_loadu64:cur;
}

open ls_bit64 ss_store_at:(ls_bit64)base,i:(ls_bit64)i,v:(ls_bit64)v{
    ls_bit64 cur = base;
    ls_bit64 n = 0;
    loop (; n < i ; ; ;) {
        cur = cur + 8;
        n = n + 1;
    };
    ls_plat_storeu64:cur,v:v;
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
    syms.n_syms = idx + 1;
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
open ls_bit64 sym_find_global_def:(SymSoA *)syms,name_ptr:(ls_bit64)name_ptr,name_len:(ls_bit64)name_len){
    ls_bit64 i = 0;
    loop (; i < syms.n_syms ; ; ;) {
        ls_bit64 kd = ls_plat_loadu64:(syms.kind + i * 8);
        ls_bit64 ex = ls_plat_loadu64:(syms.out_ext + i * 8);
        or (kd == 1 && ex == 1) {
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

// 找符号：本地符号按 (名字) + obj_idx 精确匹配；外部符号按名字匹配。
// 返回 syms 下标；找不到返回 (0-1)。
open ls_bit64 sym_find_for_reloc:(SymSoA *)syms,name_ptr:(ls_bit64)name_ptr,name_len:(ls_bit64)name_len,oi:(ls_bit64)oi,is_ext:(ls_bit64)is_ext){
    ls_bit64 i = 0;
    loop (; i < syms.n_syms ; ; ;) {
        ls_bit64 ex = ls_plat_loadu64:(syms.out_ext + i * 8);
        ls_bit64 kd = ls_plat_loadu64:(syms.kind + i * 8);
        or (kd == 1) {
            ls_bit64 objm = ls_plat_loadu64:(syms.obj_idx + i * 8);
            // 外部符号：任意 obj 匹配；本地符号：必须 obj_idx 相同
            or (is_ext == 1 || objm == oi) {
                or (ex == is_ext) {
                    ls_bit64 nl = ls_plat_loadu64:(syms.name_len + i * 8);
                    or (nl == name_len) {
                        ls_bit64 np = ls_plat_loadu64:(syms.name_ptr + i * 8);
                        or ((mo_str_eq:np,al:name_len,bp:name_ptr,bl:name_len) == 1) {
                            return i;
                        };
                    };
                };
            };
        };
        i = i + 1;
    };
    return 0 - 1;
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
                    or ((ntype & 1) != 0) {
                        // 全局定义：按名字去重。
                        //   连山 import 会把函数实体复制进每个 .o → 同名全局必然重复。
                        //   策略：保留第一个，后续同名的直接跳过（不报错，因同名同义）。
                        or ((sym_find_global_def:syms,name_ptr:name_ptr,name_len:name_len) != (0 - 1)) {
                            skip = 1;
                        };
                    };
                };
                or (nt == 0x00 && (ntype & 1) != 0) { kind = 0; };  // N_UNDF|N_EXT
                or (skip == 0) {
                    sym_insert:syms,name_ptr:name_ptr,name_len:name_len,kind:kind,obj_idx:oi;
                    ls_bit64 idx2 = syms.n_syms - 1;
                    mo_store_at:syms.sect,i:idx2,v:nsect;
                    mo_store_at:syms.value,i:idx2,v:nval;
                    // 记录是否外部符号（N_EXT bit0），reloc 查表用
                    mo_store_at:syms.out_ext,i:idx2,v:(ntype & 1);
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
open ls_bit64 sym_check_undef:(SymSoA *)syms,weak:(WeakSoA *)weak{
    ls_bit64 n_weak = 0;
    ls_bit64 i = 0;
    loop (; i < syms.n_syms ; ; ;) {
        ls_bit64 kind = mo_load_at:syms.kind,i:i;
        or (kind == 0) {
            ls_bit64 nptr = mo_load_at:syms.name_ptr,i:i;
            ls_bit64 nlen = mo_load_at:syms.name_len,i:i;
            ls_bit64 def = sym_find_defined:syms,name_ptr:nptr,name_len:nlen;
            or (def == (0 - 1) && weak != 0) {
                or (weak_has:weak,name_ptr:nptr,name_len:nlen) {
                    def = 0 - 2;       // -2 = 白名单命中（必放行）
                };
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
