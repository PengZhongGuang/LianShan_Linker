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
extern ls_bit64 ls_open:(ls_bit64)p,f:(ls_bit64)f,m:(ls_bit64)m;
extern ls_bit64 ls_read:(ls_bit64)fd,buf:(ls_bit64)buf,n:(ls_bit64)n;
extern ls_bit64 ls_print_str_fd:(ls_bit64)fd,p:(ls_bit64)p,n:(ls_bit64)n;
extern ls_bit64 ls_close:(ls_bit64)fd;
extern ls_bit64 ls_print_str:(ls_bit64)p,n:(ls_bit64)n;
extern ls_bit64 ls_emit_print_str:(ls_bit8*)s_ptr;
extern ls_bit64 ls_alloc:(ls_bit64)n;
extern ls_bit64 ls_print_int:(ls_bit64)v;
extern ls_bit64 ls_strlen:(ls_bit64)s;
extern ls_bit64 ls_alloc_p:(ls_bit64)n;
extern ls_bit64 ls_argv_at:(ls_bit64)argv,i:(ls_bit64)i;
extern ls_bit64 ls_arena_init:(ls_bit64)n;

// ------------------------------------------------------------
// 输入对象池
// ------------------------------------------------------------
open bitGroup MoObjSoA {
    ls_bit64 path_ptr;
    ls_bit64 path_len;
    ls_bit64 bytes;         // 整个 .o 的 arena 副本
    ls_bit64 size;
    ls_bit64 ncmds;
    ls_bit64 cmds_off;
    ls_bit64 symoff;
    ls_bit64 nsyms;
    ls_bit64 stroff;
    ls_bit64 strsize;
    ls_bit64 n_sects;       // 本 .o 内 __TEXT/__DATA 节数
    ls_bit64 sect_blk;      // 每 obj 一块 64*8，存：kind/offset/addr/size/reloff/nreloc/align/flags
    ls_bit64 ls_fp;         // 2026-12-19：__lsfinger 段在 .o 内的文件偏移（0=没有）
    ls_bit64 ls_fp_size;    // 2026-12-19：__lsfinger 段大小
    ls_bit64 n_objs;
    ls_bit64 cap_objs;
}

// ------------------------------------------------------------
// 指针步进（连山 arr[i] 会折叠 i 成 0，见 main.ls 自举坑）
// ------------------------------------------------------------
open ls_bit64 mo_load_at:(ls_bit64)base,i:(ls_bit64)i{
    ls_bit64 cur = base;
    ls_bit64 n = 0;
    loop (; n < i ; ; ;) {
        cur = cur + 8;
        n = n + 1;
    };
    // 坑：`ls_bit64 *p[] = cur; return p[0];` 会被编译器生成
    //     `movq $_mo_load_at, %rax` 且**不发出重定位** → 运行期取到 0
    //     → 直接走平台层 load
    return ls_plat_loadu64:cur;
}

open ls_bit64 mo_store_at:(ls_bit64)base,i:(ls_bit64)i,v:(ls_bit64)v{
    ls_bit64 cur = base;
    ls_bit64 n = 0;
    loop (; n < i ; ; ;) {
        cur = cur + 8;
        n = n + 1;
    };
    ls_plat_storeu64:cur,v:v;
    return 0;
}

// 读 16 位 / 32 位小端（Mach-O 全小端）
open ls_bit64 mo_u16:(ls_bit64)base,off:(ls_bit64)off{
    ls_bit64 b0 = ls_plat_load1:(base + off);
    ls_bit64 b1 = ls_plat_load1:(base + off + 1);
    return b0 | (b1 << 8);
}

open ls_bit64 mo_u32:(ls_bit64)base,off:(ls_bit64)off{
    ls_bit64 b0 = ls_plat_load1:(base + off);
    ls_bit64 b1 = ls_plat_load1:(base + off + 1);
    ls_bit64 b2 = ls_plat_load1:(base + off + 2);
    ls_bit64 b3 = ls_plat_load1:(base + off + 3);
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
}

open ls_bit64 mo_u64:(ls_bit64)base,off:(ls_bit64)off{
    ls_bit64 lo = mo_u32:base,off:off;
    ls_bit64 hi = mo_u32:base,off:(off + 4);
    return lo | (hi << 32);
}

open ls_bit64 mo_u8:(ls_bit64)base,off:(ls_bit64)off{
    return ls_plat_load1:(base + off);
}

// 读 ASCII 十进制整数（ar 成员头，固定宽度 len 字节，遇非数字停）
open ls_bit64 mo_rd_atoi:(ls_bit64)buf,off:(ls_bit64)off,len:(ls_bit64)len{
    ls_bit64 v = 0;
    ls_bit64 i = 0;
    ls_bit64 stop = 0;
    loop (; i < len && stop == 0 ; ; ;) {
        ls_bit64 c = ls_plat_load1:(buf + off + i);
        or (c < 0x30 || c > 0x39) { stop = 1; };
        or (stop == 0) { v = v * 10 + (c - 0x30); };
        i = i + 1;
    };
    return v;
}

