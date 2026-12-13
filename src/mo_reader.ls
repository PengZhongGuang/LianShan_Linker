// src/linker_ls/mo_reader.ls
// 读 Mach-O object：header → load commands → 节元数据 → 符号表
//
// 规避坑：
//   - 所有 SoA 下标走 mo_load_at / mo_store_at（指针步进）
//   - 函数参数 ≤5 个（避免 6+ 栈传 bug）
//   - 哨兵 -1 用 ls_bit64_symbol 比较
//   - 段内节名不靠 \0 结尾，用固定 16 字节字段

module mo_reader;

import mo_format;
import ls_platform;
extern ls_bit64 ls_open(ls_bit64 p, ls_bit64 f, ls_bit64 m);
extern ls_bit64 ls_read(ls_bit64 fd, ls_bit64 buf, ls_bit64 n);
extern ls_bit64 ls_print_str_fd(ls_bit64 fd, ls_bit64 p, ls_bit64 n);
extern ls_bit64 ls_close(ls_bit64 fd);
extern ls_bit64 ls_print_str(ls_bit64 p, ls_bit64 n);
extern ls_bit64 ls_emit_print_str(ls_bit64 s);
extern ls_bit64 ls_alloc(ls_bit64 n);
extern ls_bit64 ls_print_int(ls_bit64 v);
extern ls_bit64 ls_strlen(ls_bit64 s);
extern ls_bit64 ls_alloc_p(ls_bit64 n);
extern ls_bit64 ls_argv_at(ls_bit64 argv, ls_bit64 i);
extern ls_bit64 ls_arena_init(ls_bit64 n);

// ------------------------------------------------------------
// 输入对象池
// ------------------------------------------------------------
open bitGroup MoObjSoA {
    ls_bit64 *path_ptr;
    ls_bit64 *path_len;
    ls_bit64 *bytes;         // 整个 .o 的 arena 副本
    ls_bit64 *size;
    ls_bit64 *ncmds;
    ls_bit64 *cmds_off;
    ls_bit64 *symoff;
    ls_bit64 *nsyms;
    ls_bit64 *stroff;
    ls_bit64 *strsize;
    ls_bit64 *n_sects;       // 本 .o 内 __TEXT/__DATA 节数
    ls_bit64 *sect_blk;      // 每 obj 一块 64*8，存：kind/offset/addr/size/reloff/nreloc/align/flags
    ls_bit64 n_objs;
    ls_bit64 cap_objs;
}

// ------------------------------------------------------------
// 指针步进（连山 arr[i] 会折叠 i 成 0，见 main.ls 自举坑）
// ------------------------------------------------------------
ls_bit64 mo_load_at(ls_bit64 base, ls_bit64 i){
    ls_bit64 cur = base;
    ls_bit64 n = 0;
    loop (; n < i ; ; ;) {
        cur = cur + 8;
        n = n + 1;
    }
    // 坑：`ls_bit64 *p[] = cur; return p[0];` 会被编译器生成
    //     `movq $_mo_load_at, %rax` 且**不发出重定位** → 运行期取到 0
    //     → 直接走平台层 load
    return ls_plat_loadu64(cur);
}

ls_bit64 mo_store_at(ls_bit64 base, ls_bit64 i, ls_bit64 v){
    ls_bit64 cur = base;
    ls_bit64 n = 0;
    loop (; n < i ; ; ;) {
        cur = cur + 8;
        n = n + 1;
    }
    ls_plat_storeu64(cur, v);
    return 0;
}

// 读 16 位 / 32 位小端（Mach-O 全小端）
ls_bit64 mo_u16(ls_bit64 base, ls_bit64 off){
    ls_bit64 b0 = ls_plat_load1(base + off);
    ls_bit64 b1 = ls_plat_load1(base + off + 1);
    return b0 | (b1 << 8);
}

ls_bit64 mo_u32(ls_bit64 base, ls_bit64 off){
    ls_bit64 b0 = ls_plat_load1(base + off);
    ls_bit64 b1 = ls_plat_load1(base + off + 1);
    ls_bit64 b2 = ls_plat_load1(base + off + 2);
    ls_bit64 b3 = ls_plat_load1(base + off + 3);
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
}

ls_bit64 mo_u64(ls_bit64 base, ls_bit64 off){
    ls_bit64 lo = mo_u32(base, off);
    ls_bit64 hi = mo_u32(base, off + 4);
    return lo | (hi << 32);
}

