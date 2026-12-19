// src/linker_ls/mo_format.ls
// Mach-O 格式常量（x86_64 macOS）
//
// 只列 lsld 用到的子集：header / segment / symtab / nlist / relocation /
// LC_MAIN / LC_LOAD_DYLIB（G1，2026-12-18 补）/ LC_ID_DYLIB。
//
// 规避坑：
//   - 全部是模块级 open const，初值可编译期折叠
//   - 不写模块级数组（连山不支持 `T a[3] = {...}`）

module mo_format;

// ===== magic =====
open const ls_bit64 MH_MAGIC_64    = 0xFEEDFACF;
open const ls_bit64 MH_CIGAM_64    = 0xCFFAEDFE;
open const ls_bit64 MH_OBJECT      = 1;          // .o
open const ls_bit64 MH_EXECUTE     = 2;          // 可执行
open const ls_bit64 MH_DYLIB       = 6;          // .lslib / .dylib（G1）

// ===== cputype =====
open const ls_bit64 CPU_TYPE_X86_64   = 0x01000007;
open const ls_bit64 CPU_SUBTYPE_X86_64_ALL = 3;
open const ls_bit64 MH_NOUNDEFS       = 0x1;
open const ls_bit64 MH_TWOLEVEL       = 0x80;

// ===== load commands =====
open const ls_bit64 LC_SEGMENT_64    = 0x19;
open const ls_bit64 LC_SYMTAB        = 0x02;
open const ls_bit64 LC_DYSYMTAB      = 0x0B;
// LC_MAIN 必须带 LC_REQ_DYLD 标志位（0x80000000），否则内核/dyld 不认
open const ls_bit64 LC_MAIN          = 0x80000028;
open const ls_bit64 LC_BUILD_VERSION = 0x32;
open const ls_bit64 LC_UNIXTHREAD    = 0x05;
// 2026-12-18（G1）：.lslib / dylib 相关
open const ls_bit64 LC_LOAD_DYLIB    = 0x0C;
open const ls_bit64 LC_ID_DYLIB      = 0x0D;

// ===== section flags =====
open const ls_bit64 S_REGULAR        = 0x0;
open const ls_bit64 S_CSTRING_LITERALS = 0x2;
open const ls_bit64 S_ATTR_PURE_INSTRUCTIONS = 0x80000000;
open const ls_bit64 S_ATTR_SOME_INSTRUCTIONS = 0x400;

// ===== nlist_64 n_type 字段 =====
open const ls_bit64 N_UNDF = 0x0;     // 未定义（本 .o 外引用）
open const ls_bit64 N_ABS  = 0x2;     // 绝对地址（链接器别动）
open const ls_bit64 N_SECT = 0xE;     // 已定义在节内
open const ls_bit64 N_EXT  = 0x1;     // 外部（global），可与 N_SECT/N_UNDF 叠加

// ===== x86_64 重定位类型（r_type 低 4 位）=====
open const ls_bit64 X86_64_RELOC_UNSIGNED   = 0;
open const ls_bit64 X86_64_RELOC_SIGNED     = 1;
open const ls_bit64 X86_64_RELOC_BRANCH     = 2;
open const ls_bit64 X86_64_RELOC_GOT_LOAD   = 3;
open const ls_bit64 X86_64_RELOC_GOT        = 4;
open const ls_bit64 X86_64_RELOC_SUBTRACTOR = 5;
open const ls_bit64 X86_64_RELOC_SIGNED_1   = 6;
open const ls_bit64 X86_64_RELOC_SIGNED_2   = 7;
open const ls_bit64 X86_64_RELOC_SIGNED_4   = 8;

// ===== 结构大小（写输出时用）=====
open const ls_bit64 MO_HEADER64_SIZE    = 32;
open const ls_bit64 MO_SEGCMD64_SIZE    = 72;
open const ls_bit64 MO_SECT64_SIZE      = 80;
open const ls_bit64 MO_SYMTAB_CMD_SIZE  = 24;
open const ls_bit64 MO_NLIST64_SIZE     = 16;
open const ls_bit64 MO_MAIN_CMD_SIZE    = 24;
open const ls_bit64 MO_BUILDVER_CMD_SIZE = 24;

// ===== 段/节名字（长度见 mo_sect_name_len）=====
open const ls_bit64 SEC_TEXT       = 1;
open const ls_bit64 SEC_CSTRING    = 2;
open const ls_bit64 SEC_DATA       = 3;
open const ls_bit64 SEC_BSS        = 4;
open const ls_bit64 SEC_PROOF      = 5;
// 模块构造器表（__DATA,__ls_ctor）：.quad 函数指针数组，runtime/start.o 的
//   _start 用 __ls_ctor_begin/__ls_ctor_end 夹住逐个调用（module §1.2.9）
open const ls_bit64 SEC_CTOR       = 6;
open const ls_bit64 SEC_GOT        = 7;   // __DATA,__got（GOT 槽：.quad 符号地址）
open const ls_bit64 SEC_FINGER     = 8;   // __TEXT,__lsfinger（2026-12-19 重名问题：函数体指纹，只读不输出）
open const ls_bit64 SEC_UNKNOWN    = 0;

open const ls_bit64 SEG_TEXT       = 1;
open const ls_bit64 SEG_DATA       = 2;
open const ls_bit64 SEG_LINKEDIT   = 3;
open const ls_bit64 SEG_PAGEZERO   = 4;
open const ls_bit64 SEG_UNKNOWN    = 0;

// 页大小
open const ls_bit64 MO_PAGE_SIZE   = 0x1000;
open const ls_bit64 MO_TEXT_VMADDR = 0x100000000;
