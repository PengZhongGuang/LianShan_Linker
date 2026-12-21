// src/linker_ls/mo_reloc.ls
// 重定位应用：把每个 .o 的 relocation entries 落到输出段
//
// 支持的类型（x86_64 绝对寻址产物）：
//   UNSIGNED     → 写 S + A
//   SIGNED       → 写 S + A - P
//   BRANCH       → 同 SIGNED（call/jmp）
//   SIGNED_1/2/4 → 同 SIGNED（加额外偏移）
//
// 不支持：GOT / GOT_LOAD / SUBTRACTOR → 报错退出（连山产物不用）

module mo_reloc;

import mo_format;
import mo_reader;
import mo_symtab;
import ld_layout;
import ls_platform;




// ------------------------------------------------------------
// 按 r_type 应用一条重定位
//   loc      : 输出文件中写入位置（虚拟地址）
//   sym_addr : 符号最终虚拟地址（S）
//   addend   : 加数（A，来自原指令立即数）
//   rtype    : 低 4 位
//   plen     : 长度代码（0=1B 1=2B 2=4B 3=8B）
//   返回 1 成功 / 0 不支持
// ------------------------------------------------------------
open ls_bit64 reloc_apply_one:(ls_bit64)loc,sym_addr:(ls_bit64)sym_addr,addend:(ls_bit64)addend,rtype:(ls_bit64)rtype,plen:(ls_bit64)plen){
    // 8 字节
    or (plen == 3) {
        or (rtype == X86_64_RELOC_UNSIGNED) {
            ls_plat_store64:loc,v:(sym_addr + addend);
            return 1;
        };
        or (rtype == X86_64_RELOC_SIGNED) {
            ls_plat_store64:loc,v:(sym_addr + addend - loc);
            return 1;
        };
        or (rtype == X86_64_RELOC_BRANCH) {
            ls_plat_store64:loc,v:(sym_addr + addend - loc);
            return 1;
        };
        or (rtype == X86_64_RELOC_SIGNED_1) {
            ls_plat_store64:loc,v:(sym_addr + addend - loc - 1);
            return 1;
        };
        or (rtype == X86_64_RELOC_SIGNED_2) {
            ls_plat_store64:loc,v:(sym_addr + addend - loc - 2);
            return 1;
        };
        or (rtype == X86_64_RELOC_SIGNED_4) {
            ls_plat_store64:loc,v:(sym_addr + addend - loc - 4);
            return 1;
        };
    };
    // 4 字节
    or (plen == 2) {
        or (rtype == X86_64_RELOC_UNSIGNED) {
            ls_plat_storeu32:loc,v:(sym_addr + addend);
            return 1;
        };
        or (rtype == X86_64_RELOC_SIGNED) {
            ls_plat_storeu32:loc,v:(sym_addr + addend - loc);
            return 1;
        };
        or (rtype == X86_64_RELOC_BRANCH) {
            ls_plat_storeu32:loc,v:(sym_addr + addend - loc);
            return 1;
        };
        or (rtype == X86_64_RELOC_SIGNED_1) {
            ls_plat_storeu32:loc,v:(sym_addr + addend - loc - 1);
            return 1;
        };
    };
    // 2 字节
    or (plen == 1) {
        or (rtype == X86_64_RELOC_UNSIGNED) {
            ls_plat_storeu16:loc,v:(sym_addr + addend);
            return 1;
        };
    };
    return 0;
}

// ------------------------------------------------------------
// 读一个 8 字节 relocation entry
//   实测布局（以 32 位小端整数 v = mo_u32(buf, off+4) 为基准）：
//     bit 28..31  r_type        （SIGNED=1, BRANCH=2, UNSIGNED=0）
//     bit 27      r_extern
//     bit 25..26  r_length      0=1B 1=2B 2=4B 3=8B
//     bit 24      r_pcrel
//     bit 0..23   r_symbolnum
//   ⚠ 这是 Mach-O 规范里位域声明顺序经小端字节序后的实际落位，
//     与文档里「从低位起」的直觉相反，已用 otool -rv 对拍验证。
// ------------------------------------------------------------
open ls_bit64 reloc_rtype:(ls_bit64)buf,off:(ls_bit64)off{
    ls_bit64 w = mo_u32:buf,off:(off + 4);
    return (w >> 28) & 0xF;
}

open ls_bit64 reloc_rextern:(ls_bit64)buf,off:(ls_bit64)off{
    ls_bit64 w = mo_u32:buf,off:(off + 4);
    return (w >> 27) & 1;
}