// ------------------------------------------------------------
// 池扩容：新申请 + 老数据按 8 字节拷贝
// （连山无 realloc 语义保证，这里显式新建 + 拷）
// ------------------------------------------------------------
ls_bit64 mo_rd_grow_one(ls_bit64 n){ return ls_alloc(n); }

// 读文件缓冲：按 16KB 对齐分配，减少 arena 碎片
ls_bit64 mo_alloc_file(ls_bit64 fsz){
    ls_bit64 need = fsz + 64;
    ls_bit64 sz = 16384;
    loop (; sz < need ; ; ;) {
        sz = sz * 2;
    }
    return ls_alloc(sz);
}



ls_bit64 mo_rd_grow(ls_bit64 oldp, ls_bit64 oldbytes, ls_bit64 newbytes){
    ls_bit64 nb = mo_rd_grow_one(newbytes);
    ls_bit64 i = 0;
    loop (; i < oldbytes ; ; ;) {
        ls_plat_store1(nb + i, ls_plat_load1(oldp + i));
        i = i + 1;
    }
    return nb;
}

ls_bit64 mo_ensure_obj_cap(MoObjSoA *objs){
    or (objs.n_objs < objs.cap_objs) { return 0; };
    ls_bit64 ncap = objs.cap_objs * 2;
    or (ncap == 0) { ncap = 8; };
    ls_bit64 ob = objs.cap_objs * 8;
    ls_bit64 nb = ncap * 8;
    objs.path_ptr = mo_rd_grow(objs.path_ptr, ob, nb);
    objs.path_len = mo_rd_grow(objs.path_len, ob, nb);
    objs.bytes    = mo_rd_grow(objs.bytes,    ob, nb);
    objs.size     = mo_rd_grow(objs.size,     ob, nb);
    objs.ncmds    = mo_rd_grow(objs.ncmds,    ob, nb);
    objs.cmds_off = mo_rd_grow(objs.cmds_off, ob, nb);
    objs.symoff   = mo_rd_grow(objs.symoff,   ob, nb);
    objs.nsyms    = mo_rd_grow(objs.nsyms,    ob, nb);
    objs.stroff   = mo_rd_grow(objs.stroff,   ob, nb);
    objs.strsize  = mo_rd_grow(objs.strsize,  ob, nb);
    objs.n_sects  = mo_rd_grow(objs.n_sects,  ob, nb);
    objs.sect_blk = mo_rd_grow(objs.sect_blk, ob, nb);
    objs.cap_objs = ncap;
    return 0;
}

MoObjSoA *mo_objs_new(ls_bit64 init_cap){
    MoObjSoA *o = mo_rd_grow_one(512);
    o.n_objs = 0;
    o.cap_objs = 0;
    o.path_ptr = 0;
    o.path_len = 0;
    o.bytes    = 0;
    o.size     = 0;
    o.ncmds    = 0;
    o.cmds_off = 0;
    o.symoff   = 0;
    o.nsyms    = 0;
    o.stroff   = 0;
    o.strsize  = 0;
    o.n_sects  = 0;
    o.sect_blk = 0;
    mo_ensure_obj_cap(o);   // 预分配
    return o;
}

// ------------------------------------------------------------
// 节名 → kind（不依赖 \0，用固定 16 字节比较）
// ------------------------------------------------------------
ls_bit64 mo_sect_kind(ls_bit64 base, ls_bit64 off){
    // sectname 16 字节：__text / __cstring / __data / __bss / __proof
    // 注意：__data 与 __bss 前 4 字符区分不开时，需看第 5 个字符
    ls_bit64 c0 = ls_plat_load1(base + off + 0);
    ls_bit64 c1 = ls_plat_load1(base + off + 1);
    or (c0 != 95) { return SEC_UNKNOWN; };   // '_'
    or (c1 != 95) { return SEC_UNKNOWN; };   // '_'
    ls_bit64 c2 = ls_plat_load1(base + off + 2);
    ls_bit64 c3 = ls_plat_load1(base + off + 3);
    ls_bit64 c4 = ls_plat_load1(base + off + 4);
    ls_bit64 c5 = ls_plat_load1(base + off + 5);
    // __text
    or (c2 == 116 && c3 == 101 && c4 == 120) { return SEC_TEXT; };      // tex
    // __cstring
    or (c2 == 99 && c3 == 115 && c4 == 116) { return SEC_CSTRING; };    // cst
    // __data (dat a) vs __bss (bss)
    or (c2 == 100 && c3 == 97 && c4 == 116 && c5 == 97) { return SEC_DATA; };
    or (c2 == 98 && c3 == 115 && c4 == 115) { return SEC_BSS; };        // bss
    // __proof
    or (c2 == 112 && c3 == 114 && c4 == 111) { return SEC_PROOF; };     // pro
    return SEC_UNKNOWN;
}

