// src/platform/ls_gen_syscall.ls
// 连山平台代码生成器 —— syscall / mmap / 文件 IO 族。
//
// ============================================================
// 【归属】
// ============================================================
//   F. syscall 族    ls_plat_syscall0..6（转调 .s 侧 _ls_plat_syscallN_raw）
//   G. mmap 族       ls_plat_mmap / munmap / mprotect
//   H. 文件 IO 原语  ls_plat_open / read / write / close / lseek
//
// ============================================================
// 【为什么不能直接生成 syscall】
// ============================================================
//   连山没有 syscall 语法。真正的指令级入口在
//   src/platform/ls_platform_syscall_x86_64_macos.s 的 _ls_plat_syscallN_raw，
//   本分片只产「连山包装 + 契约」。
//   ⚠️ 汇编层符号必须带 _raw 后缀，否则与生成函数同名 → duplicate symbol。
//
// ============================================================
// 【命名】rt_gs_emit_*（generation syscall）
// 【缓冲】全部经 ls_gen_buf 的 rt_gb_* 原语写入
// ============================================================

module ls_gen_syscall;

import ls_gen_buf;

// ============================================================
// F. syscall 族
//
// ⚠️ 这里产出的连山包装函数**不自己发 syscall**：
//   连山没有 syscall 语法，真正的入口在
//   src/platform/ls_platform_syscall_x86_64_macos.s 的 _ls_plat_syscallN_raw。
//   本组只负责把 raw 入口以 ls_plat_syscallN 的名字导出到门面。
//
// 返回值约定：>= 0 成功；< 0 失败（-errno）
// ============================================================
open ls_bit64 rt_gs_emit_syscall(){
    rt_gb_puts("\n// ---- syscall 族 ----\n");
    rt_gb_puts("// 通用入口：nr 是 Darwin BSD syscall 号（不含 0x2000000 偏移）\n");
    rt_gb_puts("// 返回值 >= 0 成功；< 0 失败（-errno）\n");
    rt_gb_puts("open ls_bit64 ls_plat_syscall6(ls_bit64 nr, ls_bit64 a1, ls_bit64 a2,\n");
    rt_gb_puts("                              ls_bit64 a3, ls_bit64 a4, ls_bit64 a5,\n");
    rt_gb_puts("                              ls_bit64 a6){\n");
    rt_gb_puts("    return ls_plat_syscall6_raw(nr, a1, a2, a3, a4, a5, a6);\n");
    rt_gb_puts("}\n");

    rt_gb_puts("open ls_bit64 ls_plat_syscall5(ls_bit64 nr, ls_bit64 a1, ls_bit64 a2,\n");
    rt_gb_puts("                              ls_bit64 a3, ls_bit64 a4, ls_bit64 a5){\n");
    rt_gb_puts("    return ls_plat_syscall5_raw(nr, a1, a2, a3, a4, a5);\n");
    rt_gb_puts("}\n");

    rt_gb_puts("open ls_bit64 ls_plat_syscall4(ls_bit64 nr, ls_bit64 a1, ls_bit64 a2,\n");
    rt_gb_puts("                              ls_bit64 a3, ls_bit64 a4){\n");
    rt_gb_puts("    return ls_plat_syscall4_raw(nr, a1, a2, a3, a4);\n");
    rt_gb_puts("}\n");

    rt_gb_puts("open ls_bit64 ls_plat_syscall3(ls_bit64 nr, ls_bit64 a1, ls_bit64 a2,\n");
    rt_gb_puts("                              ls_bit64 a3){\n");
    rt_gb_puts("    return ls_plat_syscall3_raw(nr, a1, a2, a3);\n");
    rt_gb_puts("}\n");

    rt_gb_puts("open ls_bit64 ls_plat_syscall2(ls_bit64 nr, ls_bit64 a1, ls_bit64 a2){\n");
    rt_gb_puts("    return ls_plat_syscall2_raw(nr, a1, a2);\n");
    rt_gb_puts("}\n");

    rt_gb_puts("open ls_bit64 ls_plat_syscall1(ls_bit64 nr, ls_bit64 a1){\n");
    rt_gb_puts("    return ls_plat_syscall1_raw(nr, a1);\n");
    rt_gb_puts("}\n");

    rt_gb_puts("open ls_bit64 ls_plat_syscall0(ls_bit64 nr){\n");
    rt_gb_puts("    return ls_plat_syscall0_raw(nr);\n");
    rt_gb_puts("}\n");
    return 0;
}

