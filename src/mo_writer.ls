// Lian Shan Linker/src/mo_writer.ls
// Mach-O 输出写出（第一阶段：单输入直通，仅做魔数/架构占位）
//
// 设计：写纯数据到 arena，返回指针和长度，落盘交给调用方
// 规避坑：参数 ≤5；输出用 out 结构体指针回传

module mo_writer;

import mo_format;
import ls_platform;
import mo_reader;
import mo_symtab;
import ld_layout;
import mo_reloc;


open const ls_bit64 WK_OK    = 0;
open const ls_bit64 WK_ERR   = 1;

// 输出缓冲描述（调用方分配）
open bitGroup WkOut {
    ls_bit64 ptr;
    ls_bit64 len;
    ls_bit64 cap;
    ls_bit64 status;
}

open WkOut *wk_out_new:(ls_bit64)cap64{
    ls_bit64 cap = cap64;
    WkOut *o = mo_rd_grow_one:32;
    o.ptr = mo_rd_grow_one:cap;
    o.len = 0;
    o.cap = cap;
    o.status = WK_OK;
    return o;
}

open ls_bit64 wk_put1:(WkOut *)o,v64:(ls_bit64)v64{
    ls_bit64 v = v64;
    ls_plat_store1:(o.ptr + o.len),v:(v & 255);
    o.len = o.len + 1;
    return 0;
}

open ls_bit64 wk_put4:(WkOut *)o,v64:(ls_bit64)v64{
    ls_bit64 v = v64;
    wk_put1:o,v64:v;
    wk_put1:o,v64:(v >> 8);
    wk_put1:o,v64:(v >> 16);
    wk_put1:o,v64:(v >> 24);
    return 0;
}

open ls_bit64 wk_put8:(WkOut *)o,v64:(ls_bit64)v64{
    // 坑：连续两次 wk_put4(o, ...) 时第二次会丢 o.len 更新（只写 6 字节）
    //     → 一次性写 8 字节
    ls_bit64 v = v64;
    ls_bit64 base = o.len;
    ls_bit64 p = o.ptr + base;
    ls_plat_store1:(p + 0),v:(v & 255);
    ls_plat_store1:(p + 1),v:((v >> 8) & 255);
    ls_plat_store1:(p + 2),v:((v >> 16) & 255);
    ls_plat_store1:(p + 3),v:((v >> 24) & 255);
    ls_plat_store1:(p + 4),v:((v >> 32) & 255);
    ls_plat_store1:(p + 5),v:((v >> 40) & 255);
    ls_plat_store1:(p + 6),v:((v >> 48) & 255);
    ls_plat_store1:(p + 7),v:((v >> 56) & 255);
    o.len = base + 8;
    return 0;
}

// 写 16 字节定长名（不足补 0）
//   坑：函数内反复读写 o.len 会被编译器缓存 → 用局部计数，最后一次性写回
open ls_bit64 wk_put_name:(WkOut *)o,s64:(ls_bit8 *)s64,n64:(ls_bit64)n64{
    // 写 16 字节定长名：从 s 复制到遇到 \0 为止，其余补 0
    //   坑：字符串字面量在内存里是连续存放的，不能简单按 n 读完
    //       → 逐字节检查 \0，最多 16 字节
    ls_bit64 s = s64;
    ls_bit64 base = o.len;
    ls_bit64 p = o.ptr + base;
    ls_bit64 stop = 0;
    loop (ls_bit64 i = 0; i < 16 ; i = i + 1; ;) {
        ls_bit64 ch = 0;
        or (stop == 0) {
            ch = ls_plat_load1:(s + i);
            or (ch == 0) { stop = 1; ch = 0; };
        };
        ls_plat_store1:(p + i),v:ch;
    };
    o.len = base + 16;
    return 0;
}

// 写 Mach-O 64 头（占位阶段：直通单 .o）
open ls_bit64 wk_put_header:(WkOut *)o,cputype64:(ls_bit64)cputype64,ncmds64:(ls_bit64)ncmds64{
    ls_bit64 magic = 0xFEEDFACF;
    ls_bit64 cputype = cputype64;
    ls_bit64 ncmds = ncmds64;
    wk_put4:o,v64:magic;
    wk_put4:o,v64:cputype;
    wk_put4:o,v64:0x01000007;        // cpusubtype x86_64_ALL
    wk_put4:o,v64:2;                 // MH_EXECUTE
    wk_put4:o,v64:ncmds;
    wk_put4:o,v64:0;                 // sizeofcmds 稍后回填
    wk_put4:o,v64:0x1;               // MH_NOUNDEFS
    wk_put4:o,v64:0;                 // reserved
    return 0;
}

// ============================================================
// 可执行文件写出
//   load (commands: __PAGEZERO) / __TEXT(5 节) / __DATA(2 节) / __LINKEDIT
//                  + LC_SYMTAB + LC_DYSYMTAB + LC_BUILD_VERSION + LC_MAIN
//   ncmds = 7
// ============================================================

open const ls_bit64 WK_NCMDS = 8;   // PAGEZERO TEXT DATA LSLIB LINKEDIT SYMTAB BUILDVER UNIXTHREAD

