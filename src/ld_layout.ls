// Lian Shan Linker/src/ld_layout.ls
// 段/节排布：把每个 .o 的 __text/__cstring/__data/__bss/__proof 排到输出
//
// 规避坑：
//   - 段表用 SoA，下标走 ld_load_at
//   - 函数参数 ≤5
//   - 「无」哨兵用 LD_SEC_NONE（ls_bit64 无符号，>=0 恒真）

module ld_layout;

import mo_format;
import mo_reader;
import mo_symtab;
import ls_platform;

open const ls_bit64 LD_SEC_NONE = 0xFFFFFFFFFFFFFFFF;   // 无输出节（用 == 比较，不用 >=）

open bitGroup LdLayout {
    ls_bit64 sec_kind;      // 输出节 kind（SEC_TEXT 等）
    ls_bit64 sec_fileoff;   // 输出文件内偏移
    ls_bit64 sec_vmaddr;
    ls_bit64 sec_size;
    ls_bit64 sec_align;     // 2^align
    ls_bit64 n_secs;

    // 输入节 → 输出节映射
    // 索引 = obj_idx * 8 + si（每 obj 最多 8 节）
    ls_bit64 in_to_sec;     // 输出节下标
    ls_bit64 in_sec_off;    // 在输出节内的偏移
    ls_bit64 n_in_secs;

    ls_bit64 text_fileoff;   // __TEXT 文件起点（=0）
    ls_bit64 text_vmaddr;    // = 0x100000000
    ls_bit64 text_size;      // 总 __TEXT 大小
    ls_bit64 data_fileoff;
    ls_bit64 data_vmaddr;
    ls_bit64 data_size;
    ls_bit64 linkedit_fileoff;
    ls_bit64 linkedit_vmaddr;
    ls_bit64 linkedit_size;

    ls_bit64 entry_off;      // __TEXT 内 _start 偏移

    // G1b（2026-12-18）：.lslib 整块镜像（__TEXT+__DATA 原样搬到输出）
    // ⚠ 字段总数上限 ~23：24 个起编译器报「第 2 参数类型不匹配 需要 ls_bit64 传入 LdLayout*」
    ls_bit64 img_vmaddr;     // 镜像 blob 在输出里的 vmaddr 基址（第一张镜像）
    ls_bit64 img_size;       // 镜像 blob 总大小（字节，页对齐拼好）
    ls_bit64 img_src_ptr;    // G1c：拼好的镜像 blob 内存指针（不再是路径）
    ls_bit64 img_tab;        // G1c：ImgSoA*（多镜像表）
}

// G1c（2026-12-18）：多 .lslib 镜像表（SoA）
open bitGroup ImgSoA {
    ls_bit64 n;
    ls_bit64 vmaddr;      // 每镜像 vmaddr[n]
    ls_bit64 size;        // 每镜像原始大小（n）
    ls_bit64 buf;         // 每镜像源文件字节缓冲（n）
    ls_bit64 srclen;      // 每镜像源文件长度（n）
}

open ImgSoA *img_new:(){
    ImgSoA *t = mo_rd_grow_one:64;
    t.n = 0;
    t.vmaddr = mo_rd_alloc_p:(16 * 8);
    t.size = mo_rd_alloc_p:(16 * 8);
    t.buf = mo_rd_alloc_p:(16 * 8);
    t.srclen = mo_rd_alloc_p:(16 * 8);
    return t;
}

open ls_bit64 img_add:(ImgSoA *)t,vm:(ls_bit64)vm,sz:(ls_bit64)sz,buf:(ls_bit64)buf,srclen:(ls_bit64)srclen{
    or (t.n >= 16) { return 0; };
    ls_bit64 i = t.n;
    ls_plat_storeu64:(t.vmaddr + i * 8),v:vm;
    ls_plat_storeu64:(t.size + i * 8),v:sz;
    ls_plat_storeu64:(t.buf + i * 8),v:buf;
    ls_plat_storeu64:(t.srclen + i * 8),v:srclen;
    t.n = t.n + 1;
    return 1;
}

open ls_bit64 ld_load_at:(ls_bit64)base,i:(ls_bit64)i{
    ls_bit64 cur = base;
    ls_bit64 n = 0;
    loop (; n < i ; ; ;) {
        cur = cur + 8;
        n = n + 1;
    };
    return ls_plat_loadu64:cur;
}

