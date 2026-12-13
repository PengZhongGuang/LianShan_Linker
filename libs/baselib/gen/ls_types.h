/* gen/ls_types.h
 *
 * A. 定宽基础类型（0 层自包含，不依赖编译器 API 头）
 *
 * 与编译器 include/lianshan.h 的类型定义逐一对齐；本层作为基础库地基，
 * 自带类型定义以保持零依赖。连山 ls_bit64 天然 8 字节，无需此层也可。
 */
#ifndef LS_GEN_TYPES_H
#define LS_GEN_TYPES_H

typedef unsigned char       ls_bit8;
typedef signed char         ls_bit8_symbol;
typedef unsigned short      ls_bit16;
typedef signed short        ls_bit16_symbol;
typedef unsigned int        ls_bit32;
typedef signed int          ls_bit32_symbol;
typedef unsigned long       ls_bit64;
typedef signed long         ls_bit64_symbol;

typedef unsigned long       ls_bit64_size;
typedef signed long         ls_bit64_symbol_size;
typedef signed long         ls_bit64_symbol_ptrdiff;

typedef unsigned long       ls_bit64_uintptr;
typedef signed long         ls_bit64_symbol_intptr;

typedef signed char         ls_bool;

#define LS_FALSE 0
#define LS_TRUE  1

#ifndef NULL
#define NULL 0
#endif

/* C11 编译期断言 */
#define LS_GEN_STATIC_ASSERT(cond, msg) _Static_assert(cond, msg)

LS_GEN_STATIC_ASSERT(sizeof(ls_bit8)  == 1, "ls_bit8 必须 1 字节");
LS_GEN_STATIC_ASSERT(sizeof(ls_bit16) == 2, "ls_bit16 必须 2 字节");
LS_GEN_STATIC_ASSERT(sizeof(ls_bit32) == 4, "ls_bit32 必须 4 字节");
LS_GEN_STATIC_ASSERT(sizeof(ls_bit64) == 8, "ls_bit64 必须 8 字节");

LS_GEN_STATIC_ASSERT(sizeof(ls_bit8_symbol)  == 1, "ls_bit8_symbol 必须 1 字节");
LS_GEN_STATIC_ASSERT(sizeof(ls_bit16_symbol) == 2, "ls_bit16_symbol 必须 2 字节");
LS_GEN_STATIC_ASSERT(sizeof(ls_bit32_symbol) == 4, "ls_bit32_symbol 必须 4 字节");
LS_GEN_STATIC_ASSERT(sizeof(ls_bit64_symbol) == 8, "ls_bit64_symbol 必须 8 字节");

LS_GEN_STATIC_ASSERT(sizeof(ls_bit64_size) == 8, "ls_bit64_size 必须 8 字节");
LS_GEN_STATIC_ASSERT(sizeof(void*) == sizeof(ls_bit64_uintptr),
                     "uintptr 必须与指针同宽");

#endif /* LS_GEN_TYPES_H */