// 载入命令区总大小
//   MO_BUILDVER_CMD_SIZE(24) 不够：platform/minos/sdk/ntools 之后 otool 按 32 读
open ls_bit64 wk_cmds_size:(ls_bit64)n_text_sects{
    ls_bit64 sz = 0;
    sz = sz + MO_SEGCMD64_SIZE;                        // __PAGEZERO
    sz = sz + MO_SEGCMD64_SIZE + n_text_sects * MO_SECT64_SIZE;   // __TEXT
    sz = sz + MO_SEGCMD64_SIZE + 4 * MO_SECT64_SIZE;   // __DATA (data/bss/ctor/got)
    sz = sz + MO_SEGCMD64_SIZE;                        // __LSLIB 镜像段（G1b）
    sz = sz + MO_SEGCMD64_SIZE;                        // __LINKEDIT
    sz = sz + MO_SYMTAB_CMD_SIZE;                      // 24

    sz = sz + 32;                                      // LC_BUILD_VERSION (实际 32)
    sz = sz + 184;                                     // LC_UNIXTHREAD (184)
    return sz;
}

// 写段命令头（72 字节），返回 0
//   坑：① 参数 >5 个静默丢参 ② 结构体字段跨函数赋值会被冲掉
//   → 改用「模块级暂存变量 + 每次只传 2~3 个参数」
// 坑：模块级变量在函数间不同步 → 改回结构体指针（调用方持有）
open bitGroup WkSeg {
    ls_bit64 name;
    ls_bit64 vmaddr;
    ls_bit64 vmsize;
    ls_bit64 fileoff;
    ls_bit64 filesize;
    ls_bit64 maxprot;
    ls_bit64 initprot;
    ls_bit64 nsects;
    ls_bit64 flags;
}

open ls_bit64 wk_seg_cmd:(WkOut *)o,g:(WkSeg *)g{
    // ⚠ 编译器坑（2026-11-07 实测）：
    //   指针 + 大立即数偏移（如 bufptr+672）会被折叠成错地址；
    //   但 bufptr + 变量 + 小偏移 正常。
    //   → 所有偏移都走变量累加，不做常量折叠。
    ls_bit64 v_name  = g.name;
    ls_bit64 v_vm    = g.vmaddr;
    ls_bit64 v_vs    = g.vmsize;
    ls_bit64 v_fo    = g.fileoff;
    ls_bit64 v_fs    = g.filesize;
    ls_bit64 v_max   = g.maxprot;
    ls_bit64 v_init  = g.initprot;
    ls_bit64 v_ns    = g.nsects;
    ls_bit64 v_flags = g.flags;

    ls_bit64 bufptr = o.ptr;
    ls_bit64 base = o.len;
    ls_bit64 cmd_sz = MO_SEGCMD64_SIZE + v_ns * MO_SECT64_SIZE;

    ls_plat_storeu32:(base + bufptr),v:LC_SEGMENT_64;
    ls_plat_storeu32:(base + 4 + bufptr),v:cmd_sz;
    ls_bit64 nm_stop = 0;
    loop (ls_bit64 i = 0; i < 16 ; i = i + 1; ;) {
        ls_bit64 ch = 0;
        or (nm_stop == 0) {
            ch = ls_plat_load1:(v_name + i);
            or (ch == 0) { nm_stop = 1; };
        };
        ls_plat_store1:(base + 8 + i + bufptr),v:ch;
    };
    ls_plat_storeu64:(base + 24 + bufptr),v:v_vm;
    ls_plat_storeu64:(base + 32 + bufptr),v:v_vs;
    ls_plat_storeu64:(base + 40 + bufptr),v:v_fo;
    ls_plat_storeu64:(base + 48 + bufptr),v:v_fs;
    ls_plat_storeu32:(base + 56 + bufptr),v:v_max;
    ls_plat_storeu32:(base + 60 + bufptr),v:v_init;
    ls_plat_storeu32:(base + 64 + bufptr),v:v_ns;
    ls_plat_storeu32:(base + 68 + bufptr),v:v_flags;
    o.len = base + 72;
    return 0;
}

open WkSeg *wk_seg_new:(ls_bit8 *)name{
    WkSeg *g = mo_rd_grow_one:128;
    g.name = name;
    g.vmaddr = 0; g.vmsize = 0; g.fileoff = 0; g.filesize = 0;
    g.maxprot = 0; g.initprot = 0; g.nsects = 0; g.flags = 0;
    return g;
}

// 设置段命令字段（每个函数 ≤4 参）
// 坑：拆成多个 setter（每个都传 g）会互相覆盖字段
//     → 用一个 fill 函数一次填完，字段全部在函数内赋值
// 坑：5 参就会丢参 → 拆成两个 3 参函数
open ls_bit64 wk_seg_fill_vm:(WkSeg *)g,vmaddr:(ls_bit64)vmaddr,vmsize:(ls_bit64)vmsize{
    g.vmaddr = vmaddr;
    g.vmsize = vmsize;
    return 0;
}
open ls_bit64 wk_seg_fill_file:(WkSeg *)g,fileoff:(ls_bit64)fileoff,filesize:(ls_bit64)filesize{
    g.fileoff = fileoff;
    g.filesize = filesize;
    return 0;
}
open ls_bit64 wk_seg_meta:(WkSeg *)g,maxprot:(ls_bit64)maxprot,initprot:(ls_bit64)initprot,nsects:(ls_bit64)nsects{
    g.maxprot = maxprot;
    g.initprot = initprot;
    g.nsects = nsects;
    return 0;
}



