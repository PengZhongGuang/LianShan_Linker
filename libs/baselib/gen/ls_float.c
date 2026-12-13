/* gen/ls_float.c
 *
 * 浮点 → 字符串（定点 / 科学计数 / 通用），与 C printf 十进制输出对齐。
 *
 * 实现：不用 libc 的 snprintf，自己做十进制拆分。
 * 局限：依赖 double 的整数拆分，放大 10^n 会在很大/很小的数上丢精度（与 C 同样受 double 精度限制）。
 */
#include "ls_float.h"
#include "ls_format.h"

static const char UPPER_E = 'E';
static const char LOWER_E = 'e';

/* 把 |v|（有限正数）按有效数字 sig 位转科学计数：d.ddddde±XX
 * 返回写入字节数。*/
static ls_bit64 emit_sci(char *buf, int cap, double av, int sig, int upper, int force_frac_zeros) {
    int pos = 0;
    /* 找十进制指数：归一化到 [1,10) */
    int exp = 0;
    if (av != 0.0) {
        while (av >= 10.0) { av = av / 10.0; exp = exp + 1; }
        while (av < 1.0)   { av = av * 10.0; exp = exp - 1; }
    }
    /* 四舍五入到 sig 位有效数字：放大 10^(sig-1) */
    double scale = 1.0;
    int i = 0;
    while (i < sig - 1) { scale = scale * 10.0; i = i + 1; }   /* 10^(sig-1) */
    double scaled = av * scale;                 /* 形如 d.dddd */
    unsigned long long ip = (unsigned long long)(scaled + 0.5);
    /* 进位导致 ip == 10^sig 时，指数+1 */
    unsigned long long ten_sig = 1;
    for (i = 0; i < sig; i++) { ten_sig = ten_sig * 10; }
    if (ip >= ten_sig) { ip = ip / 10; exp = exp + 1; }

    /* 转字符串（sig 位，补前导 0）*/
    char ds[24];
    for (i = sig - 1; i >= 0; i--) { ds[i] = (char)('0' + (ip % 10)); ip = ip / 10; }

    /* 首数字 . 其余 */
    if (pos + 1 < cap) buf[pos++] = ds[0];
    if (sig > 1) {
        if (pos + 1 < cap) buf[pos++] = '.';
        for (i = 1; i < sig; i++) { if (pos + 1 < cap) buf[pos++] = ds[i]; }
    } else if (force_frac_zeros) {
        if (pos + 1 < cap) buf[pos++] = '.';
        if (pos + 1 < cap) buf[pos++] = '0';
    }
    /* 指数 */
    char ebuf[8];
    int en = 0;
    int ae = exp < 0 ? -exp : exp;
    if (ae == 0) { ebuf[en++] = '0'; }
    while (ae > 0) { ebuf[en++] = (char)('0' + (ae % 10)); ae = ae / 10; }
    char signc = exp < 0 ? '-' : '+';
    /* C 标准指数至少 2 位 */
    int edig = (en < 2) ? 2 : en;
    if (pos + 1 < cap) buf[pos++] = upper ? UPPER_E : LOWER_E;
    if (pos + 1 < cap) buf[pos++] = signc;
    for (i = edig - en; i > 0; i--) { if (pos + 1 < cap) buf[pos++] = '0'; }
    for (i = en - 1; i >= 0; i--) { if (pos + 1 < cap) buf[pos++] = ebuf[i]; }

    buf[pos < cap ? pos : cap - 1] = 0;
    return (ls_bit64)pos;
}

ls_bit64 ls_f64_emit(char *buf, ls_bit64 cap64, double v, int mode, int precision, int upper) {
    int cap = (int)cap64;
    int pos = 0;
    if (cap == 0) { return 0; }

    if (precision < 0) precision = 6;

    /* nan/inf 前缀符号 */
    if (v != v) {
        const char *s = "nan";
        ls_bit64 i = 0; while (s[i] && pos + 1 < cap) buf[pos++] = s[i++]; buf[pos] = 0; return pos;
    }
    { double pr = v - v; if (pr != pr && (v > 0 || v < 0)) {
        if (v < 0 && pos + 1 < cap) buf[pos++] = '-';
        const char *s = "inf"; ls_bit64 i = 0; while (s[i] && pos + 1 < cap) buf[pos++] = s[i++]; buf[pos] = 0; return pos;
    } }

    double av = v < 0 ? -v : v;

    if (mode == 'e' || mode == 'E') {
        if (v < 0 && pos + 1 < cap) buf[pos++] = '-';
        int sig = precision + 1;
        char tmp[64];
        ls_bit64 n = emit_sci(tmp, (int)sizeof(tmp), av, sig, upper, 1);
        ls_bit64 i = 0; while (i < n && pos + 1 < cap) buf[pos++] = tmp[i++];
        buf[pos] = 0; return pos;
    }

    if (mode == 'g' || mode == 'G') {
        /* 通用：default precision 6 significant；若指数 < -4 或 >= precision 用 %e，否则 %f 去尾零 */
        int sig = precision; if (sig == 0) sig = 1;
        /* 计算指数 */
        int exp = 0; double t = av;
        if (t != 0.0) {
            while (t >= 10.0) { t = t / 10.0; exp = exp + 1; }
            while (t < 1.0)   { t = t * 10.0; exp = exp - 1; }
        }
        if (av == 0.0) { exp = 0; }
        if (exp < -4 || exp >= sig) {
            if (v < 0 && pos + 1 < cap) buf[pos++] = '-';
            char tmp[64];
            ls_bit64 n = emit_sci(tmp, (int)sizeof(tmp), av, sig, upper, 1);
            /* %g 去尾零：仅当有小数部分时 */
            ls_bit64 i = 0; while (i < n && pos + 1 < cap) buf[pos++] = tmp[i++];
            buf[pos] = 0; return pos;
        } else {
            /* 用定点，prec = sig - (exp+1) */
            int fp = sig - (exp + 1); if (fp < 0) fp = 0;
            if (v < 0 && pos + 1 < cap) buf[pos++] = '-';
            char tmp[64];
            ls_bit64 n = ls_f64_to_str(tmp, sizeof(tmp), av, (ls_bit64)fp);
            /* 去尾零与尾点 */
            ls_bit64 end = n;
            ls_bit64 dot = 0, k = 0;
            while (k < end) { if (tmp[k] == '.') { dot = k + 1; } k = k + 1; }
            if (dot) {
                while (end > dot && tmp[end - 1] == '0') { end = end - 1; }
                if (end > 0 && tmp[end - 1] == '.') { end = end - 1; }
            }
            ls_bit64 i = 0; while (i < end && pos + 1 < cap) buf[pos++] = tmp[i++];
            buf[pos] = 0; return pos;
        }
    }

    /* 定点 */
    if (v < 0 && pos + 1 < cap) buf[pos++] = '-';
    char tmp[64];
    ls_bit64 n = ls_f64_to_str(tmp, sizeof(tmp), av, (ls_bit64)precision);
    ls_bit64 i = 0; while (i < n && pos + 1 < cap) buf[pos++] = tmp[i++];
    buf[pos] = 0; return pos;
}