// ============================================================
// G. mmap 族
//
// Darwin syscall 号：mmap=197  munmap=73  mprotect=74
// 常量按 Darwin 定义硬编码（生成产物只面向 macOS，不跨平台）
// ============================================================
open ls_bit64 rt_gs_emit_mmap(){
    rt_gb_puts("\n// ---- mmap 族 ----\n");
    rt_gb_puts("// prot\n");
    rt_gb_puts("open const ls_bit64 PLAT_PROT_NONE   = 0;\n");
    rt_gb_puts("open const ls_bit64 PLAT_PROT_READ   = 1;\n");
    rt_gb_puts("open const ls_bit64 PLAT_PROT_WRITE  = 2;\n");
    rt_gb_puts("open const ls_bit64 PLAT_PROT_EXEC   = 4;\n");
    rt_gb_puts("// flags\n");
    rt_gb_puts("open const ls_bit64 PLAT_MAP_SHARED  = 1;\n");
    rt_gb_puts("open const ls_bit64 PLAT_MAP_PRIVATE = 2;\n");
    rt_gb_puts("open const ls_bit64 PLAT_MAP_ANON    = 4096;\n");
    rt_gb_puts("open const ls_bit64 PLAT_MAP_FAILED  = 0 - 1;\n");

    rt_gb_puts("// mmap(addr, len, prot, flags, fd, off) -> 映射地址 / <0 失败\n");
    rt_gb_puts("// 典型用法：ls_plat_mmap(0, n, PLAT_PROT_READ|PLAT_PROT_WRITE,\n");
    rt_gb_puts("//                        PLAT_MAP_PRIVATE|PLAT_MAP_ANON, -1, 0)\n");
    rt_gb_puts("open ls_bit64 ls_plat_mmap(ls_bit64 addr, ls_bit64 len, ls_bit64 prot,\n");
    rt_gb_puts("                            ls_bit64 flags, ls_bit64 fd, ls_bit64 off){\n");
    rt_gb_puts("    return ls_plat_syscall6(197, addr, len, prot, flags, fd, off);\n");
    rt_gb_puts("}\n");

    rt_gb_puts("open ls_bit64 ls_plat_munmap(ls_bit64 addr, ls_bit64 len){\n");
    rt_gb_puts("    return ls_plat_syscall2(73, addr, len);\n");
    rt_gb_puts("}\n");

    rt_gb_puts("open ls_bit64 ls_plat_mprotect(ls_bit64 addr, ls_bit64 len, ls_bit64 prot){\n");
    rt_gb_puts("    return ls_plat_syscall3(74, addr, len, prot);\n");
    rt_gb_puts("}\n");
    return 0;
}

// ============================================================
// H. 文件 IO 原语
//
// Darwin syscall 号：read=3  write=4  open=5  close=6  lseek=199
// 与生成器内部的 ls_plat_emit_* 分开：emit_* 是「生成器自己落盘用」，
// 这里是「业务代码可用」的导出接口。
// ============================================================
open ls_bit64 rt_gs_emit_file_io(){
    rt_gb_puts("\n// ---- 文件 IO 原语 ----\n");
    rt_gb_puts("// open 常量（Darwin）\n");
    rt_gb_puts("open const ls_bit64 PLAT_O_RDONLY    = 0;\n");
    rt_gb_puts("open const ls_bit64 PLAT_O_WRONLY    = 1;\n");
    rt_gb_puts("open const ls_bit64 PLAT_O_RDWR      = 2;\n");
    rt_gb_puts("open const ls_bit64 PLAT_O_CREAT     = 512;\n");
    rt_gb_puts("open const ls_bit64 PLAT_O_TRUNC     = 1024;\n");
    rt_gb_puts("open const ls_bit64 PLAT_O_APPEND    = 8;\n");
    rt_gb_puts("// lseek whence\n");
    rt_gb_puts("open const ls_bit64 PLAT_SEEK_SET    = 0;\n");
    rt_gb_puts("open const ls_bit64 PLAT_SEEK_CUR    = 1;\n");
    rt_gb_puts("open const ls_bit64 PLAT_SEEK_END    = 2;\n");

    rt_gb_puts("// open(path, flags, mode) -> fd / <0 失败。path 需 NUL 结尾\n");
    rt_gb_puts("open ls_bit64 ls_plat_open(ls_bit64 path, ls_bit64 flags, ls_bit64 mode){\n");
    rt_gb_puts("    return ls_plat_syscall3(5, path, flags, mode);\n");
    rt_gb_puts("}\n");

    rt_gb_puts("// read(fd, buf, n) -> 读到字节数 / <0 失败\n");
    rt_gb_puts("open ls_bit64 ls_plat_read(ls_bit64 fd, ls_bit64 buf, ls_bit64 n){\n");
    rt_gb_puts("    return ls_plat_syscall3(3, fd, buf, n);\n");
    rt_gb_puts("}\n");

    rt_gb_puts("// write(fd, buf, n) -> 写入字节数 / <0 失败\n");
    rt_gb_puts("open ls_bit64 ls_plat_write(ls_bit64 fd, ls_bit64 buf, ls_bit64 n){\n");
    rt_gb_puts("    return ls_plat_syscall3(4, fd, buf, n);\n");
    rt_gb_puts("}\n");

    rt_gb_puts("// close(fd) -> 0 / <0 失败\n");
    rt_gb_puts("open ls_bit64 ls_plat_close(ls_bit64 fd){\n");
    rt_gb_puts("    return ls_plat_syscall1(6, fd);\n");
    rt_gb_puts("}\n");

    rt_gb_puts("// lseek(fd, off, whence) -> 新偏移 / <0 失败\n");
    rt_gb_puts("open ls_bit64 ls_plat_lseek(ls_bit64 fd, ls_bit64 off, ls_bit64 whence){\n");
    rt_gb_puts("    return ls_plat_syscall3(199, fd, off, whence);\n");
    rt_gb_puts("}\n");
    return 0;
}