ls_bit64 mo_seg_kind(ls_bit64 base, ls_bit64 off){
    // segname 16 字节：__TEXT / __DATA / __LINKEDIT / __PAGEZERO
    ls_bit64 c2 = ls_plat_load1(base + off + 2);
    ls_bit64 c3 = ls_plat_load1(base + off + 3);
    or (c2 == 84 && c3 == 69) { return SEG_TEXT; };   // TE
    or (c2 == 68 && c3 == 65) { return SEG_DATA; };   // DA
    or (c2 == 76 && c3 == 73) { return SEG_LINKEDIT; }; // LI
    or (c2 == 80 && c3 == 65) { return SEG_PAGEZERO; }; // PA
    return SEG_UNKNOWN;
}

// ------------------------------------------------------------
// 读一个 .o
//   返回 1 成功 / 0 失败
// ------------------------------------------------------------
ls_bit64 mo_read_obj(MoObjSoA *objs, ls_bit64 path_ptr, ls_bit64 path_len){
    mo_ensure_obj_cap(objs);
    ls_bit64 idx = objs.n_objs;

    // 1. 读文件
    ls_bit64 fd = ls_open(path_ptr, 0, 0);
    or (fd < 0) {
        ls_emit_print_str("lsld: cannot open ");
        ls_print_str(path_ptr, path_len);
        ls_print_str("\n", 1);
        return 0;
    };
    // 按文件实际大小分配（1MB 大块会让 arena 碎片化，且多文件时互相挤压）
    ls_bit64 fsz = ls_plat_lseek(fd, 0, 2);
    ls_plat_lseek(fd, 0, 0);
    ls_bit64 alloc_sz = fsz + 64;
    ls_bit64 buf = mo_alloc_file(fsz);
    ls_bit64 n = ls_read(fd, buf, alloc_sz);
    ls_close(fd);
    or (n < MO_HEADER64_SIZE) {
        ls_emit_print_str("lsld: file too small\n");
        return 0;
    };

    // 2. 校验 magic
    ls_bit64 magic = mo_u32(buf, 0);
    or (magic != MH_MAGIC_64 && magic != MH_CIGAM_64) {
        ls_emit_print_str("lsld: not a Mach-O object\n");
        return 0;
    };

    // 3. 记字段
    // 坑：`ls_bit64 *pp[] = arr; pp[idx] = v;` 会被编译器生成
    //     `movq $符号` 且不发重定位 → 槽位写错。一律走 ls_plat_storeu64。
    ls_plat_storeu64(objs.path_ptr + idx * 8, path_ptr);
    ls_plat_storeu64(objs.path_len + idx * 8, path_len);
    ls_plat_storeu64(objs.bytes    + idx * 8, buf);
    ls_plat_storeu64(objs.size     + idx * 8, n);

    ls_bit64 ncmds    = mo_u32(buf, 16);
    ls_bit64 sizeofcmds = mo_u32(buf, 20);
    ls_plat_storeu64(objs.ncmds    + idx * 8, ncmds);
    ls_plat_storeu64(objs.cmds_off + idx * 8, MO_HEADER64_SIZE);

    or (MO_HEADER64_SIZE + sizeofcmds > n) {
        ls_emit_print_str("lsld: truncated load commands\n");
        return 0;
    };

    // 4. 遍历 load commands：找 LC_SEGMENT_64 / LC_SYMTAB
    ls_bit64 sect_blk = mo_rd_grow_one(64 * 8);   // 每 obj 最多 8 节 × 8 字段
    ls_bit64 *sbp[] = sect_blk;
    ls_bit64 n_sects = 0;
    ls_bit64 symoff = 0;
    ls_bit64 nsyms = 0;
    ls_bit64 stroff = 0;
    ls_bit64 strsize = 0;

    ls_bit64 cmd_off = MO_HEADER64_SIZE;
    ls_bit64 ci = 0;
    loop (; ci < ncmds ; ; ;) {
        ls_bit64 cmd = mo_u32(buf, cmd_off);
        ls_bit64 cmdsize = mo_u32(buf, cmd_off + 4);

        or (cmd == LC_SEGMENT_64) {
            // 段内节数
            ls_bit64 nsects = mo_u32(buf, cmd_off + 64);
            ls_bit64 s_off = cmd_off + MO_SEGCMD64_SIZE;
            ls_bit64 si = 0;
            loop (; si < nsects ; si = si + 1; ;) {
                ls_bit64 kind = mo_sect_kind(buf, s_off + si * MO_SECT64_SIZE);
                // 只收我们要的节
                or (kind != SEC_UNKNOWN && n_sects < 8) {
                    ls_bit64 sk = kind;
                    ls_bit64 sbase = s_off + si * MO_SECT64_SIZE;
                    ls_bit64 so = mo_u32(buf, sbase + 48); // offset  (+48=offset, +32=addr,+40=size)
                    ls_bit64 sa = mo_u64(buf, sbase + 32); // addr
                    ls_bit64 ss = mo_u64(buf, sbase + 40); // size
                    ls_bit64 so2= mo_u32(buf, sbase + 56); // reloff
                    ls_bit64 sn = mo_u32(buf, sbase + 60); // nreloc
                    ls_bit64 al = mo_u32(buf, sbase + 52); // align
                    ls_bit64 sflags = mo_u32(buf, sbase + 64); // flags
                    // 用 mo_store_at 写，避免 sbp 指针别名被优化掉
                    mo_store_at(sect_blk, n_sects * 8 + 0, sk);
                    mo_store_at(sect_blk, n_sects * 8 + 1, so);
                    mo_store_at(sect_blk, n_sects * 8 + 2, sa);
                    mo_store_at(sect_blk, n_sects * 8 + 3, ss);
                    mo_store_at(sect_blk, n_sects * 8 + 4, so2);
                    mo_store_at(sect_blk, n_sects * 8 + 5, sn);
                    mo_store_at(sect_blk, n_sects * 8 + 6, al);
                    mo_store_at(sect_blk, n_sects * 8 + 7, sflags);
                    n_sects = n_sects + 1;
                };
            }
        };
        or (cmd == LC_SYMTAB) {
            symoff  = mo_u32(buf, cmd_off + 8);
            nsyms   = mo_u32(buf, cmd_off + 12);
            stroff  = mo_u32(buf, cmd_off + 16);
            strsize = mo_u32(buf, cmd_off + 20);
        };

        cmd_off = cmd_off + cmdsize;
        ci = ci + 1;
    }

    mo_store_at(objs.n_sects, idx, n_sects);
    ls_bit64 *sb[] = objs.sect_blk; sb[idx] = sect_blk;
    ls_bit64 *so[] = objs.symoff;   so[idx] = symoff;
    ls_bit64 *sn[] = objs.nsyms;    sn[idx] = nsyms;
    ls_bit64 *st[] = objs.stroff;   st[idx] = stroff;
    ls_bit64 *sz2[] = objs.strsize; sz2[idx] = strsize;

    objs.n_objs = idx + 1;
    return 1;
}

