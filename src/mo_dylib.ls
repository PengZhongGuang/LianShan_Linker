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
open ls_bit64 mo_dylib_merge:(SymSoA *)syms,path_ptr:(ls_bit64)path_ptr,path_len:(ls_bit64)path_len{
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
                            ls_bit64 idx = sym_insert:syms,name_ptr:np,name_len:nl,kind:1,obj_idx:(0 - 1);
                            mo_store_at:syms.sect,i:idx,v:nsect;
                            // G1b（2026-12-18）：保存库内 value（镜像基址 + value = 最终地址）
                            mo_store_at:syms.value,i:idx,v:nval;
                            mo_store_at:syms.out_ext,i:idx,v:1;
                        };
                    };
                };
            };
        };
        si = si + 1;
    };
    return 1;
}