// 写节头（80 字节）
// ⚠ 参数上限 5 个 → 拆成 3 个小函数（名字 / 地址 / 尾部）
open ls_bit64 wk_sect_names:(WkOut *)o,sectname:(ls_bit8 *)sectname,segname:(ls_bit8 *)segname{
    wk_put_name:o,s64:sectname,n64:16;
    wk_put_name:o,s64:segname,n64:16;
    return 0;
}
open ls_bit64 wk_sect_addr:(WkOut *)o,addr:(ls_bit64)addr,size:(ls_bit64)size,offset:(ls_bit64)offset{
    wk_put8:o,v64:addr;
    wk_put8:o,v64:size;
    wk_put4:o,v64:offset;
    return 0;
}
open ls_bit64 wk_sect_tail:(WkOut *)o,align:(ls_bit64)align,flags:(ls_bit64)flags{
    wk_put4:o,v64:align;
    wk_put4:o,v64:0;      // reloff
    wk_put4:o,v64:0;      // nreloc
    wk_put4:o,v64:flags;
    wk_put4:o,v64:0;      // reserved1
    wk_put4:o,v64:0;
    wk_put4:o,v64:0;
    return 0;
}

// 回填 32 位字段
open ls_bit64 wk_patch4:(WkOut *)o,at64:(ls_bit64)at64,v64:(ls_bit64)v64{
    ls_bit64 at = at64;
    ls_bit64 v = v64;
    ls_plat_store1:(o.ptr + at + 0),v:(v & 255);
    ls_plat_store1:(o.ptr + at + 1),v:((v >> 8) & 255);
    ls_plat_store1:(o.ptr + at + 2),v:((v >> 16) & 255);
    ls_plat_store1:(o.ptr + at + 3),v:((v >> 24) & 255);
    return 0;
}

// 段名/节名常量（写在 .o 的字符串表，但这里直接用字面量拼接）
// 注意：连山字符串字面量可直接当指针用，长度按需给
open ls_bit64 wk_name_seg:(ls_bit64)i{
    // 0=__TEXT 1=__DATA 2=__LINKEDIT 3=__PAGEZERO
    or (i == 0) { return "__TEXT"; };
    or (i == 1) { return "__DATA"; };
    or (i == 2) { return "__LINKEDIT"; };
    return "__PAGEZERO";
}

// 把一节的内容写进输出（从各 .o 拷）
open ls_bit64 wk_copy_sect:(WkOut *)o,objs:(MoObjSoA *)objs,l:(LdLayout *)l,out_si64:(ls_bit64)out_si64{
    ls_bit64 out_si = out_si64;
    loop (ls_bit64 oi = 0; oi < objs.n_objs ; oi = oi + 1; ;) {
        loop (ls_bit64 si = 0; si < mo_load_at:objs.n_sects,i:oi; si = si + 1; ;) {
            ls_bit64 to_sec = mo_load_at:l.in_to_sec,i:(oi * 8 + si);
            or (to_sec == out_si) {
                ls_bit64 inbuf  = mo_load_at:objs.bytes,i:oi;
                ls_bit64 s_off  = mo_sect_field:objs,obj_idx:oi,si:si,field:1;
                ls_bit64 s_size = mo_sect_field:objs,obj_idx:oi,si:si,field:3;
                ls_bit64 _fo = mo_load_at:l.sec_fileoff,i:out_si;
                ls_bit64 _io2 = mo_load_at:l.in_sec_off,i:(oi * 8 + si);
                ls_bit64 dp = o.ptr + _fo + _io2;
                ls_bit64 sp = inbuf + s_off;
                // 坑：循环体内「load1 后接 store1」时若地址表达式含乘加，会被错误折叠；
                //     先算好 sp+k 与 dp+k 的局部变量再读写（ptest4 验证）
                loop (ls_bit64 k = 0; k < s_size ; k = k + 1; ;) {
                    ls_bit64 srcp = sp + k;
                    ls_bit64 dstp = dp + k;
                    ls_bit64 byte = ls_plat_load1:srcp;
                    ls_plat_store1:dstp,v:byte;
                };
            };
        };
    };
    return 0;
}

// 应用重定位补丁到输出缓冲
open ls_bit64 wk_apply_patches:(WkOut *)o,rl:(RelPatch *)rl{
    ls_bit64 i = 0;
    loop (; i < rl.n ; ; ;) {
        ls_bit64 off = mo_load_at:rl.p_off,i:i;
        ls_bit64 val = mo_load_at:rl.p_val,i:i;
        ls_bit64 len = mo_load_at:rl.p_len,i:i;
        or (len == 8) { ls_plat_store64:(o.ptr + off),v:val; };
        or (len == 4) { ls_plat_storeu32:(o.ptr + off),v:val; };
        or (len == 2) { ls_plat_storeu16:(o.ptr + off),v:val; };
        or (len == 1) { ls_plat_store1:(o.ptr + off),v:(val & 255); };
        i = i + 1;
    };
    return 0;
}

// 符号表字符串：逐字节写 + \0
open ls_bit64 wk_put_cstr:(WkOut *)o,p64:(ls_bit64)p64,n64:(ls_bit64)n64{
    ls_bit64 p = p64;
    ls_bit64 n = n64;
    ls_bit64 i = 0;
    loop (; i < n ; ; ;) {
        ls_bit64 _pb = ls_plat_load1:(p + i);
        wk_put1:o,v64:_pb;
        i = i + 1;
    };
    wk_put1:o,v64:0;
    return 0;
}

