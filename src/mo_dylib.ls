// src/mo_dylib.ls
// G1（2026-12-18）：读 .lslib / .dylib（MH_DYLIB）的导出符号
//
// 策略（最小可用）：
//   - `-l name` 若命中 `lib<name>.lslib` → 走本模块读它的 nlist 导出符号，
//     把「已定义（N_SECT|N_EXT 或 N_ABS|N_EXT）」的符号名贡献进 SymSoA
//     （kind=1；但标记 obj_idx = DYLIB_OBJ（哨兵），让分配地址阶段跳过 → 地址 0）
//   - 不参加布局、不拷节、不应用重定位（动态库的符号地址由 dyld 决定；
//     本工程没有 dyld，故此类符号只做到「名字能解析、不报未定义」）
//
// 规避坑：
//   - 指针步进通过 mo_load_at / ls_plat_loadu64
//   - 函数参数 ≤5
//   - 哨兵用 0-1

module mo_dylib;

import mo_format;
import mo_reader;
import mo_symtab;
import ls_platform;

// 读一个 MH_DYLIB 文件，把导出符号加进 syms
//   返回 1 成功（文件是 dylib 且读完）/ 0 不是 dylib 或读失败
//   （调用方自己先决定是否调用；本函数只读不判扩展名）
open ls_bit64 mo_dylib_merge:(SymSoA *)syms,path_ptr:(ls_bit64)path_ptr,path_len:(ls_bit64)path_len,img_idx:(ls_bit64)img_idx{
    // 1. 读整个文件
    ls_bit64 fd = mo_rd_open:path_ptr,f:0,m:0;
    or (fd < 0) { return 0; };
    ls_bit64 fsz = ls_plat_lseek:fd,off:0,whence:2;
    ls_plat_lseek:fd,off:0,whence:0;
    or (fsz < 32) { ls_close:fd; return 0; };
    ls_bit64 buf = mo_alloc_file:fsz;
    ls_bit64 n = ls_read:fd,buf:buf,n:(fsz + 64);
    ls_close:fd;
    or (n < 32) { return 0; };

    // 2. 校验 magic + filetype == MH_DYLIB
    ls_bit64 magic = mo_u32:buf,off:0;
    or (magic != MH_MAGIC_64 && magic != MH_CIGAM_64) { return 0; };
    ls_bit64 filetype = mo_u32:buf,off:12;
    or (filetype != MH_DYLIB) { return 0; };

    // 3. 遍历 load commands 找 LC_SYMTAB（+ 可选 LC_ID_DYLIB 取 name）
    ls_bit64 ncmds = mo_u32:buf,off:16;
    ls_bit64 off = 32;
    ls_bit64 symoff = 0;
    ls_bit64 nsyms = 0;
    ls_bit64 stroff = 0;
    ls_bit64 ci = 0;
    loop (; ci < ncmds ; ; ;) {
        or (off + 8 > fsz) { ci = ncmds; };
        or (off + 8 <= fsz) {
            ls_bit64 cmd = mo_u32:buf,off:off;
            ls_bit64 cmdsize = mo_u32:buf,off:(off + 4);
            or (cmd == LC_SYMTAB) {
                symoff = mo_u32:buf,off:(off + 8);
                nsyms  = mo_u32:buf,off:(off + 12);
                stroff = mo_u32:buf,off:(off + 16);
            };
            or (cmdsize < 8) { ci = ncmds; };
            or (cmdsize >= 8) { off = off + cmdsize; };
        };
        ci = ci + 1;
    };
    or (nsyms == 0) { return 1; };   // 没有符号表也无所谓的空库

    // 4. 遍历 nlist_64，只收「外部且已定义」的符号
    ls_bit64 si = 0;
    loop (; si < nsyms ; ; ;) {
        ls_bit64 n_off = symoff + si * MO_NLIST64_SIZE;
        or (n_off + MO_NLIST64_SIZE > fsz) { si = nsyms; };
        or (n_off + MO_NLIST64_SIZE <= fsz) {
            ls_bit64 strx  = mo_u32:buf,off:(n_off + 0);
            ls_bit64 ntype = ls_plat_load1:(buf + n_off + 4);
            ls_bit64 nsect = ls_plat_load1:(buf + n_off + 5);
            ls_bit64 nval  = mo_u64:buf,off:(n_off + 8);
            // 只要外部符号（N_EXT 位）
            or ((ntype & 1) != 0) {
                // 只要已定义（N_SECT 或 N_ABS）
                ls_bit64 nt = ntype & 0x0E;
                or (nt == 0x0E || nt == 0x02) {
                    ls_bit64 np = buf + stroff + strx;
                    ls_bit64 nl = 0;
                    ls_bit64 c = ls_plat_load1:(np + nl);
                    loop (; c != 0 ; ; ;) {
                        nl = nl + 1;
                        c = ls_plat_load1:(np + nl);
                    };
                    or (nl > 0) {
                        // 同名已在表里 → 跳过（import 复制会重复）
                        or ((sym_find_global_def:syms,name_ptr:np,name_len:nl) == (0 - 1)) {
                            ls_bit64 idx = sym_insert:syms,name_ptr:np,name_len:nl,kind:1,obj_idx:((0 - 1) - img_idx);
                            mo_store_at:syms.sect,i:idx,v:nsect;
                            // G1b（2026-12-18）：保存库内 value（镜像基址 + value = 最终地址）
                            mo_store_at:syms.value,i:idx,v:nval;
                            mo_store_at:syms.out_ext,i:idx,v:1;
                            sym_ht_put:syms,i:idx;   // 2026-12-25：增量入表（若已建索引）
                        };
                    };
                };
            };
        };
        si = si + 1;
    };
    return 1;
}


