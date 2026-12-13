/* gen/ls_memory.h
 *
 * B. 内存操作（与 C 标准库对齐 + 连山 ls_plat_mem 系列语义一致）
 *
 *   参数一律用 ls_bit64 地址（连山无 void*，一切地址是整数）：
 *   这是连山平台层的统一约定（见 ls_platform.ls 门面）。
 */
#ifndef LS_GEN_MEM_H
#define LS_GEN_MEM_H

#include "ls_types.h"

/* 与 libc 同名但连山地址模型：参数为整数地址 */
ls_bit64 ls_memcpy (ls_bit64 dst, ls_bit64 src, ls_bit64 n);
ls_bit64 ls_memmove(ls_bit64 dst, ls_bit64 src, ls_bit64 n);
ls_bit64 ls_memset (ls_bit64 dst, ls_bit64 c,  ls_bit64 n);
ls_bit64 ls_memcmp (ls_bit64 a,   ls_bit64 b,  ls_bit64 n);
ls_bit64 ls_bzero  (ls_bit64 p,   ls_bit64 n);

/* 判零 / 判模式 */
ls_bit64 ls_mem_is_zero   (ls_bit64 p, ls_bit64 n);
ls_bit64 ls_mem_is_pattern(ls_bit64 p, ls_bit64 byte, ls_bit64 n);

/* 对齐（纯算术，与 ls_plat_align_up / is_aligned 一致） */
ls_bit64 ls_align_up           (ls_bit64 v, ls_bit64 a);
ls_bit64 ls_align_down         (ls_bit64 v, ls_bit64 a);
ls_bit64 ls_is_aligned         (ls_bit64 v, ls_bit64 a);
ls_bit64 ls_alignment_offset   (ls_bit64 p, ls_bit64 a);

#endif /* LS_GEN_MEM_H */
