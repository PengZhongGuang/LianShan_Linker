// ls_args.ls
//
// K. 命令行参数访问（连山版）
// argv 是 char**（每个元素 8 字节指针），argv[i] = *(argv + i*8)。
// 零 syscall，只读内存。平台库无此功能，由基础库提供。
//
// 限制：不判 i 越界（与 C 版 runtime/args.s 一致）。

module ls_args;

import ls_platform;

// argv[i]：返回第 i 个参数（char* 的整数值）
open ls_bit64 ls_argv_at:(ls_bit64)argv,i:(ls_bit64)i{
    return ls_plat_loadu64:(argv + i * 8);
}