// 一次写完整 16 字节 nlist_64（strx/type/sect/desc/value）
//   坑：循环里多次 wk_put4/wk_put1 组合会丢 o.len 更新（每条只写 14 字节）
open ls_bit64 wk_put_nlist:(WkOut *)o,strx:(ls_bit64)strx,ntype:(ls_bit64)ntype,nsect:(ls_bit64)nsect,nvalue:(ls_bit64)nvalue{
    ls_bit64 base = o.len;
    ls_bit64 p = o.ptr + base;
    ls_plat_store1:(p + 0),v:(strx & 255);
    ls_plat_store1:(p + 1),v:((strx >> 8) & 255);
    ls_plat_store1:(p + 2),v:((strx >> 16) & 255);
    ls_plat_store1:(p + 3),v:((strx >> 24) & 255);
    ls_plat_store1:(p + 4),v:(ntype & 255);
    ls_plat_store1:(p + 5),v:(nsect & 255);
    ls_plat_store1:(p + 6),v:0;
    ls_plat_store1:(p + 7),v:0;
    ls_plat_store1:(p + 8),v:(nvalue & 255);
    ls_plat_store1:(p + 9),v:((nvalue >> 8) & 255);
    ls_plat_store1:(p + 10),v:((nvalue >> 16) & 255);
    ls_plat_store1:(p + 11),v:((nvalue >> 24) & 255);
    ls_plat_store1:(p + 12),v:((nvalue >> 32) & 255);
    ls_plat_store1:(p + 13),v:((nvalue >> 40) & 255);
    ls_plat_store1:(p + 14),v:((nvalue >> 48) & 255);
    ls_plat_store1:(p + 15),v:((nvalue >> 56) & 255);
    o.len = base + 16;
    return 0;
}

// 写 symtab（nlist_64 数组）+ strtab，返回 symtab 起始偏移写在 out_symoff 指针里
open ls_bit64 wk_write_symtab:(WkOut *)o,syms:(SymSoA *)syms,str_base_fileoff:(ls_bit64)unused_sbf{
    // 1. 先写 nlist 数组（占位），strtab 在它后面
    ls_bit64 nsyms = syms.n_syms;
    ls_bit64 nl_base = o.len;
    ls_bit64 i = 0;
    loop (; i < nsyms ; ; ;) {
        ls_bit64 nt0 = N_SECT | N_EXT;
        wk_put_nlist:o,strx:0,ntype:nt0,nsect:1,nvalue:0;
        i = i + 1;
    };

    // 2. 写 strtab，同时回填 n_strx
    ls_bit64 str_base = o.len;
    wk_put1:o,v64:0;       // 第一个字节 \0（空名字）
    i = 0;
    loop (; i < nsyms ; ; ;) {
        ls_bit64 strx = o.len - str_base;
        ls_bit64 nptr = mo_load_at:syms.name_ptr,i:i;
        ls_bit64 nlen = mo_load_at:syms.name_len,i:i;
        wk_put_cstr:o,p64:nptr,n64:nlen;
        // 回填 n_strx
        wk_patch4:o,at64:(nl_base + i * MO_NLIST64_SIZE + 0),v64:strx;
        ls_bit64 kind = mo_load_at:syms.kind,i:i;
        or (kind == 1) {
            ls_plat_store1:(o.ptr + nl_base + i * MO_NLIST64_SIZE + 5),v:1;
        };
        i = i + 1;
    };
    return str_base;
}