// ------------------------------------------------------------
// 读本 .o 第 si 节的字段（kind/off/addr/size/reloff/nreloc/align）
// ------------------------------------------------------------
ls_bit64 mo_sect_field(MoObjSoA *objs, ls_bit64 obj_idx, ls_bit64 si, ls_bit64 field){
    ls_bit64 *sb[] = objs.sect_blk;
    ls_bit64 base = sb[obj_idx];
    return mo_load_at(base, si * 8 + field);
}

// 打印转发（供其它模块使用；避免各模块重复 extern 触发返回类型歧义）
ls_bit64 mo_rd_print(ls_bit64 p, ls_bit64 n){ return ls_print_str(p, n); }
ls_bit64 mo_rd_print_cstr(ls_bit64 s){ return ls_emit_print_str(s); }
ls_bit64 mo_rd_print_int(ls_bit64 v){ return ls_print_int(v); }
ls_bit64 mo_rd_write(ls_bit64 fd, ls_bit64 buf, ls_bit64 n){ return ls_print_str_fd(fd, buf, n); }
ls_bit64 mo_rd_strlen(ls_bit64 s){ return ls_strlen(s); }
ls_bit64 mo_rd_open(ls_bit64 p, ls_bit64 f, ls_bit64 m){ return ls_open(p, f, m); }
ls_bit64 mo_rd_close(ls_bit64 fd){ return ls_close(fd); }
ls_bit64 mo_rd_alloc_p(ls_bit64 n){ return ls_alloc_p(n); }
ls_bit64 mo_rd_argv(ls_bit64 a, ls_bit64 i){ return ls_argv_at(a, i); }
ls_bit64 mo_rd_arena_init(ls_bit64 n){ return ls_arena_init(n); }
