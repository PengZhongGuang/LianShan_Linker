/* gen/ls_string.h
 *
 * C. 字符串操作（连山地址模型：地址为 ls_bit64 整数）
 */
#ifndef LS_GEN_STRING_H
#define LS_GEN_STRING_H

#include "ls_types.h"

ls_bit64 ls_strlen (ls_bit64 s);
ls_bit64 ls_strcmp (ls_bit64 a, ls_bit64 b);
ls_bit64 ls_strncmp(ls_bit64 a, ls_bit64 b, ls_bit64 n);
ls_bit64 ls_strcpy (ls_bit64 dst, ls_bit64 src);
ls_bit64 ls_strncpy(ls_bit64 dst, ls_bit64 src, ls_bit64 n);
ls_bit64 ls_strcat (ls_bit64 dst, ls_bit64 src);
ls_bit64 ls_strchr (ls_bit64 s, ls_bit64 c);

/* 取第 i 个字节（连山 ls_char_at 语义；越界返回 0） */
ls_bit64 ls_char_at(ls_bit64 s, ls_bit64 i);

#endif /* LS_GEN_STRING_H */