// ------------------------------------------------------------
// 池扩容：新申请 + 老数据按 8 字节拷贝
// （连山无 realloc 语义保证，这里显式新建 + 拷）
// ------------------------------------------------------------
open ls_bit64 mo_rd_grow_one:(ls_bit64)n{ return ls_alloc:n; }

// 读文件缓冲：按 16KB 对齐分配，减少 arena 碎片
open ls_bit64 mo_alloc_file:(ls_bit64)fsz{
    ls_bit64 need = fsz + 64;
    ls_bit64 sz = 16384;
    loop (; sz < need ; ; ;) {
        sz = sz * 2;
    };
    return ls_alloc:sz;
}



open ls_bit64 mo_rd_grow:(ls_bit64)oldp,oldbytes:(ls_bit64)oldbytes,newbytes:(ls_bit64)newbytes{
    ls_bit64 nb = mo_rd_grow_one:newbytes;
    ls_bit64 i = 0;
    loop (; i < oldbytes ; ; ;) {
        ls_bit64 _lv = ls_plat_load1:(oldp + i);
        ls_plat_store1:(nb + i),v:_lv;
        i = i + 1;
    };
    return nb;
}

open ls_bit64 mo_ensure_obj_cap:(MoObjSoA *)objs{
    or (objs.n_objs < objs.cap_objs) { return 0; };
    ls_bit64 ncap = objs.cap_objs * 2;
    or (ncap == 0) { ncap = 8; };
    ls_bit64 ob = objs.cap_objs * 8;
    ls_bit64 nb = ncap * 8;
    objs.path_ptr = mo_rd_grow:objs.path_ptr,oldbytes:ob,newbytes:nb;
    objs.path_len = mo_rd_grow:objs.path_len,oldbytes:ob,newbytes:nb;
    objs.bytes    = mo_rd_grow:objs.bytes,oldbytes:ob,newbytes:nb;
    objs.size     = mo_rd_grow:objs.size,oldbytes:ob,newbytes:nb;
    objs.ncmds    = mo_rd_grow:objs.ncmds,oldbytes:ob,newbytes:nb;
    objs.cmds_off = mo_rd_grow:objs.cmds_off,oldbytes:ob,newbytes:nb;
    objs.symoff   = mo_rd_grow:objs.symoff,oldbytes:ob,newbytes:nb;
    objs.nsyms    = mo_rd_grow:objs.nsyms,oldbytes:ob,newbytes:nb;
    objs.stroff   = mo_rd_grow:objs.stroff,oldbytes:ob,newbytes:nb;
    objs.strsize  = mo_rd_grow:objs.strsize,oldbytes:ob,newbytes:nb;
    objs.n_sects  = mo_rd_grow:objs.n_sects,oldbytes:ob,newbytes:nb;
    objs.sect_blk = mo_rd_grow:objs.sect_blk,oldbytes:ob,newbytes:nb;
    objs.ls_fp    = mo_rd_grow:objs.ls_fp,oldbytes:ob,newbytes:nb;
    objs.ls_fp_size = mo_rd_grow:objs.ls_fp_size,oldbytes:ob,newbytes:nb;
    objs.cap_objs = ncap;
    return 0;
}

open MoObjSoA *mo_objs_new:(ls_bit64)init_cap{
    MoObjSoA *o = mo_rd_grow_one:512;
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
    o.ls_fp = 0;
    o.ls_fp_size = 0;
    mo_ensure_obj_cap:o;   // 预分配
    return o;
}

// ------------------------------------------------------------
// 节名 → kind（不依赖 \0，用固定 16 字节比较）
// ------------------------------------------------------------
open ls_bit64 mo_sect_kind:(ls_bit64)base,off:(ls_bit64)off{
    // sectname 16 字节：__text / __cstring / __data / __bss / __proof
    // 注意：__data 与 __bss 前 4 字符区分不开时，需看第 5 个字符
    ls_bit64 c0 = ls_plat_load1:(base + off + 0);
    ls_bit64 c1 = ls_plat_load1:(base + off + 1);
    or (c0 != 95) { return SEC_UNKNOWN; };   // '_'
    or (c1 != 95) { return SEC_UNKNOWN; };   // '_'
    ls_bit64 c2 = ls_plat_load1:(base + off + 2);
    ls_bit64 c3 = ls_plat_load1:(base + off + 3);
    ls_bit64 c4 = ls_plat_load1:(base + off + 4);
    ls_bit64 c5 = ls_plat_load1:(base + off + 5);
    // __text
    or (c2 == 116 && c3 == 101 && c4 == 120) { return SEC_TEXT; };      // tex
    // __lsgdata（连山编译器全局变量段）→ 并入 SEC_DATA 输出节
    // ★ 2026-12-21：必须排在 __lsfinger 判断之前（二者前 5 字符都是 "__ls"）
    or (c2 == 108 && c3 == 115 && c4 == 103 && c5 == 100) { return SEC_DATA; };
    // __cstring
    or (c2 == 99 && c3 == 115 && c4 == 116) { return SEC_CSTRING; };    // cst
    // __data (dat a) vs __bss (bss)
    or (c2 == 100 && c3 == 97 && c4 == 116 && c5 == 97) { return SEC_DATA; };
    or (c2 == 98 && c3 == 115 && c4 == 115) { return SEC_BSS; };        // bss
    // __proof
    or (c2 == 112 && c3 == 114 && c4 == 111) { return SEC_PROOF; };     // pro
    // __lsfinger（2026-12-19 重名问题：编译器给每个函数留「符号名+body_hash」指纹，链接器只读不输出）
    or (c2 == 108 && c3 == 115 && c4 == 102 && c5 == 105) { return SEC_FINGER; };   // _lsfi
    // __ls_ctor（模块构造器表）
    or (c2 == 108 && c3 == 115 && c4 == 95 && c5 == 99) { return SEC_CTOR; };   // _ls_c
    // __mod_init_func（C 的 __attribute__((constructor))：.quad 函数指针数组）
    or (c2 == 109 && c3 == 111 && c4 == 100 && c5 == 95) { return SEC_CTOR; };  // mod_
    return SEC_UNKNOWN;
}

