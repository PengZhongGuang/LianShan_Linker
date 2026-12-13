/* gen/ls_format.h
 *
 * D. 格式化 / 打印（与 C 标准 printf 对齐，含浮点）
 *
 * 数字 → 字符串（写入调用方 buf，返回写入字节数，结尾补 \0）：
 *   ls_u64_to_dec / ls_i64_to_dec / ls_u64_to_hex / ls_u64_to_bin
 *
 * 浮点 → 字符串（与 C 对齐，含 nan/inf，定点精度）：
 *   ls_f64_to_str(buf, cap, v, precision)
 *
 * 受控 printf（与 C 对齐）：
 *   ls_snprintf(buf, cap, fmt, ...) —— 返回「本应写入」的长度
 *   ls_printf(fmt, ...)            —— 写 fd=1，返回写入字节数
 * 支持描述符：%d %i %u %x %X %o %s %c %p %%  +  %f %e %g %E %G
 *             宽度 / 左对齐(-) / 补零(0) / 精度(.) / 长度修饰(l, ll, z)
 *
 * 注：本层用 C 指针接口，便于直接对照 libc 单测；
 *     转连山时 buf/fmt 映射为整数地址即可。
 */
#ifndef LS_GEN_FORMAT_H
#define LS_GEN_FORMAT_H

#include "ls_types.h"

/* 数字转换 */
ls_bit64 ls_u64_to_dec(char *buf, ls_bit64 x);
ls_bit64 ls_i64_to_dec(char *buf, ls_bit64 x);
ls_bit64 ls_u64_to_hex(char *buf, ls_bit64 x, ls_bit64 upper);
ls_bit64 ls_u64_to_bin(char *buf, ls_bit64 x);

/* 浮点转换：precision 为小数点后位数；nan/inf 特判；四舍五入 */
ls_bit64 ls_f64_to_str(char *buf, ls_bit64 cap, double v, ls_bit64 precision);

/* 受控 printf（可变参数）*/
ls_bit64 ls_snprintf(char *buf, ls_bit64 cap, const char *fmt, ...);
ls_bit64 ls_printf(const char *fmt, ...);

/* va_list 版本（供 ls_error 转发可变参数）*/
ls_bit64 ls_vsnprintf(char *buf, ls_bit64 cap, const char *fmt, __builtin_va_list ap);

#endif /* LS_GEN_FORMAT_H */