// ============================================================
// G1c（2026-12-18）：chained fixup 重写
//   把 .lslib 镜像里的 chained fixup 指针当场改成「绝对地址」：
//     - bind（bit63=1, DYLD_CHAINED_PTR_64_OFFSET）→ 查 import 名 → syms 的 out_addr
//     - rebase（bit63=0）→ img_vmaddr + (v & 0xFFFFFFFFF)
//   改完后的字节可直接搬走（我们的输出没有 LC_DYLD_CHAINED_FIXUPS，内核不会重放）
//
//   buf: 整个 .lslib 文件读入内存的指针（原地改）
//   返回 1 成功 / 0 失败
// ------------------------------------------------------------
// 解析一个 bind 项：ord → import 名 → syms 的 out_addr
//   ibase: import 表基址（buf 内偏移）；sbase: 字符串池基址；impcnt: 条目数
//   返回 0 = 找不到（保持 0）
open ls_bit64 mo_dylib_bind_addr:(ls_bit64)buf,ibase:(ls_bit64)ibase,sbase:(ls_bit64)sbase,impcnt:(ls_bit64)impcnt,ord:(ls_bit64)ord,syms:(SymSoA *)syms{
    or (ord >= impcnt) { return 0; };
    ls_bit64 iv = mo_u32:buf,off:(ibase + ord * 4);
    ls_bit64 nmoff = iv >> 9;
    ls_bit64 np = buf + sbase + nmoff;
    ls_bit64 nl = 0;
    ls_bit64 ch = ls_plat_load1:(np + nl);
    loop (; ch != 0 ; ; ;) {
        nl = nl + 1;
        ch = ls_plat_load1:(np + nl);
    };
    ls_bit64 fidx = sym_find_defined:syms,name_ptr:np,name_len:nl;
    or (fidx == (0 - 1)) { return 0; };
    return ls_plat_loadu64:(syms.out_addr + fidx * 8);
}

// 改一个链节点（*fo 处的 v），返回下一个节点偏移（0 = 链结束）
open ls_bit64 mo_dylib_patch_node:(ls_bit64)buf,fo:(ls_bit64)fo,v:(ls_bit64)v,img_vmaddr:(ls_bit64)img_vmaddr,ibase:(ls_bit64)ibase,sbase:(ls_bit64)sbase,impcnt:(ls_bit64)impcnt,syms:(SymSoA *)syms{
    ls_bit64 is_bind = (v >> 63) & 1;
    ls_bit64 nv = 0;
    or (is_bind == 1) {
        ls_bit64 ord = v & 0xFFFFFF;
        nv = mo_dylib_bind_addr:buf,ibase:ibase,sbase:sbase,impcnt:impcnt,ord:ord,syms:syms;
    };
    or (is_bind == 0) {
        ls_bit64 tgt = v & 0xFFFFFFFFF;
        nv = img_vmaddr + tgt;
    };
    ls_plat_storeu64:(buf + fo),v:nv;
    return (v >> 51) & 0xFFF;
}