open ls_bit64 mo_seg_kind:(ls_bit64)base,off:(ls_bit64)off{
    // segname 16 字节：__TEXT / __DATA / __LINKEDIT / __PAGEZERO
    ls_bit64 c2 = ls_plat_load1:(base + off + 2);
    ls_bit64 c3 = ls_plat_load1:(base + off + 3);
    or (c2 == 84 && c3 == 69) { return SEG_TEXT; };   // TE
    or (c2 == 68 && c3 == 65) { return SEG_DATA; };   // DA
    or (c2 == 76 && c3 == 73) { return SEG_LINKEDIT; }; // LI
    or (c2 == 80 && c3 == 65) { return SEG_PAGEZERO; }; // PA
    return SEG_UNKNOWN;
}

// ------------------------------------------------------------
// 解析单个 Mach-O（内存 buffer，从 off 开始，长度 n）→ 写入 objs 第 idx 槽
//   返回 1 成功 / 0 失败（失败不递增 n_objs，由调用方决定）
//   ★ 单 Mach-O 文件与 .a archive 的每个成员，都复用本函数。
// ------------------------------------------------------------
open ls_bit64 mo_parse_one:(MoObjSoA *)objs,idx:(ls_bit64)idx,buf:(ls_bit64)buf,n:(ls_bit64)n{
    or (n < MO_HEADER64_SIZE) {
        ls_emit_print_str:"lsld: file too small\n";
        return 0;
    };

    // 校验 magic
    ls_bit64 magic = mo_u32:buf,off:0;
    or (magic != MH_MAGIC_64 && magic != MH_CIGAM_64) {
        ls_emit_print_str:"lsld: not a Mach-O object\n";
        return 0;
    };

    // 3. 记字段
    // 坑：`ls_bit64 *pp[] = arr; pp[idx] = v;` 会被编译器生成
    //     `movq $符号` 且不发重定位 → 槽位写错。一律走 ls_plat_storeu64。
    //   注：path_ptr/path_len 由调用方写入槽（本函数只管 Mach-O 解析）。
    ls_plat_storeu64:(objs.bytes    + idx * 8),v:buf;
    ls_plat_storeu64:(objs.size     + idx * 8),v:n;

    ls_bit64 ncmds    = mo_u32:buf,off:16;
    ls_bit64 sizeofcmds = mo_u32:buf,off:20;
    ls_plat_storeu64:(objs.ncmds    + idx * 8),v:ncmds;
    ls_plat_storeu64:(objs.cmds_off + idx * 8),v:MO_HEADER64_SIZE;

    or (MO_HEADER64_SIZE + sizeofcmds > n) {
        ls_emit_print_str:"lsld: truncated load commands\n";
        return 0;
    };

    // 4. 遍历 load commands：找 LC_SEGMENT_64 / LC_SYMTAB
    ls_bit64 sect_blk = mo_rd_grow_one:(64 * 16);   // 每 obj 最多 8 节 × 16 字段（2026-12-21 加 macho 节号）
    ls_bit64 n_sects = 0;
    ls_bit64 n_sects_all = 0;   // 累计 Mach-O 节号（跨 segment，0-based，含被跳过节）
    ls_bit64 symoff = 0;
    ls_bit64 nsyms = 0;
    ls_bit64 stroff = 0;
    ls_bit64 strsize = 0;

    ls_bit64 cmd_off = MO_HEADER64_SIZE;
    ls_bit64 ci = 0;
    loop (; ci < ncmds ; ; ;) {
        ls_bit64 cmd = mo_u32:buf,off:cmd_off;
        ls_bit64 cmdsize = mo_u32:buf,off:(cmd_off + 4);

        or (cmd == LC_SEGMENT_64) {
            // 段内节数
            ls_bit64 nsects = mo_u32:buf,off:(cmd_off + 64);
            ls_bit64 s_off = cmd_off + MO_SEGCMD64_SIZE;
            ls_bit64 si = 0;
            loop (; si < nsects ; si = si + 1; ;) {
                ls_bit64 kind = mo_sect_kind:buf,off:(s_off + si * MO_SECT64_SIZE);
                // 2026-12-19 重名问题：__lsfinger 不进节表（不占 sec 槽），只记偏移/大小
                or (kind == SEC_FINGER) {
                    ls_bit64 fsb = s_off + si * MO_SECT64_SIZE;
                    ls_bit64 fso = mo_u32:buf,off:(fsb + 48);
                    ls_bit64 fss = mo_u64:buf,off:(fsb + 40);
                    ls_plat_storeu64:(objs.ls_fp + idx * 8),v:fso;
                    ls_plat_storeu64:(objs.ls_fp_size + idx * 8),v:fss;
                    kind = SEC_UNKNOWN;
                };
                // 只收我们要的节
                or (kind != SEC_UNKNOWN && n_sects < 8) {
                    ls_bit64 sk = kind;
                    ls_bit64 sbase = s_off + si * MO_SECT64_SIZE;
                    ls_bit64 so = mo_u32:buf,off:(sbase + 48); // offset  (+48=offset, +32=addr,+40=size)
                    ls_bit64 sa = mo_u64:buf,off:(sbase + 32); // addr
                    ls_bit64 ss = mo_u64:buf,off:(sbase + 40); // size
                    ls_bit64 rl_off2= mo_u32:buf,off:(sbase + 56); // reloff
                    ls_bit64 sn = mo_u32:buf,off:(sbase + 60); // nreloc
                    ls_bit64 al = mo_u32:buf,off:(sbase + 52); // align
                    ls_bit64 sflags = mo_u32:buf,off:(sbase + 64); // flags
                    ls_bit64 macho_idx = n_sects_all + si;
                    // 用 mo_store_at 写，避免 sbp 指针别名被优化掉
                    mo_store_at:sect_blk,i:(n_sects * 16 + 0),v:sk;
                    mo_store_at:sect_blk,i:(n_sects * 16 + 1),v:so;
                    mo_store_at:sect_blk,i:(n_sects * 16 + 2),v:sa;
                    mo_store_at:sect_blk,i:(n_sects * 16 + 3),v:ss;
                    mo_store_at:sect_blk,i:(n_sects * 16 + 4),v:rl_off2;
                    mo_store_at:sect_blk,i:(n_sects * 16 + 5),v:sn;
                    mo_store_at:sect_blk,i:(n_sects * 16 + 6),v:al;
                    mo_store_at:sect_blk,i:(n_sects * 16 + 7),v:sflags;
                    mo_store_at:sect_blk,i:(n_sects * 16 + 8),v:macho_idx;
                    n_sects = n_sects + 1;
                };
            };
            n_sects_all = n_sects_all + nsects;
        };
        or (cmd == LC_SYMTAB) {
            symoff  = mo_u32:buf,off:(cmd_off + 8);
            nsyms   = mo_u32:buf,off:(cmd_off + 12);
            stroff  = mo_u32:buf,off:(cmd_off + 16);
            strsize = mo_u32:buf,off:(cmd_off + 20);
        };

        cmd_off = cmd_off + cmdsize;
        ci = ci + 1;
    };

    mo_store_at:objs.n_sects,i:idx,v:n_sects;
    ls_plat_storeu64:(objs.sect_blk + idx * 8),v:sect_blk;
    ls_plat_storeu64:(objs.symoff   + idx * 8),v:symoff;
    ls_plat_storeu64:(objs.nsyms    + idx * 8),v:nsyms;
    ls_plat_storeu64:(objs.stroff   + idx * 8),v:stroff;
    ls_plat_storeu64:(objs.strsize  + idx * 8),v:strsize;

    return 1;
}

