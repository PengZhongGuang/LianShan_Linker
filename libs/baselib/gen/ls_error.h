/* gen/ls_error.h
 *
 * J. 错误报告（编译器诊断用，与 ls_libc_error 语义对齐的极简版）
 *
 * 编译器需要：带级别(错误/警告)的错误输出，格式 "file:line:col: error: msg"。
 * 不移植完整错误对象/回退/攻击标记那套，只留编译器实际用的报告能力。
 */
#ifndef LS_GEN_ERROR_H
#define LS_GEN_ERROR_H

#include "ls_types.h"

/* 级别 */
#define LS_ERR_ERROR   0
#define LS_ERR_WARNING 1
#define LS_ERR_NOTE    2

/* 设置当前文件/行/列（编译器解析时逐 token 更新）*/
void ls_err_set_location(ls_bit64 file, ls_bit64 line, ls_bit64 col);

/* 报告一条错误/警告（fmt 为 C 格式串，走 ls_printf 的子集）*/
ls_bit64 ls_err_report(ls_bit64 level, const char *fmt, ...);

/* 错误计数 */
ls_bit64 ls_err_count(void);
void     ls_err_reset(void);

#endif /* LS_GEN_ERROR_H */
