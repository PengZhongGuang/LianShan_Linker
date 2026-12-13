/* gen/ls_alloc.h
 *
 * H. 内存分配（arena / 数组头，与连山 ls_alloc / ls_array_* 对齐）
 *
 * 连山运行时数组头布局（runtime/mem.s，小端，每字段 8 字节）：
 *   [ -8 ] magic（非 0）
 *   [ -16] len（元素个数）
 *   [ -24] bytes（以字节计的容量）
 *   返回给用户的是「数据区首址」（即头部之后）。
 *
 * gen 层封装：ls_array_alloc / len / bytes / set_len / magic_ok。
 * 另提供简单 bump arena（mmap 起一块，整块释放）。
 */
#ifndef LS_GEN_ALLOC_H
#define LS_GEN_ALLOC_H

#include "ls_types.h"

#define LS_ARRAY_MAGIC 0x4C53415252UL  /* "LSARR" */

/* 数组：分配 n 字节数据区（另有 24 字节头），返回数据区首址；失败返回 0 */
ls_bit64 ls_array_alloc(ls_bit64 n);
ls_bit64 ls_array_len(ls_bit64 data);            /* 头部 len */
ls_bit64 ls_array_bytes(ls_bit64 data);          /* 头部 bytes */
ls_bit64 ls_array_set_len(ls_bit64 data, ls_bit64 len);
ls_bit64 ls_array_magic_ok(ls_bit64 data);

/* 简易 arena：mmap 一块，bump 分配，整块 munmap */
ls_bit64 ls_arena_init(ls_bit64 cap);
ls_bit64 ls_arena_alloc(ls_bit64 need);          /* 8 字节对齐 */
ls_bit64 ls_arena_reset(ls_bit64 cap);            /* 重置并保留 cap */
ls_bit64 ls_arena_destroy(void);

#endif /* LS_GEN_ALLOC_H */
