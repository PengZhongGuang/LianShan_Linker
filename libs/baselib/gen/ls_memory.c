/* gen/ls_mem.c
 *
 * B. 内存操作实现
 *
 * 连山地址模型：一切地址是 ls_bit64 整数，读写用 ls_loadstore 的
 * 字节级 load/store（这里先直接 C 指针强转，等转连山时换成 ls_plat_*）。
 * 本层为 0 层基础点，C 版直接用指针，行为与 libc memcpy 等对齐。
 */
#include "ls_memory.h"

static inline unsigned char *g_p8(ls_bit64 addr) {
    return (unsigned char *)(ls_bit64_uintptr)addr;
}

ls_bit64 ls_memcpy(ls_bit64 dst, ls_bit64 src, ls_bit64 n) {
    unsigned char *d = g_p8(dst);
    const unsigned char *s = (const unsigned char *)(ls_bit64_uintptr)src;
    ls_bit64 i = 0;
    while (i < n) { d[i] = s[i]; i = i + 1; }
    return dst;
}

ls_bit64 ls_memmove(ls_bit64 dst, ls_bit64 src, ls_bit64 n) {
    unsigned char *d = g_p8(dst);
    const unsigned char *s = (const unsigned char *)(ls_bit64_uintptr)src;
    if (d == s || n == 0) { return dst; }
    if (d < s) {
        ls_bit64 i = 0;
        while (i < n) { d[i] = s[i]; i = i + 1; }
    } else {
        ls_bit64 i = n;
        while (i > 0) { i = i - 1; d[i] = s[i]; }
    }
    return dst;
}

ls_bit64 ls_memset(ls_bit64 dst, ls_bit64 c, ls_bit64 n) {
    unsigned char *d = g_p8(dst);
    unsigned char b = (unsigned char)(c & 0xFF);
    ls_bit64 i = 0;
    while (i < n) { d[i] = b; i = i + 1; }
    return dst;
}

ls_bit64 ls_memcmp(ls_bit64 a, ls_bit64 b, ls_bit64 n) {
    const unsigned char *x = (const unsigned char *)(ls_bit64_uintptr)a;
    const unsigned char *y = (const unsigned char *)(ls_bit64_uintptr)b;
    ls_bit64 i = 0;
    while (i < n) {
        if (x[i] != y[i]) {
            return (ls_bit64)((ls_bit64)x[i] - (ls_bit64)y[i]);
        }
        i = i + 1;
    }
    return 0;
}

ls_bit64 ls_bzero(ls_bit64 p, ls_bit64 n) {
    return ls_memset(p, 0, n);
}

ls_bit64 ls_mem_is_zero(ls_bit64 p, ls_bit64 n) {
    const unsigned char *x = (const unsigned char *)(ls_bit64_uintptr)p;
    ls_bit64 i = 0;
    while (i < n) { if (x[i] != 0) { return 0; } i = i + 1; }
    return 1;
}

ls_bit64 ls_mem_is_pattern(ls_bit64 p, ls_bit64 byte, ls_bit64 n) {
    const unsigned char *x = (const unsigned char *)(ls_bit64_uintptr)p;
    unsigned char b = (unsigned char)(byte & 0xFF);
    ls_bit64 i = 0;
    while (i < n) { if (x[i] != b) { return 0; } i = i + 1; }
    return 1;
}

ls_bit64 ls_align_up(ls_bit64 v, ls_bit64 a) {
    return (v + a - 1) & ~(a - 1);
}

ls_bit64 ls_align_down(ls_bit64 v, ls_bit64 a) {
    return v & ~(a - 1);
}

ls_bit64 ls_is_aligned(ls_bit64 v, ls_bit64 a) {
    return (v & (a - 1)) == 0;
}

ls_bit64 ls_alignment_offset(ls_bit64 p, ls_bit64 a) {
    return (a - (p & (a - 1))) & (a - 1);
}
