/* gen/ls_bits.c
 *
 * E. 位运算实现（可移植无内建，纯移位循环）
 */
#include "ls_bits.h"

ls_bit64 ls_popcount(ls_bit64 x) {
    ls_bit64 n = 0;
    while (x) { x = x & (x - 1); n = n + 1; }
    return n;
}

ls_bit64 ls_clz(ls_bit64 x) {
    if (x == 0) { return 64; }
    ls_bit64 n = 0;
    ls_bit64 top = (ls_bit64)1 << 63;
    while ((x & top) == 0) { x = x << 1; n = n + 1; }
    return n;
}

ls_bit64 ls_ctz(ls_bit64 x) {
    if (x == 0) { return 64; }
    ls_bit64 n = 0;
    while ((x & 1) == 0) { x = x >> 1; n = n + 1; }
    return n;
}

ls_bit64 ls_rotl(ls_bit64 x, ls_bit64 k) {
    k = k & 63;
    if (k == 0) { return x; }
    /* 逻辑左移 k，再补右移 (64-k) 的低位 */
    return (x << k) | (x >> (64 - k));
}

ls_bit64 ls_rotr(ls_bit64 x, ls_bit64 k) {
    k = k & 63;
    if (k == 0) { return x; }
    /* 逻辑右移 k，再补左移 (64-k) —— 需掩码避免算术右移高 1 */
    ls_bit64 lo = x >> k;
    lo = lo & ((k == 0) ? ~(ls_bit64)0 : (((ls_bit64)1 << (64 - k)) - 1));
    return lo | (x << (64 - k));
}

ls_bit64 ls_bswap64(ls_bit64 x) {
    return ((x & 0x00000000000000FFULL) << 56) |
           ((x & 0x000000000000FF00ULL) << 40) |
           ((x & 0x0000000000FF0000ULL) << 24) |
           ((x & 0x00000000FF000000ULL) << 8)  |
           ((x & 0x000000FF00000000ULL) >> 8)  |
           ((x & 0x0000FF0000000000ULL) >> 24) |
           ((x & 0x00FF000000000000ULL) >> 40) |
           ((x & 0xFF00000000000000ULL) >> 56);
}
