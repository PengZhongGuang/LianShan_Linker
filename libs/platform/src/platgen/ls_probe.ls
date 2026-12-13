// src/platform/ls_probe.ls
// 连山平台探针：在**运行时**探测当前系统支持哪些指令 / 系统调用。
//
// 用途（连山开发阶段工具，不参与最终产品运行时）：
//   1. 逐个探测系统调用（syscall）是否可用 → 结果位图
//   2. 逐个探测 CPU 指令（SSE4.2 / AVX / AVX2 / BMI 等）是否可用 → 结果位图
//   3. 结果供 ls_function_generation.ls 生成「全指令函数」
//
// 限制 / 约束：
//   - 连山**没有内联汇编**，也没有模块级可变变量，
//     所以探针本体 + 状态存储都放在 .s 侧：
//         src/platform/ls_probe_x86_64_macos.s
//     本文件只负责**组织**探测流程、逐项调用、汇总结果、给出可读报告。
//   - 所有结果用位图（ls_bit64）表示，最多 64 项
//
// 符号约定：本文件 rt_ 前缀（内部），ls_plat_ 前缀（导出）

module ls_probe;
import ls_decompile;
// ------------------------------------------------------------
// .s 侧入口
// ------------------------------------------------------------
extern ls_bit64 ls_plat_probe_syscall(ls_bit64 nr);
extern ls_bit64 ls_plat_probe_cpu_feature(ls_bit64 bit);

// 位图存储（.s 侧静态变量，通过取址函数访问）
extern ls_bit64 ls_plat_syscall_bits_slot();
extern ls_bit64 ls_plat_cpu_bits_slot();

// ------------------------------------------------------------
// 系统调用编号（macOS x86_64 = 0x2000000 + BSD 号）
// ------------------------------------------------------------
open const ls_bit64 PLAT_SYS_EXIT = 1;
open const ls_bit64 PLAT_SYS_FORK = 2;
open const ls_bit64 PLAT_SYS_READ = 3;
open const ls_bit64 PLAT_SYS_WRITE = 4;
open const ls_bit64 PLAT_SYS_OPEN = 5;
open const ls_bit64 PLAT_SYS_CLOSE = 6;
open const ls_bit64 PLAT_SYS_WAIT4 = 7;
open const ls_bit64 PLAT_SYS_GETPID = 20;
open const ls_bit64 PLAT_SYS_DUP = 41;
open const ls_bit64 PLAT_SYS_PIPE = 42;
open const ls_bit64 PLAT_SYS_EXECVE = 59;
open const ls_bit64 PLAT_SYS_DUP2 = 90;
open const ls_bit64 PLAT_SYS_FCNTL = 92;
open const ls_bit64 PLAT_SYS_SOCKET = 97;
open const ls_bit64 PLAT_SYS_STAT = 188;
open const ls_bit64 PLAT_SYS_MMAP = 197;

// macOS 前缀
open const ls_bit64 PLAT_SYS_BASE = 33554432;   // 0x2000000

// ------------------------------------------------------------
// CPU 特性位（对应 CPUID 结果位）
// ------------------------------------------------------------
open const ls_bit64 PLAT_FEAT_SSE2 = 0;
open const ls_bit64 PLAT_FEAT_SSE3 = 1;
open const ls_bit64 PLAT_FEAT_SSSE3 = 2;
open const ls_bit64 PLAT_FEAT_SSE41 = 3;
open const ls_bit64 PLAT_FEAT_SSE42 = 4;
open const ls_bit64 PLAT_FEAT_AVX = 5;
open const ls_bit64 PLAT_FEAT_AVX2 = 6;
open const ls_bit64 PLAT_FEAT_BMI1 = 7;
open const ls_bit64 PLAT_FEAT_BMI2 = 8;
open const ls_bit64 PLAT_FEAT_FMA = 9;
open const ls_bit64 PLAT_FEAT_AES = 10;
open const ls_bit64 PLAT_FEAT_POPCNT = 11;
open const ls_bit64 PLAT_FEAT_LZCNT = 12;
open const ls_bit64 PLAT_FEAT_RDRAND = 13;
open const ls_bit64 PLAT_FEAT_COUNT = 14;

// ------------------------------------------------------------
// 内部：读 / 写位图（通过 .s 侧取址）
// ------------------------------------------------------------
ls_bit64 rt_bits_get(ls_bit64 slot){
    ls_bit64 *pp[] = slot;
    return pp[0];
}

ls_bit64 rt_bits_set(ls_bit64 slot, ls_bit64 v){
    ls_bit64 *pp[] = slot;
    pp[0] = v;
    return 0;
}

ls_bit64 rt_bits_or(ls_bit64 slot, ls_bit64 mask){
    ls_bit64 *pp[] = slot;
    ls_bit64 old = pp[0];
    pp[0] = old | mask;
    return 0;
}