// ------------------------------------------------------------
// 读一个输入文件（.o 或 .a archive）
//   返回 1 成功 / 0 失败。可向 objs 写入 1 个或多个对象槽：
//     - 单个 Mach-O .o  → 1 槽
//     - .a archive       → 每个成员 .o 各 1 槽
// ------------------------------------------------------------
open ls_bit64 mo_read_obj:(MoObjSoA *)objs,path_ptr:(ls_bit64)path_ptr,path_len:(ls_bit64)path_len{
    // 1. 读文件
    ls_bit64 fd = ls_open:path_ptr,f:0,m:0;
    or (fd < 0) {
        ls_emit_print_str:"lsld: cannot open ";
        ls_print_str:path_ptr,n:path_len;
        ls_emit_print_str:"\n";
        return 0;
    };
    // 按文件实际大小分配（1MB 大块会让 arena 碎片化，且多文件时互相挤压）
    ls_bit64 fsz = ls_plat_lseek:fd,off:0,whence:2;
    ls_plat_lseek:fd,off:0,whence:0;
    ls_bit64 alloc_sz = fsz + 64;
    ls_bit64 buf = mo_alloc_file:fsz;
    ls_bit64 n = ls_read:fd,buf:buf,n:alloc_sz;
    ls_close:fd;
    or (n < 8) {
        ls_emit_print_str:"lsld: file too small\n";
        return 0;
    };

    // 2. 判断是否 archive：头 8 字节 "!<arch>\n"
    ls_bit64 is_arch = mo_is_archive:buf;
    or (is_arch == 1) {
        return mo_read_archive:objs,buf:buf,n:n,path_ptr:path_ptr,path_len:path_len;
    };

    // 3. 单个 Mach-O
    mo_ensure_obj_cap:objs;
    ls_bit64 idx = objs.n_objs;
    ls_plat_storeu64:(objs.path_ptr + idx * 8),v:path_ptr;
    ls_plat_storeu64:(objs.path_len + idx * 8),v:path_len;
    or ((mo_parse_one:objs,idx:idx,buf:buf,n:n) == 0) {
        return 0;
    };
    objs.n_objs = idx + 1;
    return 1;
}