open ls_bit64 reloc_rlen:(ls_bit64)buf,off:(ls_bit64)off{
    ls_bit64 w = mo_u32:buf,off:(off + 4);
    return (w >> 25) & 3;
}

open ls_bit64 reloc_rpcrel:(ls_bit64)buf,off:(ls_bit64)off{
    ls_bit64 w = mo_u32:buf,off:(off + 4);
    return (w >> 24) & 1;
}

open ls_bit64 reloc_rsymnum:(ls_bit64)buf,off:(ls_bit64)off{
    ls_bit64 w = mo_u32:buf,off:(off + 4);
    return w & 0xFFFFFF;
}

open ls_bit64 reloc_raddr:(ls_bit64)buf,off:(ls_bit64)off{
    return mo_u32:buf,off:off;
}

// ------------------------------------------------------------
// 重定位规划：算好每条重定位要写的值，放进 RelPatch 池
//   （不与 writer 耦合，writer 按 fileoff 落盘）
// ------------------------------------------------------------
open bitGroup RelPatch {
    ls_bit64 p_off;      // 输出文件内偏移
    ls_bit64 p_val;      // 要写的值（已含 S + A - P）
    ls_bit64 p_len;      // 1/2/4/8
    ls_bit64 n;
    ls_bit64 cap;
}

open RelPatch *rel_new:(ls_bit64)cap64{
    ls_bit64 cap = cap64;
    RelPatch *r = mo_rd_grow_one:64;
    r.p_off = mo_rd_grow_one:(cap * 8);
    r.p_val = mo_rd_grow_one:(cap * 8);
    r.p_len = mo_rd_grow_one:(cap * 8);
    r.n = 0;
    r.cap = cap;
    return r;
}

open ls_bit64 rel_put:(RelPatch *)r,off:(ls_bit64)off,val:(ls_bit64)val,len:(ls_bit64)len{
    or (r.n >= r.cap) { return 0; };
    mo_store_at:r.p_off,i:r.n,v:off;
    mo_store_at:r.p_val,i:r.n,v:val;
    mo_store_at:r.p_len,i:r.n,v:len;
    r.n = r.n + 1;
    return 1;
}

// 虚拟地址 → 输出文件偏移
open ls_bit64 rel_vm2off:(LdLayout *)l,va:(ls_bit64)va{
    or (va >= l.data_vmaddr && l.data_size > 0) {
        return l.data_fileoff + (va - l.data_vmaddr);
    };
    return va - MO_TEXT_VMADDR;
}

// 在 .o 里按名字找符号的全局下标；失败返回 0 - 1
open ls_bit64 rel_lookup:(MoObjSoA *)objs,syms:(SymSoA *)syms,oi:(ls_bit64)oi,sym_idx:(ls_bit64)sym_idx{
    ls_bit64 inbuf = mo_load_at:objs.bytes,i:oi;
    ls_bit64 in_symoff = mo_load_at:objs.symoff,i:oi;
    ls_bit64 in_stroff = mo_load_at:objs.stroff,i:oi;
    ls_bit64 n_off = in_symoff + sym_idx * MO_NLIST64_SIZE;
    ls_bit64 strx = mo_u32:inbuf,off:(n_off + 0);
    ls_bit64 ntype = ls_plat_load1:(inbuf + n_off + 4);
    ls_bit64 sym_ext = ntype & 1;
    ls_bit64 name_ptr = inbuf + in_stroff + strx;
    ls_bit64 name_len = 0;
    ls_bit64 c = ls_plat_load1:(name_ptr + name_len);
    loop (; c != 0 ; ; ;) {
        name_len = name_len + 1;
        c = ls_plat_load1:(name_ptr + name_len);
    };
    return sym_find_for_reloc:syms,name_ptr:name_ptr,name_len:name_len,oi:oi,is_ext:sym_ext;
}

// 算一条 relocation 的 S（符号虚拟地址）
//   r_ext=1 → 走符号表查找；否则 r_sym 是 1-based 节号（同 .o 内节内重定位）
//   返回 S；遇未映射节返回 (0-1) 表示错误
// 把 Mach-O 的 section number（1-based，含所有节）换算成 objs.sect_blk 紧凑下标
//   sect_orig 存的是原 Mach-O 节号（0-based；没存时返回 0-1 让上层报错）
open ls_bit64 rel_sectnum_to_si:(MoObjSoA *)objs,oi:(ls_bit64)oi,macho_sect:(ls_bit64)macho_sect{
    ls_bit64 n_sects = mo_load_at:objs.n_sects,i:oi;
    ls_bit64 si = 0;
    loop (; si < n_sects ; ; ;) {
        ls_bit64 orig = mo_sect_field:objs,obj_idx:oi,si:si,field:8;
        or (orig == macho_sect) { return si; };
        si = si + 1;
    };
    return 0 - 1;
}