// ------------------------------------------------------------
// rt_probe_map(nr, bit) → 可用则返回 (1<<bit)，否则 0
//   （连山 or 链要求块间不能有代码，所以用「探测+映射」函数式写法）
// ------------------------------------------------------------
ls_bit64 rt_probe_map(ls_bit64 nr, ls_bit64 bit){
    ls_bit64 r = ls_plat_probe_syscall(nr);
    ls_bit64 one = 1;
    or (r != 0) { return one << bit; };
    return 0;
}

// ------------------------------------------------------------
// rt_probe_syscalls() — 探测全部系统调用，写入位图
//   bit 顺序即探测顺序：
//     bit0 getpid   bit1 read    bit2 write   bit3 open
//     bit4 close    bit5 wait4   bit6 dup     bit7 pipe
//     bit8 dup2     bit9 fcntl   bit10 socket bit11 stat
//     bit12 mmap    bit13 fork   bit14 execve bit15 exit
// ------------------------------------------------------------
open ls_bit64 ls_plat_probe_syscalls(){
    ls_bit64 slot = ls_plat_syscall_bits_slot();
    rt_bits_set(slot, 0);
    ls_bit64 one = 1;
    ls_bit64 bits = rt_probe_map(PLAT_SYS_GETPID, 0);
    bits = bits | rt_probe_map(PLAT_SYS_READ, 1);
    bits = bits | rt_probe_map(PLAT_SYS_WRITE, 2);
    bits = bits | rt_probe_map(PLAT_SYS_OPEN, 3);
    bits = bits | rt_probe_map(PLAT_SYS_CLOSE, 4);
    bits = bits | rt_probe_map(PLAT_SYS_WAIT4, 5);
    bits = bits | rt_probe_map(PLAT_SYS_DUP, 6);
    bits = bits | rt_probe_map(PLAT_SYS_PIPE, 7);
    bits = bits | rt_probe_map(PLAT_SYS_DUP2, 8);
    bits = bits | rt_probe_map(PLAT_SYS_FCNTL, 9);
    bits = bits | rt_probe_map(PLAT_SYS_SOCKET, 10);
    bits = bits | rt_probe_map(PLAT_SYS_STAT, 11);
    bits = bits | rt_probe_map(PLAT_SYS_MMAP, 12);
    bits = bits | rt_probe_map(PLAT_SYS_FORK, 13);
    bits = bits | rt_probe_map(PLAT_SYS_EXECVE, 14);
    bits = bits | rt_probe_map(PLAT_SYS_EXIT, 15);
    rt_bits_set(slot, bits);
    return bits;
}

// rt_feat_map(bit) → 可用则返回 (1<<bit)，否则 0
ls_bit64 rt_feat_map(ls_bit64 bit){
    ls_bit64 r = ls_plat_probe_cpu_feature(bit);
    ls_bit64 one = 1;
    or (r != 0) { return one << bit; };
    return 0;
}

// ------------------------------------------------------------
// ls_plat_probe_features() — 探测全部 CPU 特性，写入位图
// ------------------------------------------------------------
open ls_bit64 ls_plat_probe_features(){
    ls_bit64 slot = ls_plat_cpu_bits_slot();
    rt_bits_set(slot, 0);
    ls_bit64 one = 1;

    ls_bit64 i = 0;
    loop (; i < PLAT_FEAT_COUNT ; ; ;) {
        ls_bit64 bit = rt_feat_map(i);
        ls_bit64 acc = rt_bits_get(slot);
        rt_bits_set(slot, acc | bit);
        i = i + 1;
    };
    return rt_bits_get(slot);
}

// ------------------------------------------------------------
// ls_plat_probe_all() — 全量探测，返回 0
// ------------------------------------------------------------
open ls_bit64 ls_plat_probe_all(){
    ls_bit64 sb = ls_plat_probe_syscalls();
    ls_bit64 cb = ls_plat_probe_features();
    ls_bit64 table_id = ls_decompile_lookup(1, 1);   // x86_64 + macOS
    or (cb == 0) {
        rt_bits_set(ls_plat_cpu_bits_slot(), ls_decompile_cpu_bits(table_id));
    };
    or (sb == 0) {
        rt_bits_set(ls_plat_syscall_bits_slot(), ls_decompile_syscall_bits(table_id));
    };
    return 0;
}

// ------------------------------------------------------------
// 读取结果
// ------------------------------------------------------------
open ls_bit64 ls_plat_probe_syscall_bits(){
    ls_bit64 slot = ls_plat_syscall_bits_slot();
    return rt_bits_get(slot);
}

open ls_bit64 ls_plat_probe_cpu_bits(){
    ls_bit64 slot = ls_plat_cpu_bits_slot();
    return rt_bits_get(slot);
}

// ------------------------------------------------------------
// 是否有某 CPU 特性
// ------------------------------------------------------------
open ls_bit64 ls_plat_has_feature(ls_bit64 bit_index){
    ls_bit64 slot = ls_plat_cpu_bits_slot();
    ls_bit64 bits = rt_bits_get(slot);
    ls_bit64 one = 1;
    ls_bit64 m = one << bit_index;
    ls_bit64 v = bits & m;
    or (v != 0) { return 1; };
    return 0;
}
