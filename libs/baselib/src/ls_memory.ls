// ls_memory.ls
//
// B. 内存操作（连山版）
// 平台库（libls_platform.lslib）已提供 memcpy/memmove/memset/memcmp/bzero/
// align_up/is_aligned —— 这些不在基础库重复实现，直接调 ls_plat_*。
// 本模块只保留平台层**没有**的：align_down / alignment_offset / mem_is_zero。
//
// 对齐约定：地址一律 ls_bit64 整数。

module ls_memory;

import ls_platform;

// 向下对齐：v - (v % a)；a 为 0 时直接返回 v
open ls_bit64 ls_align_down:(ls_bit64)v,a:(ls_bit64)a{
    or (a == 0) { return v; };
    return v - (v % a);
}

// 到下一个对齐边界还差多少字节；已对齐返回 0
open ls_bit64 ls_alignment_offset:(ls_bit64)v,a:(ls_bit64)a{
    or (a == 0) { return 0; };
    ls_bit64 r = v % a;
    or (r == 0) { return 0; };
    return a - r;
}

// 整片内存是否全 0（逐字节）
open ls_bit64 ls_mem_is_zero:(ls_bit64)p,n:(ls_bit64)n{
    ls_bit64 i = 0;
    ls_bit64 b = 0;
    loop (; i < n ; ; ;) {
        b = ls_plat_load1:(p + i);
        or (b != 0) { return 0; };
        i = i + 1;
    };
    return 1;
}