// ============================================================
// 主写出函数
//   返回 1 成功 / 0 失败
// ============================================================
open ls_bit64 mo_write_exec:(MoObjSoA *)objs,syms:(SymSoA *)syms,l:(LdLayout *)l,rl:(RelPatch *)rl,fd64:(ls_bit64)fd64{
    ls_bit64 fd = fd64;

    // 输出节在 __TEXT 内的：text(0) cstring(1) proof(4)；__DATA 内的：data(2) bss(3)
    ls_bit64 n_text_sects = 3;
    ls_bit64 cmds_size = wk_cmds_size:n_text_sects;

    // 布局复核：__text 必须在 header+cmds 之后
    ls_bit64 text_fileoff  = mo_load_at:l.sec_fileoff,i:0;
    or (text_fileoff < MO_HEADER64_SIZE + cmds_size) {
        return 0;
    };

    // 符号表放在 __LINKEDIT（文件末尾）
    // 坑：__LINKEDIT 的 fileoff 必须页对齐，否则内核加载失败（SIGKILL 无日志）
    // G1b（2026-12-18）：有 .lslib 镜像时，镜像排在 __DATA 与 __LINKEDIT 之间
    ls_bit64 img_size = l.img_size;
    ls_bit64 img_size_pg = (img_size + MO_PAGE_SIZE - 1) & (0 - MO_PAGE_SIZE);
    ls_bit64 img_fileoff = l.data_fileoff + l.data_size;
    img_fileoff = (img_fileoff + MO_PAGE_SIZE - 1) & (0 - MO_PAGE_SIZE);
    ls_bit64 symtab_fileoff = img_fileoff + img_size_pg;

    // 预估：nlist 16 字节/符号 + strtab 名字长度 + n
    ls_bit64 est = syms.n_syms * (MO_NLIST64_SIZE + 8) + 64;
    ls_bit64 total = symtab_fileoff + est + MO_PAGE_SIZE;
    WkOut *o = wk_out_new:total;

    // ===== 1. Mach-O 头 =====
    wk_put4:o,v64:MH_MAGIC_64;
    wk_put4:o,v64:CPU_TYPE_X86_64;
    wk_put4:o,v64:CPU_SUBTYPE_X86_64_ALL;
    wk_put4:o,v64:MH_EXECUTE;
    wk_put4:o,v64:WK_NCMDS;
    wk_put4:o,v64:cmds_size;
    wk_put4:o,v64:0x1;                 // MH_NOUNDEFS（无 PIE / 无 DYLDLINK：固定基址静态可执行）
    wk_put4:o,v64:0;

    // ===== 2. __PAGEZERO =====
    WkSeg *gz = wk_seg_new:"__PAGEZERO";
    wk_seg_fill_vm:gz,vmaddr:0,vmsize:MO_TEXT_VMADDR;
    wk_seg_cmd:o,g:gz;

    // ===== 3. __TEXT（__text / __cstring / __proof）=====
    ls_bit64 text_vmsize = (l.text_size + MO_PAGE_SIZE - 1) & (0 - MO_PAGE_SIZE);
    ls_bit64 t_seg_hdr = o.len;
    WkSeg *gt = wk_seg_new:"__TEXT";
    wk_seg_fill_vm:gt,vmaddr:MO_TEXT_VMADDR,vmsize:text_vmsize;
    wk_seg_fill_file:gt,fileoff:0,filesize:l.data_fileoff;
    wk_seg_meta:gt,maxprot:7,initprot:5,nsects:n_text_sects;
    wk_seg_cmd:o,g:gt;
    // __text
    wk_sect_names:o,sectname:"__text",segname:"__TEXT";
    ls_bit64 _sa1 = mo_load_at:l.sec_vmaddr,0;
    ls_bit64 _ss1 = mo_load_at:l.sec_size,0;
    ls_bit64 _so1 = mo_load_at:l.sec_fileoff,0;
    wk_sect_addr:o,addr:_sa1,size:_ss1,offset:_so1;
    wk_sect_tail:o,align:4,flags:(S_ATTR_PURE_INSTRUCTIONS | S_ATTR_SOME_INSTRUCTIONS);
    // __cstring
    wk_sect_names:o,sectname:"__cstring",segname:"__TEXT";
    ls_bit64 _sa2 = mo_load_at:l.sec_vmaddr,1;
    ls_bit64 _ss2 = mo_load_at:l.sec_size,1;
    ls_bit64 _so2 = mo_load_at:l.sec_fileoff,1;
    wk_sect_addr:o,addr:_sa2,size:_ss2,offset:_so2;
    wk_sect_tail:o,align:0,flags:S_CSTRING_LITERALS;
    // __proof（连山产物专用校验节，S_REGULAR）
    wk_sect_names:o,sectname:"__proof",segname:"__TEXT";
    ls_bit64 _sa3 = mo_load_at:l.sec_vmaddr,4;
    ls_bit64 _ss3 = mo_load_at:l.sec_size,4;
    ls_bit64 _so3 = mo_load_at:l.sec_fileoff,4;
    wk_sect_addr:o,addr:_sa3,size:_ss3,offset:_so3;
    wk_sect_tail:o,align:0,flags:S_REGULAR;

    // ===== 4. __DATA（__data / __bss）=====
    ls_bit64 data_vmsize = (l.data_size + MO_PAGE_SIZE - 1) & (0 - MO_PAGE_SIZE);
    // __DATA.filesize 必须延伸到页边界（与 __LINKEDIT.fileoff 对齐）
    // G1b：有镜像时 __DATA 的 filesize 到镜像起点为止（否则会覆盖镜像区 → 段重叠 → SIGKILL）
    ls_bit64 data_filesize = img_fileoff - l.data_fileoff;
    WkSeg *gd = wk_seg_new:"__DATA";
    wk_seg_fill_vm:gd,vmaddr:l.data_vmaddr,vmsize:data_vmsize;
    wk_seg_fill_file:gd,fileoff:l.data_fileoff,filesize:data_filesize;
    wk_seg_meta:gd,maxprot:7,initprot:3,nsects:4;
    wk_seg_cmd:o,g:gd;
    wk_sect_names:o,sectname:"__data",segname:"__DATA";
    ls_bit64 _sa4 = mo_load_at:l.sec_vmaddr,2;
    ls_bit64 _ss4 = mo_load_at:l.sec_size,2;
    ls_bit64 _so4 = mo_load_at:l.sec_fileoff,2;
    wk_sect_addr:o,addr:_sa4,size:_ss4,offset:_so4;
    wk_sect_tail:o,align:3,flags:S_REGULAR;
    wk_sect_names:o,sectname:"__bss",segname:"__DATA";
    ls_bit64 _sa5 = mo_load_at:l.sec_vmaddr,3;
    ls_bit64 _ss5 = mo_load_at:l.sec_size,3;
    wk_sect_addr:o,addr:_sa5,size:_ss5,offset:0;
    wk_sect_tail:o,align:3,flags:0x1;    // S_ZEROFILL
    // __ls_ctor（模块构造器表：普通数据节，紧跟在 __data 内容之后）
    wk_sect_names:o,sectname:"__ls_ctor",segname:"__DATA";
    ls_bit64 _sa6 = mo_load_at:l.sec_vmaddr,5;
    ls_bit64 _ss6 = mo_load_at:l.sec_size,5;
    ls_bit64 _so6 = mo_load_at:l.sec_fileoff,5;
    wk_sect_addr:o,addr:_sa6,size:_ss6,offset:_so6;
    wk_sect_tail:o,align:3,flags:S_REGULAR;
    // __got（GOT 槽：.quad 符号绝对地址；GOT_LOAD/GOT 重定位用）
    wk_sect_names:o,sectname:"__got",segname:"__DATA";
    ls_bit64 _sa7 = mo_load_at:l.sec_vmaddr,6;
    ls_bit64 _ss7 = mo_load_at:l.sec_size,6;
    ls_bit64 _so7 = mo_load_at:l.sec_fileoff,6;
    wk_sect_addr:o,addr:_sa7,size:_ss7,offset:_so7;
    wk_sect_tail:o,align:3,flags:S_REGULAR;

    // ===== 4.5 __LSLIB 镜像段（G1b：.lslib 的 __TEXT+__DATA 原样搬运）=====
    ls_bit64 img_vmaddr = l.data_vmaddr + data_vmsize;
    or (img_size > 0) {
        WkSeg *gi = wk_seg_new:"__LSLIB";
        wk_seg_fill_vm:gi,vmaddr:img_vmaddr,vmsize:img_size_pg;
        wk_seg_fill_file:gi,fileoff:img_fileoff,filesize:img_size;
        wk_seg_meta:gi,maxprot:7,initprot:7,nsects:0;
        wk_seg_cmd:o,g:gi;
    } or (1) {
        // 无镜像：写一个空的占位段（保 ncmds 恒定，写 0 大小）
        WkSeg *gi0 = wk_seg_new:"__LSLIB";
        wk_seg_fill_vm:gi0,vmaddr:img_vmaddr,vmsize:0;
        wk_seg_fill_file:gi0,fileoff:img_fileoff,filesize:0;
        wk_seg_meta:gi0,maxprot:7,initprot:7,nsects:0;
        wk_seg_cmd:o,g:gi0;
    };

    // __LINKEDIT 稍后回填（大小取决于 symtab）
    ls_bit64 le_seg_hdr = o.len;
    ls_bit64 le_vmaddr = img_vmaddr + img_size_pg;
    // 直接内联写 __LINKEDIT 段命令（72 字节），不经 WkSeg / setter
    ls_bit64 le_base = o.len;
    ls_bit64 le_p = o.ptr + le_base;
    ls_bit64 le_cmd_sz = MO_SEGCMD64_SIZE;
    ls_plat_storeu32:le_p,v:LC_SEGMENT_64;
    ls_plat_storeu32:(le_p + 4),v:le_cmd_sz;
    ls_plat_store1:(le_p + 8),v:95;   ls_plat_store1:(le_p + 9),v:95;
    ls_plat_store1:(le_p + 10),v:76;  ls_plat_store1:(le_p + 11),v:73;
    ls_plat_store1:(le_p + 12),v:78;  ls_plat_store1:(le_p + 13),v:75;
    ls_plat_store1:(le_p + 14),v:69;  ls_plat_store1:(le_p + 15),v:68;
    ls_plat_store1:(le_p + 16),v:73;  ls_plat_store1:(le_p + 17),v:84;
    ls_bit64 zi = 0;
    loop (; zi < 6 ; zi = zi + 1; ;) {
        ls_plat_store1:(le_p + 18 + zi),v:0;
    };
    ls_bit64 tmp = le_vmaddr;
    ls_plat_store1:(le_p + 24),v:(tmp & 255);
    ls_plat_store1:(le_p + 25),v:((tmp >> 8) & 255);
    ls_plat_store1:(le_p + 26),v:((tmp >> 16) & 255);
    ls_plat_store1:(le_p + 27),v:((tmp >> 24) & 255);
    ls_plat_store1:(le_p + 28),v:((tmp >> 32) & 255);
    ls_plat_store1:(le_p + 29),v:((tmp >> 40) & 255);
    ls_plat_store1:(le_p + 30),v:((tmp >> 48) & 255);
    ls_plat_store1:(le_p + 31),v:((tmp >> 56) & 255);
    ls_bit64 zj = 0;
    loop (; zj < 16 ; zj = zj + 1; ;) {
        ls_plat_store1:(le_p + 32 + zj),v:0;   // vmsize(8) + fileoff(8)
    };
    tmp = symtab_fileoff;
    loop (zj = 0; zj < 8 ; zj = zj + 1; ;) {
        ls_plat_store1:(le_p + 40 + zj),v:((tmp >> (zj * 8)) & 255);
    };
    ls_plat_storeu32:(le_p + 56),v:7;
    ls_plat_storeu32:(le_p + 60),v:1;
    ls_plat_storeu32:(le_p + 64),v:0;
    ls_plat_storeu32:(le_p + 68),v:0;
    o.len = le_base + 72;

    // ===== 5. LC_SYMTAB =====
    ls_bit64 symtab_cmd_off = o.len;
    wk_put4:o,v64:LC_SYMTAB;
    wk_put4:o,v64:MO_SYMTAB_CMD_SIZE;
    wk_put4:o,v64:symtab_fileoff;      // symoff
    wk_put4:o,v64:syms.n_syms;         // nsyms
    wk_put4:o,v64:0;                   // stroff 回填
    wk_put4:o,v64:0;                   // strsize 回填

    // ===== 7. LC_BUILD_VERSION =====
    wk_put4:o,v64:LC_BUILD_VERSION;
    wk_put4:o,v64:32;
    wk_put4:o,v64:1;       // platform = macOS
    wk_put4:o,v64:0x000D0000;   // minos 13.0
    wk_put4:o,v64:0x000D0000;   // sdk 13.0
    wk_put4:o,v64:1;       // ntools
    wk_put4:o,v64:3;       // tool = ld
    wk_put4:o,v64:0x00030000;   // version

    // ===== 8. LC_UNIXTHREAD（无 dyld 裸启动）=====
    //  cmd/cmdsize = 5 / 184 ; flavor=x86_THREAD_STATE64(4) count=42
    //  rip = __TEXT.vmaddr + entry_off
    //  坑：裸启动内核不设 %rdi/%rsi → argc/argv 必须由 _start 从栈上取
    //      （见 runtime/start.s：mov (%rsp),%rdi ; lea 8(%rsp),%rsi）
    wk_put4:o,v64:LC_UNIXTHREAD;
    wk_put4:o,v64:184;
    wk_put4:o,v64:4;       // flavor
    wk_put4:o,v64:42;      // count
    ls_bit64 ut_i = 0;
    loop (; ut_i < 42 ; ut_i = ut_i + 1; ;) {
        // rip 是第 16 个 u64（rax..r15 之后）
        or (ut_i == 16) {
            wk_put8:o,v64:(MO_TEXT_VMADDR + l.entry_off);
        };
        or (ut_i != 16) {
            wk_put8:o,v64:0;
        };
    };

    // 补齐到 __text 起点
    loop (; o.len < text_fileoff ; ; ;) {
        wk_put1:o,v64:0;
    };

    // ===== 9. 拷各节二进制 =====
    wk_copy_sect:o,objs:objs,l:l,out_si64:0;     // __text
    o.len = (mo_load_at:l.sec_fileoff,i:0) + mo_load_at:l.sec_size,i:0;
    wk_copy_sect:o,objs:objs,l:l,out_si64:1;     // __cstring
    o.len = (mo_load_at:l.sec_fileoff,i:1) + mo_load_at:l.sec_size,i:1;
    wk_copy_sect:o,objs:objs,l:l,out_si64:4;     // __proof
    o.len = (mo_load_at:l.sec_fileoff,i:4) + mo_load_at:l.sec_size,i:4;
    // 补齐到 __DATA
    ls_bit64 pad1_n = l.data_fileoff - o.len;
    ls_bit64 pad1_i = 0;
    loop (; pad1_i < pad1_n ; pad1_i = pad1_i + 1; ;) {
        wk_put1:o,v64:0;
    };
    wk_copy_sect:o,objs:objs,l:l,out_si64:2;     // __data
    o.len = (mo_load_at:l.sec_fileoff,i:2) + mo_load_at:l.sec_size,i:2;
    wk_copy_sect:o,objs:objs,l:l,out_si64:5;     // __ls_ctor
    o.len = (mo_load_at:l.sec_fileoff,i:5) + mo_load_at:l.sec_size,i:5;

    // GOT 槽（G1 用的 __got 节）：把槽值直接写进 o.ptr
    //   槽的 fileoff 在 l.sec_fileoff[6]（紧随 __ls_ctor 之后）
    ls_bit64 _gotfo = mo_load_at:l.sec_fileoff,i:6;
    or (o.len <= _gotfo) {
        ls_bit64 _gotpad = _gotfo - o.len;
        ls_bit64 _gpi = 0;
        loop (; _gpi < _gotpad ; _gpi = _gpi + 1; ;) {
            wk_put1:o,v64:0;
        };
    };
    wk_fill_got:o,syms:syms,l:l;
    ls_bit64 _gotsz = mo_load_at:l.sec_size,i:6;
    or (_gotsz > 0) {
        o.len = (mo_load_at:l.sec_fileoff,i:6) + _gotsz;
    };

    // 补齐到 __LSLIB 镜像起点
    ls_bit64 padimg_n = img_fileoff - o.len;
    ls_bit64 padimg_i = 0;
    loop (; padimg_i < padimg_n ; padimg_i = padimg_i + 1; ;) {
        wk_put1:o,v64:0;
    };
    // 写镜像内容（G1b：由 ld_main 在 syms 里留的 l.img_fileoff 指示来源）
    or (img_size > 0) {
        // G1c：镜像来自 ld_main 拼好的 blob（内存），不再读文件
        ls_bit64 img_src = l.img_src_ptr;
        ls_bit64 img_optr = o.ptr;
        ls_bit64 img_olen = o.len;
        mo_rd_copy_into:img_src,dst:img_optr,at_off:img_olen,n:img_size;
        o.len = o.len + img_size;
    };
    // 补齐到 symtab
    ls_bit64 pad2_n = symtab_fileoff - o.len;
    ls_bit64 pad2_i = 0;
    loop (; pad2_i < pad2_n ; pad2_i = pad2_i + 1; ;) {
        wk_put1:o,v64:0;
    };

    // ===== 10. 符号表 =====
    ls_bit64 nl_base = o.len;
    ls_bit64 i = 0;
    loop (; i < syms.n_syms ; ; ;) {
        // 坑（旧）：n_sect 硬编码 1、n_type 一律 N_SECT|N_EXT →
        //   数据符号被标成代码段，nm/lldb 按错节解析地址。
        // 现按符号真实归属算输出节号（1-based，__text=1 __cstring=2
        //   __data=3 __bss=4 __proof=5，见 wk_cmds_size 的节顺序）。
        ls_bit64 kd = ls_plat_loadu64:(syms.kind + i * 8);
        ls_bit64 nt = N_UNDF;
        ls_bit64 nsect = 0;
        or (kd == 1) {
            nt = N_SECT | N_EXT;
            // 物出节号：ck 记在 syms.out_sec
            nsect = ls_plat_loadu64:(syms.out_sec + i * 8);
        };
        or (kd == 3) { nt = N_UNDF | N_EXT; nsect = 0; };
        ls_bit64 _nv101 = mo_load_at:syms.out_addr,i;
        wk_put_nlist:o,strx:0,ntype:nt,nsect:nsect,nvalue:_nv101;
        i = i + 1;
    };
    ls_bit64 str_base = o.len;
    wk_put1:o,v64:0;
    i = 0;
    loop (; i < syms.n_syms ; ; ;) {
        ls_bit64 strx = o.len - str_base;
        ls_bit64 _cp102 = mo_load_at:syms.name_ptr,i;
        ls_bit64 _cl102 = mo_load_at:syms.name_len,i;
        wk_put_cstr:o,p64:_cp102,n64:_cl102;
        wk_patch4:o,at64:(nl_base + i * MO_NLIST64_SIZE),v64:strx;
        i = i + 1;
    };
    ls_bit64 str_size = o.len - str_base;

    // ===== 11. 回填 symtab cmd =====
    wk_patch4:o,at64:(symtab_cmd_off + 16),v64:str_base;
    wk_patch4:o,at64:(symtab_cmd_off + 20),v64:str_size;

    // ===== 12. 回填 __LINKEDIT =====
    ls_bit64 linkedit_size = o.len - symtab_fileoff;
    // 回填 __LINKEDIT.vmsize（+32，不是 +24！+24 是 vmaddr，会被这里覆盖）
    ls_bit64 patch = le_seg_hdr + 32;
    wk_patch8:o,at64:patch,v64:((linkedit_size + MO_PAGE_SIZE - 1) & (0 - MO_PAGE_SIZE));
    wk_patch8:o,at64:(le_seg_hdr + 48),v64:linkedit_size;   // filesize

    // ===== 13. 应用重定位 =====
    wk_apply_patches:o,rl:rl;

    // ===== 14. 落盘 =====
    ls_bit64 written = 0;
    loop (; written < o.len ; ; ;) {
        ls_bit64 chunk = o.len - written;
        or (chunk > 65536) { chunk = 65536; };
        ls_bit64 w = mo_rd_write:fd,buf:(o.ptr + written),n:chunk;
        or (w <= 0) { return 0; };
        written = written + w;
    };
    return 1;
}