// 走一条链（从 page 内偏移 coff 开始），逐节点 patch；返回 1
open ls_bit64 mo_dylib_walk_chain:(ls_bit64)buf,fsz:(ls_bit64)fsz,img_vmaddr:(ls_bit64)img_vmaddr,ibase:(ls_bit64)ibase,sbase:(ls_bit64)sbase,impcnt:(ls_bit64)impcnt,syms:(SymSoA *)syms,seg_off:(ls_bit64)seg_off,page_off:(ls_bit64)page_off,coff:(ls_bit64)coff{
    ls_bit64 cur = coff;
    ls_bit64 more = 1;
    loop (; more == 1 ; ; ;) {
        ls_bit64 fo = seg_off + page_off + cur;
        or (fo + 8 > fsz) {
            more = 0;
        };
        or (fo + 8 <= fsz) {
            ls_bit64 v = mo_u64:buf,off:fo;
            ls_bit64 nxt = mo_dylib_patch_node:buf,fo:fo,v:v,img_vmaddr:img_vmaddr,ibase:ibase,sbase:sbase,impcnt:impcnt,syms:syms;
            or (nxt == 0) { more = 0; };
            or (nxt != 0) { cur = cur + nxt * 4; };
        };
    };
    return 1;
}

open ls_bit64 mo_dylib_patch_image:(ls_bit64)buf,fsz:(ls_bit64)fsz,img_vmaddr:(ls_bit64)img_vmaddr,syms:(SymSoA *)syms{
    // 1. 找 LC_DYLD_CHAINED_FIXUPS (0x80000034)
    ls_bit64 ncmds = mo_u32:buf,off:16;
    ls_bit64 off = 32;
    ls_bit64 fix_off = 0;
    ls_bit64 ci = 0;
    loop (; ci < ncmds ; ; ;) {
        or (off + 8 > fsz) { ci = ncmds; };
        or (off + 8 <= fsz) {
            ls_bit64 cmd = mo_u32:buf,off:off;
            ls_bit64 cmdsize = mo_u32:buf,off:(off + 4);
            or (cmd == 0x80000034) { fix_off = mo_u32:buf,off:(off + 8); };
            or (cmdsize < 8) { ci = ncmds; };
            or (cmdsize >= 8) { off = off + cmdsize; };
        };
        ci = ci + 1;
    };
    or (fix_off == 0) { return 1; };

    // 2. header
    ls_bit64 f_starts  = mo_u32:buf,off:(fix_off + 4);
    ls_bit64 f_imports = mo_u32:buf,off:(fix_off + 8);
    ls_bit64 f_symbols = mo_u32:buf,off:(fix_off + 12);
    ls_bit64 f_impcnt  = mo_u32:buf,off:(fix_off + 16);
    or (f_impcnt == 0) { return 1; };
    ls_bit64 ibase = fix_off + f_imports;
    ls_bit64 sbase = fix_off + f_symbols;
    ls_bit64 sbase_im = fix_off + f_starts;

    // 3. 逐段
    ls_bit64 seg_count = mo_u32:buf,off:sbase_im;
    ls_bit64 si = 0;
    loop (; si < seg_count ; ; ;) {
        ls_bit64 s_off = mo_u32:buf,off:(sbase_im + 4 + si * 4);
        or (s_off != 0) {
            ls_bit64 q = sbase_im + s_off;
            ls_bit64 page_size = mo_u16:buf,off:(q + 4);
            ls_bit64 seg_off = mo_u64:buf,off:(q + 8);
            ls_bit64 page_cnt = mo_u16:buf,off:(q + 20);
            ls_bit64 p = 0;
            loop (; p < page_cnt ; ; ;) {
                ls_bit64 w = mo_u16:buf,off:(q + 22 + p * 2);
                // 0xFFFF = 该页无链；0x8000 置位 = 多链（偏移指向 uint16 数组，0xFFFF 结尾）
                or (w == 0xFFFF) {
                    ls_bit64 unused_none = 0;
                };
                or (w != 0xFFFF && (w & 0x8000) == 0) {
                    ls_bit64 unused_one = mo_dylib_walk_chain:buf,fsz:fsz,img_vmaddr:img_vmaddr,ibase:ibase,sbase:sbase,impcnt:f_impcnt,syms:syms,seg_off:seg_off,page_off:(p * page_size),coff:w;
                };
                or (w != 0xFFFF && (w & 0x8000) != 0) {
                    // G17：多链 —— w & 0x7FFF 是 q 内偏移，指向一串 uint16 链头偏移
                    ls_bit64 al = q + (w & 0x7FFF);
                    ls_bit64 ai = 0;
                    ls_bit64 av = mo_u16:buf,off:(al + 0);
                    loop (; av != 0xFFFF ; ; ;) {
                        ls_bit64 unused_multi = mo_dylib_walk_chain:buf,fsz:fsz,img_vmaddr:img_vmaddr,ibase:ibase,sbase:sbase,impcnt:f_impcnt,syms:syms,seg_off:seg_off,page_off:(p * page_size),coff:av;
                        ai = ai + 1;
                        av = mo_u16:buf,off:(al + ai * 2);
                    };
                };
                p = p + 1;
            };
        };
        si = si + 1;
    };
    return 1;
}