// ------------------------------------------------------------
// 判断 buffer 是否是 ar archive（"!<arch>\n" 共 8 字节）
// ------------------------------------------------------------
open ls_bit64 mo_is_archive:(ls_bit64)buf{
    or ((mo_u32:buf,off:0) != 0x72613c21) { return 0; };   // "!<ar"（小端读）
    ls_bit64 c4 = mo_u32:buf,off:4;
    // 期待 "ch>\n"（小端读 u32 为 0x0a3e6863）
    or (c4 != 0x0a3e6863) { return 0; };
    return 1;
}

// ------------------------------------------------------------
// 解析 ar archive：遍历成员，每个 Mach-O 成员各占一槽
//   BSD 格式：成员头 60 字节（==" 结尾），其中 name 字段 "#1/NN" 表示
//   真名占 NN 字节、紧跟在头后（名字本身 + 对齐，然后是数据）。
//   经典格式（GNU）：名字字段直接是 "foo.o/"。
//   本函数两种都处理；跳过符号表成员（名字 "/" 或 "__.SYMDEF"）。
// ------------------------------------------------------------
// ------------------------------------------------------------
// G19（2026-12-18）：archive 按需拉取（惰性）
//   ld 语义：只有被「未定义引用」需要的成员才拉进来；否则不拉。
//   之前的实现是全量 parse 所有成员 → 未被引用的成员也进输出
//   （代码/bss 变大，它的 __mod_init_func 也会被调）。
//
//   helper 1: mo_name_eq  名字比较（不 import mo_symtab，避免循环依赖）
//   helper 2: mo_undef_has  「这个名字是否被 objs 的某 .o 的 nlist 当 undef 引用」
//   helper 3: mo_member_wanted  「该成员是否定义了某个被 undef 引用的符号」
// ------------------------------------------------------------
open ls_bit64 mo_name_eq:(ls_bit64)ap,al:(ls_bit64)al,bp:(ls_bit64)bp,bl:(ls_bit64)bl{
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

// 该名字是否出现在「已有 objs 的 nlist 的 undef（N_UNDF|N_EXT）」
open ls_bit64 mo_undef_has:(MoObjSoA *)objs,np:(ls_bit64)np,nl:(ls_bit64)nl{
    ls_bit64 oi = 0;
    ls_bit64 found = 0;
    loop (; oi < objs.n_objs && found == 0 ; ; ;) {
        ls_bit64 b0 = ls_plat_loadu64:(objs.bytes + oi * 8);
        ls_bit64 so = ls_plat_loadu64:(objs.symoff + oi * 8);
        ls_bit64 ns = ls_plat_loadu64:(objs.nsyms + oi * 8);
        ls_bit64 st = ls_plat_loadu64:(objs.stroff + oi * 8);
        ls_bit64 si = 0;
        loop (; si < ns && found == 0 ; ; ;) {
            ls_bit64 no = so + si * MO_NLIST64_SIZE;
            ls_bit64 nty = ls_plat_load1:(b0 + no + 4);
            // undef：N_UNDF(0x00) 且 N_EXT(1)；common（n_value>0）也算 undef-ish
            ls_bit64 nt0 = nty & 0x0E;
            or (nt0 == 0x00 && (nty & 1) != 0) {
                ls_bit64 sx = mo_u32:b0,off:no;
                ls_bit64 sname = b0 + st + sx;
                ls_bit64 slen = 0;
                ls_bit64 cc = ls_plat_load1:(sname + slen);
                loop (; cc != 0 ; ; ;) {
                    slen = slen + 1;
                    cc = ls_plat_load1:(sname + slen);
                };
                or (mo_name_eq:sname,al:slen,bp:np,bl:nl) { found = 1; };
            };
            si = si + 1;
        };
        oi = oi + 1;
    };
    return found;
}

// 该成员（mbuf 处 Mn 长）是否定义了某个「被已有 objs 需要」的符号
open ls_bit64 mo_member_wanted:(MoObjSoA *)objs,mbuf:(ls_bit64)mbuf,mlen:(ls_bit64)mlen{
    or (mlen < MO_HEADER64_SIZE) { return 0; };
    ls_bit64 ncmds = mo_u32:mbuf,off:16;
    ls_bit64 cmds = mbuf + MO_HEADER64_SIZE;
    ls_bit64 symoff = 0;
    ls_bit64 nsyms = 0;
    ls_bit64 stroff = 0;
    ls_bit64 ci = 0;
    loop (; ci < ncmds ; ; ;) {
        ls_bit64 cmd = mo_u32:cmds,off:0;
        ls_bit64 csz = mo_u32:cmds,off:4;
        or (cmd == LC_SYMTAB) {
            symoff = mo_u32:cmds,off:8;
            nsyms  = mo_u32:cmds,off:12;
            stroff = mo_u32:cmds,off:16;
        };
        cmds = cmds + csz;
        ci = ci + 1;
    };
    ls_bit64 want = 0;
    ls_bit64 si = 0;
    loop (; si < nsyms && want == 0 ; ; ;) {
        ls_bit64 no = mbuf + symoff + si * MO_NLIST64_SIZE;
        ls_bit64 nty = ls_plat_load1:(no + 4);
        ls_bit64 nt0 = nty & 0x0E;
        // 「已定义」= N_SECT|N_EXT，或 common（N_UNDF|N_EXT 且 n_value>0）
        ls_bit64 nval0 = mo_u64:no,off:8;
        ls_bit64 isdef = 0;
        or (nt0 == 0x0E && (nty & 1) != 0) { isdef = 1; };
        or (nt0 == 0x00 && (nty & 1) != 0 && nval0 > 0) { isdef = 1; };
        or (isdef == 1) {
            ls_bit64 sx = mo_u32:no,off:0;
            ls_bit64 sname = mbuf + stroff + sx;
            ls_bit64 slen = 0;
            ls_bit64 cc = ls_plat_load1:(sname + slen);
            loop (; cc != 0 ; ; ;) {
                slen = slen + 1;
                cc = ls_plat_load1:(sname + slen);
            };
            or (mo_undef_has:objs,np:sname,nl:slen) { want = 1; };
        };
        si = si + 1;
    };
    return want;
}

open ls_bit64 mo_read_archive:(MoObjSoA *)objs,buf:(ls_bit64)buf,n:(ls_bit64)n,path_ptr:(ls_bit64)path_ptr,path_len:(ls_bit64)path_len{
    // 第一遍：把成员清单（data_off/data_len）记下来，先不 parse
    ls_bit64 cap = n / 16 + 8;
    ls_bit64 mb = ls_alloc:(cap * 8);
    ls_bit64 ml = ls_alloc:(cap * 8);
    ls_bit64 mv = ls_alloc:(cap * 8);     // 已拉取标记
    ls_bit64 nm = 0;

    ls_bit64 off = 8;   // 跳过 "!<arch>\n"
    ls_bit64 done = 0;
    loop (; off + 60 <= n && done == 0 ; ; ;) {
        ls_bit64 magic1 = mo_u8:buf,off:(off + 58);
        ls_bit64 magic2 = mo_u8:buf,off:(off + 59);
        or (magic1 != 0x60 || magic2 != 0x0a) { done = 1; };
        or (done == 0) {
        ls_bit64 dsize = mo_rd_atoi:buf,off:(off + 48),len:10;
        ls_bit64 name0 = mo_u8:buf,off:(off + 0);
        ls_bit64 data_off = off + 60;
        ls_bit64 data_len = dsize;
        ls_bit64 inline_name = 0;
        or (name0 == 0x23) {
            inline_name = mo_rd_atoi:buf,off:(off + 3),len:13;
            data_off = data_off + inline_name;
            data_len = dsize - inline_name;
        };
        ls_bit64 is_symtab = 0;
        or (name0 == 0x2f) { is_symtab = 1; };
        or (name0 == 0x5f) { is_symtab = 1; };
        or (data_len < MO_HEADER64_SIZE) { is_symtab = 1; };
        or (is_symtab == 0) {
            ls_bit64 moff = buf + data_off;
            ls_bit64 mmagic = mo_u32:moff,off:0;
            or (mmagic == MH_MAGIC_64 || mmagic == MH_CIGAM_64) {
                or (nm < cap) {
                    ls_plat_storeu64:(mb + nm * 8),v:moff;
                    ls_plat_storeu64:(ml + nm * 8),v:data_len;
                    ls_plat_storeu64:(mv + nm * 8),v:0;
                    nm = nm + 1;
                };
            };
        };
        ls_bit64 step = 60 + dsize;
        or ((dsize & 1) == 1) { step = step + 1; };
        off = off + step;
        };
    };

    // 第二遍：按需拉取（迭代到不动：拉入的成员可能带新的 undef）
    ls_bit64 round = 0;
    ls_bit64 changed = 1;
    loop (; changed == 1 && round < 64 ; ; ;) {
        changed = 0;
        ls_bit64 mi = 0;
        loop (; mi < nm ; ; ;) {
            ls_bit64 live = ls_plat_loadu64:(mv + mi * 8);
            or (live == 0) {
                ls_bit64 mp = ls_plat_loadu64:(mb + mi * 8);
                ls_bit64 mlen = ls_plat_loadu64:(ml + mi * 8);
                or ((mo_member_wanted:objs,mbuf:mp,mlen:mlen) == 1) {
                    mo_ensure_obj_cap:objs;
                    ls_bit64 idx = objs.n_objs;
                    ls_plat_storeu64:(objs.path_ptr + idx * 8),v:path_ptr;
                    ls_plat_storeu64:(objs.path_len + idx * 8),v:path_len;
                    or ((mo_parse_one:objs,idx:idx,buf:mp,n:mlen) == 1) {
                        objs.n_objs = idx + 1;
                        ls_plat_storeu64:(mv + mi * 8),v:1;
                        changed = 1;
                    };
                };
            };
            mi = mi + 1;
        };
        round = round + 1;
    };

    ls_bit64 got = 0;
    ls_bit64 gi = 0;
    loop (; gi < nm ; ; ;) {
        got = got + ls_plat_loadu64:(mv + gi * 8);
        gi = gi + 1;
    };
    // 一个都没拉到：可能这个 archive 根本不需要（无可拉）→ 不当错
    //   （旧版 got==0 报 "archive has no objects" 的硬错）
    return 1;
}


// ------------------------------------------------------------
// 读本 .o 第 si 节的字段（kind/off/addr/size/reloff/nreloc/align）
// ------------------------------------------------------------
// field: 0=kind 1=offset 2=addr 3=size 4=reloff 5=nreloc 6=align 7=flags 8=macho 节号(0-based)
open ls_bit64 mo_sect_field:(MoObjSoA *)objs,obj_idx:(ls_bit64)obj_idx,si:(ls_bit64)si,field:(ls_bit64)field{
    ls_bit64 base = ls_plat_loadu64:(objs.sect_blk + obj_idx * 8);
    return mo_load_at:base,i:(si * 16 + field);
}

// 打印转发（供其它模块使用；避免各模块重复 extern 触发返回类型歧义）
open ls_bit64 mo_rd_print:(ls_bit64)p,n:(ls_bit64)n{ return ls_print_str:p,n:n; }
open ls_bit64 mo_rd_print_cstr:(ls_bit8 *)s{ ls_bit64 p = s; ls_bit64 n = ls_plat_strlen:p; return ls_print_str:p,n:n; }
open ls_bit64 mo_rd_print_int:(ls_bit64)v{ return ls_print_int:v; }
open ls_bit64 mo_rd_write:(ls_bit64)fd,buf:(ls_bit64)buf,n:(ls_bit64)n{
    // ★ 2026-12-21：原来走 ls_print_str_fd（按 \0 截断！）→ 文件尾部被截断/重写
    //   改用 ls_plat_write（write(2) 原样 n 字节）
    return ls_plat_write:fd,buf:buf,n:n;
}
open ls_bit64 mo_rd_strlen:(ls_bit64)s{ return ls_strlen:s; }
open ls_bit64 mo_rd_open:(ls_bit64)p,f:(ls_bit64)f,m:(ls_bit64)m{ return ls_open:p,f:f,m:m; }
open ls_bit64 mo_rd_close:(ls_bit64)fd{ return ls_close:fd; }
open ls_bit64 mo_rd_alloc_p:(ls_bit64)n{ return ls_alloc_p:n; }
// 拷贝 n 字节到新分配区（2026-12-18：给 -Wl,-U/-L/-l 参数切片用）
open ls_bit64 mo_rd_alloc_copy:(ls_bit64)src,n:(ls_bit64)n{
    ls_bit64 d = ls_alloc_p:(n + 1);
    ls_bit64 k = 0;
    loop (; k < n ; ; ;) {
        ls_bit64 c = ls_plat_load1:(src + k);
        ls_plat_store1:(d + k),v:c;
        k = k + 1;
    };
    ls_plat_store1:(d + n),v:0;
    return d;
}
open ls_bit64 mo_rd_argv:(ls_bit64)a,i:(ls_bit64)i{ return ls_argv_at:a,i:i; }
open ls_bit64 mo_rd_arena_init:(ls_bit64)n{ return ls_arena_init:n; }

// ------------------------------------------------------------
// G1b（2026-12-18）：.lslib 整块镜像搬运
//   读库里 __LINKEDIT 之前的全部内容（__TEXT + __DATA 的 fileoff 区），
//   作为「镜像」原样放到输出里：
//     - 库内 RIP-relative 引用（TEXT↔DATA 的相对距离）保持不变
//     - 符号地址 = 镜像 vmaddr 基址 + 库内 value
//   mo_rd_dylib_image_info: 返回 0 失败 / 1 成功；out_vm 写入库内 TEXT 起始 vmaddr
//                        （一般 0，某些库非 0 → 用它换算）
// ------------------------------------------------------------
open ls_bit64 mo_rd_dylib_image_info:(ls_bit64)path_ptr,path_len:(ls_bit64)path_len,out_len_ptr:(ls_bit64)out_len_ptr{
    ls_bit64 fd = mo_rd_open:path_ptr,f:0,m:0;
    or (fd < 0) { return 0; };
    ls_bit64 fsz = ls_plat_lseek:fd,off:0,whence:2;
    ls_plat_lseek:fd,off:0,whence:0;
    or (fsz < 32) { ls_close:fd; return 0; };
    ls_bit64 buf = mo_alloc_file:fsz;
    ls_bit64 n = ls_read:fd,buf:buf,n:(fsz + 64);
    ls_close:fd;
    or (n < 32) { return 0; };

    ls_bit64 magic = mo_u32:buf,off:0;
    or (magic != MH_MAGIC_64 && magic != MH_CIGAM_64) { return 0; };
    ls_bit64 filetype = mo_u32:buf,off:12;
    or (filetype != MH_DYLIB) { return 0; };

    ls_bit64 ncmds = mo_u32:buf,off:16;
    ls_bit64 off = 32;
    ls_bit64 le_off = fsz;   // 没有 __LINKEDIT → 整个文件
    ls_bit64 ci = 0;
    loop (; ci < ncmds ; ; ;) {
        or (off + 8 > fsz) { ci = ncmds; };
        or (off + 8 <= fsz) {
            ls_bit64 cmd = mo_u32:buf,off:off;
            ls_bit64 cmdsize = mo_u32:buf,off:(off + 4);
            or (cmd == LC_SEGMENT_64) {
                // 段名 "__LINKEDIT"？
                // 段名必须是 __LINKEDIT（10 字节）：只比 "__" 会误中 __PAGEZERO
                ls_bit64 s0 = ls_plat_load1:(buf + off + 8);
                ls_bit64 s1 = ls_plat_load1:(buf + off + 9);
                ls_bit64 s2 = ls_plat_load1:(buf + off + 10);
                ls_bit64 s3 = ls_plat_load1:(buf + off + 11);
                ls_bit64 s4 = ls_plat_load1:(buf + off + 12);
                ls_bit64 s5 = ls_plat_load1:(buf + off + 13);
                // 段名 __LINKEDIT：_ _ L I N K
                or (s0 == 95 && s1 == 95 && s2 == 76 && s3 == 73 && s4 == 78 && s5 == 75) {
                    ls_bit64 lfo = mo_u64:buf,off:(off + 40);   // fileoff
                    ls_bit64 lfs = mo_u64:buf,off:(off + 48);   // filesize
                    or (lfo < le_off) { le_off = lfo; };
                };
            };
            or (cmdsize < 8) { ci = ncmds; };
            or (cmdsize >= 8) { off = off + cmdsize; };
        };
        ci = ci + 1;
    };
    ls_plat_storeu64:out_len_ptr,v:le_off;
    return 1;
}

// 把 .lslib 的镜像内容（fileoff 0 到 le_off）写进输出缓冲区 o.ptr 的 at 位置
//   返回 1 成功 / 0 失败
open ls_bit64 mo_rd_dylib_image_copy:(ls_bit64)path_ptr,path_len:(ls_bit64)path_len,out_ptr:(ls_bit64)out_ptr,at_off:(ls_bit64)at_off,le_off:(ls_bit64)le_off{
    ls_bit64 fd = mo_rd_open:path_ptr,f:0,m:0;
    or (fd < 0) { return 0; };
    ls_bit64 fsz = ls_plat_lseek:fd,off:0,whence:2;
    ls_plat_lseek:fd,off:0,whence:0;
    or (fsz < 32) { ls_close:fd; return 0; };
    ls_bit64 buf = mo_alloc_file:fsz;
    ls_bit64 n = ls_read:fd,buf:buf,n:(fsz + 64);
    ls_close:fd;
    or (n < 32) { return 0; };
    ls_bit64 cnt = le_off;
    or (cnt > fsz) { cnt = fsz; };
    ls_bit64 i = 0;
    loop (; i < cnt ; ; ;) {
        ls_bit64 b = ls_plat_load1:(buf + i);
        ls_plat_store1:(out_ptr + at_off + i),v:b;
        i = i + 1;
    };
    return 1;
}

// G1c（2026-12-18）：把内存块 src[0..n) 拷到 dst+at_off
open ls_bit64 mo_rd_copy_into:(ls_bit64)src,dst:(ls_bit64)dst,at_off:(ls_bit64)at_off,n:(ls_bit64)n{
    ls_bit64 i = 0;
    loop (; i < n ; ; ;) {
        ls_bit64 b = ls_plat_load1:(src + i);
        ls_plat_store1:(dst + at_off + i),v:b;
        i = i + 1;
    };
    return 1;
}