open ls_bit64 ld_store_at:(ls_bit64)base,i:(ls_bit64)i,v:(ls_bit64)v{
    ls_bit64 cur = base;
    ls_bit64 n = 0;
    loop (; n < i ; ; ;) {
        cur = cur + 8;
        n = n + 1;
    };
    ls_plat_storeu64:cur,v:v;
    return 0;
}

// 向上对齐（a 是 2 的幂）
open ls_bit64 ld_align_up:(ls_bit64)v,a:(ls_bit64)a{
    or (a <= 1) { return v; };
    return (v + a - 1) & (0 - a);
}

open LdLayout *ld_new:(){
    LdLayout *l = mo_rd_grow_one:512;
    l.n_secs = 0;
    l.n_in_secs = 0;
    l.text_fileoff = 0;
    l.text_vmaddr = MO_TEXT_VMADDR;
    l.text_size = 0;
    l.data_fileoff = 0;
    l.data_vmaddr = 0;
    l.data_size = 0;
    l.linkedit_fileoff = 0;
    l.linkedit_vmaddr = 0;
    l.linkedit_size = 0;
    l.entry_off = 0;
    l.img_vmaddr = 0;
    l.img_size = 0;
    l.img_src_ptr = 0;
    l.img_tab = 0;
    // 7 个固定输出节：text / cstring / data / bss / proof / ctor / got
    l.sec_kind    = mo_rd_grow_one:(7 * 8);
    l.sec_fileoff = mo_rd_grow_one:(7 * 8);
    l.sec_vmaddr  = mo_rd_grow_one:(7 * 8);
    l.sec_size    = mo_rd_grow_one:(7 * 8);
    l.sec_align   = mo_rd_grow_one:(7 * 8);
    // 输入映射：512 obj × 8 节上限
    l.in_to_sec   = mo_rd_grow_one:(4096 * 8);
    l.in_sec_off  = mo_rd_grow_one:(4096 * 8);
    // 初始化 kind
    ld_store_at:l.sec_kind,i:0,v:SEC_TEXT;
    ld_store_at:l.sec_kind,i:1,v:SEC_CSTRING;
    ld_store_at:l.sec_kind,i:2,v:SEC_DATA;
    ld_store_at:l.sec_kind,i:3,v:SEC_BSS;
    ld_store_at:l.sec_kind,i:4,v:SEC_PROOF;
    ld_store_at:l.sec_kind,i:5,v:SEC_CTOR;
    ld_store_at:l.sec_kind,i:6,v:SEC_GOT;
    l.n_secs = 7;
    return l;
}

