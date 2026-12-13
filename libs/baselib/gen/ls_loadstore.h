/* gen/ls_loadstore.h
 *
 * F. 字节序读写（与 ls_plat_load / store 系列对齐）
 * 地址一律 ls_bit64 整数。
 */
#ifndef LS_GEN_LOADSTORE_H
#define LS_GEN_LOADSTORE_H

#include "ls_types.h"

/* 有符号扩展 */
ls_bit64 ls_load1 (ls_bit64 p);
ls_bit64 ls_load64(ls_bit64 p);

/* 无符号扩展 + 定宽 store */
ls_bit64 ls_loadu8 (ls_bit64 p);
ls_bit64 ls_loadu16(ls_bit64 p);
ls_bit64 ls_loadu32(ls_bit64 p);
ls_bit64 ls_loadu64(ls_bit64 p);

ls_bit64 ls_store1 (ls_bit64 p, ls_bit64 v);
ls_bit64 ls_store64(ls_bit64 p, ls_bit64 v);
ls_bit64 ls_storeu8 (ls_bit64 p, ls_bit64 v);
ls_bit64 ls_storeu16(ls_bit64 p, ls_bit64 v);
ls_bit64 ls_storeu32(ls_bit64 p, ls_bit64 v);
ls_bit64 ls_storeu64(ls_bit64 p, ls_bit64 v);

/* 取/写单字节（便利）*/
ls_bit64 ls_get_byte(ls_bit64 word, ls_bit64 k);
ls_bit64 ls_put_byte(ls_bit64 word, ls_bit64 k, ls_bit64 b);

#endif /* LS_GEN_LOADSTORE_H */