// ============================================================
// GOT 槽填充（2026-12-18）
//   遍历 syms，got_off != (0-1) 的符号 → 在 __got 节对应偏移写符号地址
//   （GOT_LOAD/GOT 重定位的槽内容 = 符号的绝对地址）
// ============================================================
open ls_bit64 wk_fill_got:(WkOut *)o,syms:(SymSoA *)syms,l:(LdLayout *)l{
    ls_bit64 got_fo = mo_load_at:l.sec_fileoff,i:6;
    ls_bit64 got_sz = mo_load_at:l.sec_size,i:6;
    or (got_sz == 0) { return 0; };
    ls_bit64 ptr = o.ptr;
    ls_bit64 i = 0;
    loop (; i < syms.n_syms ; ; ;) {
        ls_bit64 go = ls_plat_loadu64:(syms.got_off + i * 8);
        or (go != (0 - 1)) {
            ls_bit64 va = ls_plat_loadu64:(syms.out_addr + i * 8);
            ls_bit64 at = got_fo + go;
            ls_plat_storeu64:(ptr + at),v:va;
        };
        i = i + 1;
    };
    return 0;
}

open ls_bit64 wk_patch8:(WkOut *)o,at64:(ls_bit64)at64,v64:(ls_bit64)v64{
    // 坑：变量位移量（v >> (k*8)）会算错 → 显式拆 8 个字节
    ls_bit64 at = at64;
    ls_bit64 v = v64;
    ls_bit64 bp = o.ptr + at;
    ls_plat_store1:(bp + 0),v:(v & 255);
    ls_plat_store1:(bp + 1),v:((v >> 8) & 255);
    ls_plat_store1:(bp + 2),v:((v >> 16) & 255);
    ls_plat_store1:(bp + 3),v:((v >> 24) & 255);
    ls_plat_store1:(bp + 4),v:((v >> 32) & 255);
    ls_plat_store1:(bp + 5),v:((v >> 40) & 255);
    ls_plat_store1:(bp + 6),v:((v >> 48) & 255);
    ls_plat_store1:(bp + 7),v:((v >> 56) & 255);
    return 0;
}