// ------------------------------------------------------------
// 主流程：给每节算 size / fileoff / vmaddr
//   返回 1 成功
// ------------------------------------------------------------
open ls_bit64 ld_build:(LdLayout *)l,objs:(MoObjSoA *)objs,syms:(SymSoA *)syms,got_n:(ls_bit64)got_n{
    // 1. 累加每节 size（先算 size 再排偏移）
    ld_store_at:l.sec_size,i:0,v:0;
    ld_store_at:l.sec_size,i:1,v:0;
    ld_store_at:l.sec_size,i:2,v:0;
    ld_store_at:l.sec_size,i:3,v:0;
    ld_store_at:l.sec_size,i:4,v:0;
    ld_store_at:l.sec_size,i:5,v:0;
    ld_store_at:l.sec_size,i:6,v:(got_n * 8);   // __got 槽数×8
    ld_store_at:l.sec_align,i:0,v:16;   // __text 16 对齐
    ld_store_at:l.sec_align,i:1,v:1;    // __cstring
    ld_store_at:l.sec_align,i:2,v:8;    // __data
    ld_store_at:l.sec_align,i:3,v:8;    // __bss
    ld_store_at:l.sec_align,i:4,v:1;    // __proof
    ld_store_at:l.sec_align,i:5,v:8;    // __ls_ctor（.quad 指针数组）
    ld_store_at:l.sec_align,i:6,v:8;    // __got

    ls_bit64 oi = 0;
    loop (; oi < objs.n_objs ; ; ;) {
        ls_bit64 n_sects = mo_load_at:objs.n_sects,i:oi;
        ls_bit64 si = 0;
        loop (; si < n_sects ; ; ;) {
            ls_bit64 kind = mo_sect_field:objs,obj_idx:oi,si:si,field:0;
            ls_bit64 ssize = mo_sect_field:objs,obj_idx:oi,si:si,field:3;
            // 找输出节
            ls_bit64 ti = ld_find_sec:l,kind:kind;
            or (ti != LD_SEC_NONE) {
                // 输出节当前 size（要按对齐）
                ls_bit64 cur_sz = ld_load_at:l.sec_size,i:ti;
                ls_bit64 a = ld_load_at:l.sec_align,i:ti;
                ls_bit64 off = ld_align_up:cur_sz,a:a;
                ls_bit64 _ix = oi * 8 + si;
                ld_store_at:l.in_to_sec,i:_ix,v:ti;
                ls_bit64 _ix2 = oi * 8 + si;
                ld_store_at:l.in_sec_off,i:_ix2,v:off;
                ld_store_at:l.sec_size,i:ti,v:(off + ssize);
            } or (1) {
                ls_bit64 _ix3 = oi * 8 + si;
                ld_store_at:l.in_to_sec,i:_ix3,v:LD_SEC_NONE;
            };
            si = si + 1;
        };
        oi = oi + 1;
    };

    // 1.5 common 符号（2026-12-18）：给 kind=4 的分配 __bss 槽（8 对齐）
    ls_bit64 _bss_old = ld_load_at:l.sec_size,i:3;
    ls_bit64 _bss_new = sym_common_alloc:syms,bss_sz:_bss_old;
    ld_store_at:l.sec_size,i:3,v:_bss_new;

    // 2. 排 __TEXT（含 text + cstring + proof）
    // __TEXT 的 fileoff 从 0 开始（Mach-O header 在 __TEXT 内）
    ls_bit64 cur = 0;

    // header + load commands 预留区（后面 mo_writer 算）
    // 保守：预留 4KB 给 header/cmds/symtab
    cur = 0x1000;

    // __text
    ls_bit64 text_off = ld_align_up:cur,a:16;
    ls_bit64 _sz0 = ld_load_at:l.sec_size,i:0;
    ls_store:l,si:0,fileoff:text_off,size:_sz0;
    cur = text_off + ld_load_at:l.sec_size,i:0;

    // __cstring
    ls_bit64 cstr_off = cur;   // 1 对齐
    ls_bit64 _sz1 = ld_load_at:l.sec_size,i:1;
    ls_store:l,si:1,fileoff:cstr_off,size:_sz1;
    cur = cstr_off + ld_load_at:l.sec_size,i:1;

    // __proof
    ls_bit64 proof_off = cur;
    ls_bit64 _sz4 = ld_load_at:l.sec_size,i:4;
    ls_store:l,si:4,fileoff:proof_off,size:_sz4;
    cur = proof_off + ld_load_at:l.sec_size,i:4;

    l.text_size = cur;

    // 3. __DATA（data + bss）
    ls_bit64 data_base = ld_align_up:cur,a:MO_PAGE_SIZE;
    ls_bit64 dcur = data_base;
    ls_bit64 d_off = ld_align_up:dcur,a:8;
    ls_bit64 _sz2 = ld_load_at:l.sec_size,i:2;
    ls_store:l,si:2,fileoff:d_off,size:_sz2;
    dcur = d_off + ld_load_at:l.sec_size,i:2;
    ls_bit64 bss_off = ld_align_up:dcur,a:8;
    ls_bit64 _sz3 = ld_load_at:l.sec_size,i:3;
    ls_store:l,si:3,fileoff:bss_off,size:_sz3;
    dcur = bss_off + ld_load_at:l.sec_size,i:3;
    // __ls_ctor：紧跟在 bss 后（按 8 对齐）
    ls_bit64 ctor_off = ld_align_up:dcur,a:8;
    ls_bit64 _sz5 = ld_load_at:l.sec_size,i:5;
    ls_store:l,si:5,fileoff:ctor_off,size:_sz5;
    dcur = ctor_off + ld_load_at:l.sec_size,i:5;
    // __got：紧跟在 __ls_ctor 后（8 对齐）
    ls_bit64 got_off = ld_align_up:dcur,a:8;
    ls_bit64 _sz6 = ld_load_at:l.sec_size,i:6;
    ls_store:l,si:6,fileoff:got_off,size:_sz6;
    dcur = got_off + ld_load_at:l.sec_size,i:6;
    l.data_size = dcur - data_base;
    l.data_fileoff = data_base;
    l.data_vmaddr = MO_TEXT_VMADDR + data_base;

    // __TEXT vmaddr = MO_TEXT_VMADDR（fileoff 0 映射到 0x100000000）
    // 填每节 vmaddr
    ls_bit64 tvm = MO_TEXT_VMADDR;
    ls_bit64 fo0 = ld_load_at:l.sec_fileoff,i:0;
    ls_bit64 fo1 = ld_load_at:l.sec_fileoff,i:1;
    ls_bit64 fo2 = ld_load_at:l.sec_fileoff,i:2;
    ls_bit64 fo3 = ld_load_at:l.sec_fileoff,i:3;
    ls_bit64 fo4 = ld_load_at:l.sec_fileoff,i:4;
    ls_bit64 fo5 = ld_load_at:l.sec_fileoff,i:5;
    ls_bit64 fo6 = ld_load_at:l.sec_fileoff,i:6;
    ls_bit64 vm0 = tvm + fo0;
    ls_bit64 vm1 = tvm + fo1;
    ls_bit64 vm2 = l.data_vmaddr + (fo2 - data_base);
    ls_bit64 vm3 = l.data_vmaddr + (fo3 - data_base);
    ls_bit64 vm4 = tvm + fo4;
    ls_bit64 vm5 = l.data_vmaddr + (fo5 - data_base);
    ls_bit64 vm6 = l.data_vmaddr + (fo6 - data_base);
    ld_store_at:l.sec_vmaddr,i:0,v:vm0;
    ld_store_at:l.sec_vmaddr,i:1,v:vm1;
    ld_store_at:l.sec_vmaddr,i:2,v:vm2;
    ld_store_at:l.sec_vmaddr,i:3,v:vm3;
    ld_store_at:l.sec_vmaddr,i:4,v:vm4;
    ld_store_at:l.sec_vmaddr,i:5,v:vm5;
    ld_store_at:l.sec_vmaddr,i:6,v:vm6;

    return 1;
}