open ls_bit64 rel_sym_addr:(MoObjSoA *)objs,syms:(SymSoA *)syms,l:(LdLayout *)l,oi:(ls_bit64)oi,r_sym:(ls_bit64)r_sym,r_ext:(ls_bit64)r_ext{
    or (r_ext == 1) {
        ls_bit64 gidx = rel_lookup:objs,syms:syms,oi:oi,sym_idx:r_sym;
        or (gidx != (0 - 1)) {
            return mo_load_at:syms.out_addr,i:gidx;
        };
        // 弱引用（runtime 对 libSystem 的 _fork/_execve/_waitpid/_exit）：
        // 无 dyld 环境解析为 0，调用即崩，但不阻塞链接
        return 0;
    };
    // 节内重定位：r_symbolnum 是 Mach-O 的 1-based 节号（含被跳过的 __lsfinger 等），
    //   不是 objs.sect_blk 里的紧凑下标（2026-12-21：以前直接减 1 当紧凑下标 →
    //   n227 里 __lsgdata 的节号是 3，紧凑下标却是 1，整个取错节）
    ls_bit64 in_si = rel_sectnum_to_si:objs,oi:oi,macho_sect:(r_sym - 1);
    or (in_si == (0 - 1)) { return 0 - 1; };
    ls_bit64 in_sect_base = mo_sect_field:objs,obj_idx:oi,si:in_si,field:2;
    ls_bit64 out_to_sec = mo_load_at:l.in_to_sec,i:(oi * 8 + in_si);
    or (out_to_sec == (0 - 1)) {
        mo_rd_print_cstr:"lsld: local reloc to unmapped section\n";
        return 0 - 1;
    };
    ls_bit64 _sv = mo_load_at:l.sec_vmaddr,i:out_to_sec;
    ls_bit64 _io = mo_load_at:l.in_sec_off,i:(oi * 8 + in_si);
    return _sv + _io - in_sect_base;
}

