/* gen/ls_bits.h
 *
 * E. 位运算（与 ls_plat_popcount/clz/ctz/rotl/rotr/bswap64 对齐）
 */
#ifndef LS_GEN_BITS_H
#define LS_GEN_BITS_H

#include "ls_types.h"

ls_bit64 ls_popcount(ls_bit64 x);
ls_bit64 ls_clz     (ls_bit64 x);   /* 前导 0 个数；x==0 返回 64 */
ls_bit64 ls_ctz     (ls_bit64 x);   /* 尾随 0 个数；x==0 返回 64 */
ls_bit64 ls_rotl    (ls_bit64 x, ls_bit64 k);
ls_bit64 ls_rotr    (ls_bit64 x, ls_bit64 k);
ls_bit64 ls_bswap64 (ls_bit64 x);

#endif /* LS_GEN_BITS_H */