// 找输出节下标
open ls_bit64 ld_find_sec:(LdLayout *)l,kind:(ls_bit64)kind{
    ls_bit64 i = 0;
    loop (; i < l.n_secs ; ; ;) {
        ls_bit64 k = ld_load_at:l.sec_kind,i:i;
        or (k == kind) { return i; };
        i = i + 1;
    };
    return LD_SEC_NONE;
}

open ls_bit64 ls_store:(LdLayout *)l,si:(ls_bit64)si,fileoff:(ls_bit64)fileoff,size:(ls_bit64)size{
    ld_store_at:l.sec_fileoff,i:si,v:fileoff;
    ld_store_at:l.sec_size,i:si,v:size;
    return 0;
}

// ------------------------------------------------------------
// 给每个符号算最终 out_addr
//   已定义符号：在输出节里的偏移 = in_sec_off + value
// ------------------------------------------------------------
open ls_bit64 sym_assign_addrs:(SymSoA *)syms,objs:(MoObjSoA *)objs,l:(LdLayout *)l{
    ls_bit64 i = 0;
    loop (; i < syms.n_syms ; ; ;) {
        ls_bit64 kd = ls_plat_loadu64:(syms.kind + i * 8);
        or (kd == 1) {
            ls_bit64 obj = ls_plat_loadu64:(syms.obj_idx + i * 8);
            ls_bit64 s_n = ls_plat_loadu64:(syms.sect + i * 8);   // 1-based 节号

            // common 符号（2026-12-18）：obj_idx = 0x3000000000000000 哨兵
            //   value = __bss 内偏移 → out_addr = sec_vmaddr[3] + value
            or (obj == 0x3000000000000000) {
                ls_bit64 bva = ls_plat_loadu64:(l.sec_vmaddr + 3 * 8);
                ls_bit64 bwv = ls_plat_loadu64:(syms.value + i * 8);
                ls_plat_storeu64:(syms.out_addr + i * 8),v:(bva + bwv);
            };

            // ctor 边界合成符号（2026-12-18）：obj_idx = 0x3000000000000001
            //   value = 0      → __ls_ctor_begin（sec_vmaddr[5] + 0）
            //   value = (0-1)  → __ls_ctor_end  （sec_vmaddr[5] + sec_size[5]）
            or (obj == 0x3000000000000001) {
                ls_bit64 cva = ls_plat_loadu64:(l.sec_vmaddr + 5 * 8);
                ls_bit64 cvz = ls_plat_loadu64:(syms.value + i * 8);
                ls_bit64 csz = ls_plat_loadu64:(l.sec_size + 5 * 8);
                ls_bit64 cof = cvz;
                or (cvz == (0 - 1)) { cof = csz; };
                ls_plat_storeu64:(syms.out_addr + i * 8),v:(cva + cof);
            };

            // G1b/G1c（2026-12-18）：来自 .lslib 的符号：obj_idx = (0-1) - img_idx（高段哨兵）
            //   地址 = 该镜像 vmaddr + 库内 value
            or (obj >= 0x4000000000000000) {
                ls_bit64 ik = (0 - 1) - obj;
                ls_bit64 itab = l.img_tab;
                or (itab != 0) {
                    ls_bit64 ivma = ls_plat_loadu64:(itab + 8);
                    ls_bit64 ivm = ls_plat_loadu64:(ivma + ik * 8);
                    ls_bit64 dv = ls_plat_loadu64:(syms.value + i * 8);
                    ls_plat_storeu64:(syms.out_addr + i * 8),v:(ivm + dv);
                };
            };
            or (obj < objs.n_objs && s_n > 0) {
                // ★ 2026-12-21：n_sect 是 Mach-O 原节号（1-based），要换算成紧凑下标
                //   （__lsfinger 每 obj 必然存在但被跳过，所以 s_n-1 一般不等于紧凑下标）
                ls_bit64 si = s_n - 1;
                ls_bit64 mi_si = 0;
                ls_bit64 mi_ns = mo_load_at:objs.n_sects,i:obj;
                loop (; mi_si < mi_ns ; ; ;) {
                    ls_bit64 mi_orig = mo_sect_field:objs,obj_idx:obj,si:mi_si,field:8;
                    or (mi_orig == (s_n - 1)) { si = mi_si; mi_si = mi_ns; };
                    mi_si = mi_si + 1;
                };
                // 该输入节映射到哪个输出节
                ls_bit64 to_sec = mo_sect_field:objs,obj_idx:obj,si:si,field:0;
                ls_bit64 out_sec = ls_plat_loadu64:(l.in_to_sec + (obj * 8 + si) * 8);
                or (out_sec >= 0) {
                    // 坑：value 是符号在输入节内的虚拟地址（含节 addr），
                    //     必须减去节 addr 才是节内偏移；in_sec_off 是输出布局偏移
                    // ★ 2026-12-21：nlist 的 n_sect 是 Mach-O 原节号（0-based 全节号，含被跳过的节）。
                    //   原来直接 s_n - 1 当紧凑下标 → 符号为 __lsgdata（原节 3）时取到 __lsfinger（紧凑 2）→
                    //   __ls_g_p 地址算成 __lsfinger 的 vmaddr（0x100001010）→ 运行崩。
                    ls_bit64 in_base = mo_sect_field:objs,obj_idx:obj,si:si,field:2;   // 输入节 addr
                    ls_bit64 sup_sva = ls_plat_loadu64:(l.sec_vmaddr + out_sec * 8);
                    ls_bit64 sup_io  = ls_plat_loadu64:(l.in_sec_off + (obj * 8 + si) * 8);
                    ls_bit64 sv = ls_plat_loadu64:(syms.value + i * 8);
                    ls_bit64 addr = sup_sva + sup_io + (sv - in_base);
                    ls_plat_storeu64:(syms.out_addr + i * 8),v:addr;
                    // 记录输出节号（nlist 的 n_sect 要用，1-based）
                    ls_plat_storeu64:(syms.out_sec + i * 8),v:(out_sec + 1);
                };
            };
        };
        i = i + 1;
    };
    return 0;
}