// 应用某 .o 的某节的全部重定位（只算值，写进 RelPatch）
//   返回 1 成功 / 0 失败
open ls_bit64 reloc_apply_sect:(MoObjSoA *)objs,syms:(SymSoA *)syms,l:(LdLayout *)l,rl:(RelPatch *)rl,oi:(ls_bit64)oi,si:(ls_bit64)si{
    ls_bit64 reloff = mo_sect_field:objs,obj_idx:oi,si:si,field:4;
    ls_bit64 nreloc = mo_sect_field:objs,obj_idx:oi,si:si,field:5;
    or (nreloc == 0) { return 1; };

    ls_bit64 to_sec = mo_load_at:l.in_to_sec,i:(oi * 8 + si);
    or (to_sec == (0 - 1)) { return 1; };

    ls_bit64 out_base_fileoff = mo_load_at:l.sec_fileoff,i:to_sec;
    ls_bit64 in_off  = mo_load_at:l.in_sec_off,i:(oi * 8 + si);
    ls_bit64 inbuf   = mo_load_at:objs.bytes,i:oi;
    ls_bit64 in_sec_off = mo_sect_field:objs,obj_idx:oi,si:si,field:1;
    ls_bit64 out_sect_vmaddr = mo_load_at:l.sec_vmaddr,i:to_sec;

    ls_bit64 ri = 0;
    loop (; ri < nreloc ; ; ;) {
        ls_bit64 adv = 1;                  // ★ R3：普通 1 条；SUBTRACTOR 对 2 条
        ls_bit64 handled = 0;              // ★ R3：SUBTRACTOR 已在分支内 rel_put
        ls_bit64 r_off  = reloff + ri * 8;
        ls_bit64 r_addr = mo_u32:inbuf,off:r_off;
        ls_bit64 r_sym  = reloc_rsymnum:inbuf,off:r_off;
        ls_bit64 r_ext  = reloc_rextern:inbuf,off:r_off;
        ls_bit64 r_len  = reloc_rlen:inbuf,off:r_off;
        ls_bit64 r_type = reloc_rtype:inbuf,off:r_off;

        ls_bit64 loc_va = out_sect_vmaddr + in_off + r_addr;
        ls_bit64 loc_off = out_base_fileoff + in_off + r_addr;

        ls_bit64 sym_addr = rel_sym_addr:objs,syms:syms,l:l,oi:oi,r_sym:r_sym,r_ext:r_ext;
        or (sym_addr == (0 - 1)) { return 0; };

        // 加数 A：取输入 .o 里该位置的原始字节
        ls_bit64 in_pos = in_sec_off + r_addr;
        ls_bit64 addend = ls_plat_load1:(inbuf + in_pos);
        or (r_len == 1) { addend = mo_u16:inbuf,off:in_pos; };
        or (r_len == 2) { addend = mo_u32:inbuf,off:in_pos; };
        or (r_len == 3) { addend = mo_u64:inbuf,off:in_pos; };

        // ★ 2026-12-17（R3）SUBTRACTOR 配对：clang 约定「同地址、SUBTRACTOR 在前、
        //   UNSIGNED 在后」→ 值 = S(UNSIGNED) - S(SUBTRACTOR) + addend。
        or (r_type == X86_64_RELOC_SUBTRACTOR) {
            or (ri + 1 >= nreloc) {
                mo_rd_print_cstr:"lsld: SUBTRACTOR without pair (oi=";
                mo_rd_print_int:oi; mo_rd_print_cstr:" si="; mo_rd_print_int:si;
                mo_rd_print_cstr:" off="; mo_rd_print_int:r_addr;
                mo_rd_print_cstr:")\n";
                return 0;
            };
            ls_bit64 r2_off  = reloff + (ri + 1) * 8;
            ls_bit64 r2_addr = mo_u32:inbuf,off:r2_off;
            ls_bit64 r2_type = reloc_rtype:inbuf,off:r2_off;
            ls_bit64 r2_sym  = reloc_rsymnum:inbuf,off:r2_off;
            ls_bit64 r2_ext  = reloc_rextern:inbuf,off:r2_off;
            or (r2_type != X86_64_RELOC_UNSIGNED || r2_addr != r_addr) {
                mo_rd_print_cstr:"lsld: SUBTRACTOR pair must be UNSIGNED same addr (oi=";
                mo_rd_print_int:oi; mo_rd_print_cstr:" si="; mo_rd_print_int:si;
                mo_rd_print_cstr:" off="; mo_rd_print_int:r_addr;
                mo_rd_print_cstr:" t2="; mo_rd_print_int:r2_type;
                mo_rd_print_cstr:" a2="; mo_rd_print_int:r2_addr;
                mo_rd_print_cstr:")\n";
                return 0;
            };
            ls_bit64 s2 = rel_sym_addr:objs,syms:syms,l:l,oi:oi,r_sym:r2_sym,r_ext:r2_ext;
            or (s2 == (0 - 1)) { return 0; };
            ls_bit64 dval = s2 - sym_addr + addend;
            ls_bit64 dplen = 8;
            or (r_len == 1) { dplen = 2; };
            or (r_len == 2) { dplen = 4; };
            or ((rel_put:rl,off:loc_off,val:dval,len:dplen) == 0) { return 0; };
            adv = 2;
            handled = 1;
        };
        // 计算写入值（handled==1 时 SUBTRACTOR 已处理完，跳过）
        // GOT_LOAD(3) / GOT(4)：走 GOT 槽（预扫已为符号分配 got_off）
        or (handled == 0 && r_ext == 1 &&
            (r_type == X86_64_RELOC_GOT_LOAD || r_type == X86_64_RELOC_GOT)) {
            ls_bit64 gg = rel_lookup:objs,syms:syms,oi:oi,sym_idx:r_sym;
            ls_bit64 goff = (0 - 1);
            or (gg != (0 - 1)) { goff = ls_plat_loadu64:(syms.got_off + gg * 8); };
            or (goff != (0 - 1)) {
                ls_bit64 gva = ls_plat_loadu64:(l.sec_vmaddr + 6 * 8) + goff;
                ls_bit64 gval = gva + addend - loc_va - 4;
                ls_bit64 glen = 1;
                or (r_len == 1) { glen = 2; };
                or (r_len == 2) { glen = 4; };
                or (r_len == 3) { glen = 8; };
                or ((rel_put:rl,off:loc_off,val:gval,len:glen) == 0) { return 0; };
                handled = 1;
            };
        };
        or (handled == 0) {
            or (r_type != X86_64_RELOC_UNSIGNED && r_type != X86_64_RELOC_SIGNED &&
                r_type != X86_64_RELOC_BRANCH && r_type != X86_64_RELOC_SIGNED_1 &&
                r_type != X86_64_RELOC_SIGNED_2 && r_type != X86_64_RELOC_SIGNED_4) {
                mo_rd_print_cstr:"lsld: bad reloc type=";
                mo_rd_print_int:r_type;
                mo_rd_print_cstr:" len=";
                mo_rd_print_int:r_len;
                mo_rd_print_cstr:" ext=";
                mo_rd_print_int:r_ext;
                mo_rd_print_cstr:" sym=";
                mo_rd_print_int:r_sym;
                mo_rd_print_cstr:" off=";
                mo_rd_print_int:r_addr;
                mo_rd_print_cstr:" oi=";
                mo_rd_print_int:oi;
                mo_rd_print_cstr:" si=";
                mo_rd_print_int:si;
                mo_rd_print_cstr:"\n";
                return 0;
            };
            ls_bit64 val = sym_addr + addend;
            // pcrel：val = S + A - P，P = 下一条指令地址 = loc_va + 4
            or (r_type == X86_64_RELOC_SIGNED)     { val = sym_addr + addend - loc_va - 4; };
            or (r_type == X86_64_RELOC_BRANCH)     { val = sym_addr + addend - loc_va - 4; };
            or (r_type == X86_64_RELOC_SIGNED_1)   { val = sym_addr + addend - loc_va - 1; };
            or (r_type == X86_64_RELOC_SIGNED_2)   { val = sym_addr + addend - loc_va - 2; };
            or (r_type == X86_64_RELOC_SIGNED_4)   { val = sym_addr + addend - loc_va - 4; };

            ls_bit64 plen = 1;
            or (r_len == 1) { plen = 2; };
            or (r_len == 2) { plen = 4; };
            or (r_len == 3) { plen = 8; };
            or ((rel_put:rl,off:loc_off,val:val,len:plen) == 0) { return 0; };
        };
        ri = ri + adv;
    };
    return 1;
}

