/* gen/ls_float.h
 * 浮点 → 科学计数 / 通用格式（内部用）
 */
#ifndef LS_GEN_FLOAT_H
#define LS_GEN_FLOAT_H
#include "ls_types.h"

/* 输出到 buf（cap），返回写入字节数。
 * mode: 'e' 科学, 'g' 通用（去尾零）, 'f' 定点。precision = 小数位（%e/%g 为有效位数-1）。*/
ls_bit64 ls_f64_emit(char *buf, ls_bit64 cap, double v, int mode, int precision, int upper);

#endif