// 所有 obj 的所有节
open ls_bit64 rel_plan_all:(MoObjSoA *)objs,syms:(SymSoA *)syms,l:(LdLayout *)l,rl:(RelPatch *)rl{
    ls_bit64 oi = 0;
    loop (; oi < objs.n_objs ; ; ;) {
        ls_bit64 n_sects = mo_load_at:objs.n_sects,i:oi;
        ls_bit64 si = 0;
        loop (; si < n_sects ; ; ;) {
            or ((reloc_apply_sect:objs,syms:syms,l:l,rl:rl,oi:oi,si:si) == 0) { return 0; };
            si = si + 1;
        };
        oi = oi + 1;
    };
    return 1;
}

// ============================================================
// GOT 支持（2026-12-18）
//   x86_64 的 GOT_LOAD(3)/GOT(4)：`movq sym@GOTPCREL(%rip), %rax`
//   → 需要一个 .quad 槽（存 sym 的绝对地址），重定位填槽地址 - P
//   槽分配：每个被 GOT 引用的符号一个槽，同符号复用（按 syms.got_off 记）
// ============================================================

// 预扫所有 .o 的 relocation，为 GOT_LOAD / GOT 的符号分配槽
//   返回槽总数（0 = 没有任何 GOT 引用）
open ls_bit64 rel_got_scan:(MoObjSoA *)objs,syms:(SymSoA *)syms{
    ls_bit64 nslots = 0;
    ls_bit64 oi = 0;
    loop (; oi < objs.n_objs ; ; ;) {
        ls_bit64 n_sects = mo_load_at:objs.n_sects,i:oi;
        ls_bit64 inbuf = mo_load_at:objs.bytes,i:oi;
        ls_bit64 si = 0;
        loop (; si < n_sects ; ; ;) {
            ls_bit64 reloff = mo_sect_field:objs,obj_idx:oi,si:si,field:4;
            ls_bit64 nreloc = mo_sect_field:objs,obj_idx:oi,si:si,field:5;
            ls_bit64 ri = 0;
            loop (; ri < nreloc ; ; ;) {
                ls_bit64 ro = reloff + ri * 8;
                ls_bit64 rt = reloc_rtype:inbuf,off:ro;
                ls_bit64 re = reloc_rextern:inbuf,off:ro;
                or ((rt == X86_64_RELOC_GOT_LOAD || rt == X86_64_RELOC_GOT) && re == 1) {
                    ls_bit64 rs = reloc_rsymnum:inbuf,off:ro;
                    ls_bit64 gi = rel_lookup:objs,syms:syms,oi:oi,sym_idx:rs;
                    or (gi != (0 - 1)) {
                        ls_bit64 cur = ls_plat_loadu64:(syms.got_off + gi * 8);
                        or (cur == (0 - 1)) {
                            ls_plat_storeu64:(syms.got_off + gi * 8),v:(nslots * 8);
                            nslots = nslots + 1;
                        };
                    };
                };
                ri = ri + 1;
            };
            si = si + 1;
        };
        oi = oi + 1;
    };
    return nslots;
}
