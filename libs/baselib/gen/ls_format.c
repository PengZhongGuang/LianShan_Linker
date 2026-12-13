/* gen/ls_format.c
 *
 * D. 格式化 / 打印实现（与 C printf 对齐）
 *
 * 分层：
 *   1. 整数/浮点 → 字符串（无依赖）
 *   2. ls_snprintf：解析格式描述符，按字段拼装到输出缓冲
 *   3. ls_printf：算长度 + 写 fd=1
 *
 * 浮点实现说明：
 *   不调用 libc 的 snprintf，自己算：符号 + 整数部分 + 小数部分（按精度四舍五入）。
 *   %e/%g 基于 %f 再转科学计数/去尾零，保证与 C 十进制输出一致到精度。
 *   nan / inf 特判。
 */
#include "ls_format.h"
#include "ls_float.h"
#include <stdarg.h>

/* ---------- 平台写 fd=1（测试环境用 write；转连山换 ls_plat_write）---------- */
extern long write(int, const void *, unsigned long);

/* buffer 输出游标 */
typedef struct {
    char    *buf;
    ls_bit64 cap;   /* 含 \0 的总容量 */
    ls_bit64 len;   /* 已写（或本应写）字节数 */
} g_out;

static void g_putc(g_out *o, char c) {
    if (o->buf && o->len + 1 < o->cap) {
        o->buf[o->len] = c;
    }
    o->len = o->len + 1;
}

static void g_putsn(g_out *o, const char *s, ls_bit64 n) {
    ls_bit64 i = 0;
    while (i < n) { g_putc(o, s[i]); i = i + 1; }
}

/* ============================================================
 * 1. 数字 → 字符串
 * ============================================================ */

static const char HEX_LO[] = "0123456789abcdef";
static const char HEX_UP[] = "0123456789ABCDEF";

ls_bit64 ls_u64_to_dec(char *buf, ls_bit64 x) {
    char tmp[24];
    ls_bit64 n = 0;
    if (x == 0) { tmp[n++] = '0'; }
    while (x > 0) { tmp[n++] = (char)('0' + (x % 10)); x = x / 10; }
    ls_bit64 i = 0;
    while (i < n) { buf[i] = tmp[n - 1 - i]; i = i + 1; }
    buf[n] = 0;
    return n;
}

ls_bit64 ls_i64_to_dec(char *buf, ls_bit64 x) {
    ls_bit64_symbol sx = (ls_bit64_symbol)x;
    ls_bit64 pos = 0;
    ls_bit64 mag;
    if (sx < 0) {
        buf[pos++] = '-';
        mag = (ls_bit64)(0 - sx);   /* 注意 INT64_MIN 时 0-sx 仍正确（模运算）*/
    } else {
        mag = (ls_bit64)sx;
    }
    char tmp[24];
    ls_bit64 n = 0;
    if (mag == 0) { tmp[n++] = '0'; }
    while (mag > 0) { tmp[n++] = (char)('0' + (mag % 10)); mag = mag / 10; }
    ls_bit64 i = 0;
    while (i < n) { buf[pos + i] = tmp[n - 1 - i]; i = i + 1; }
    buf[pos + n] = 0;
    return pos + n;
}

ls_bit64 ls_u64_to_hex(char *buf, ls_bit64 x, ls_bit64 upper) {
    const char *t = upper ? HEX_UP : HEX_LO;
    char tmp[18];
    ls_bit64 n = 0;
    if (x == 0) { tmp[n++] = '0'; }
    while (x > 0) { tmp[n++] = t[x & 0xF]; x = x >> 4; }
    ls_bit64 i = 0;
    while (i < n) { buf[i] = tmp[n - 1 - i]; i = i + 1; }
    buf[n] = 0;
    return n;
}

ls_bit64 ls_u64_to_bin(char *buf, ls_bit64 x) {
    char tmp[66];
    ls_bit64 n = 0;
    if (x == 0) { tmp[n++] = '0'; }
    while (x > 0) { tmp[n++] = (char)('0' + (x & 1)); x = x >> 1; }
    ls_bit64 i = 0;
    while (i < n) { buf[i] = tmp[n - 1 - i]; i = i + 1; }
    buf[n] = 0;
    return n;
}

ls_bit64 ls_u64_to_oct(char *buf, ls_bit64 x) {
    char tmp[24];
    ls_bit64 n = 0;
    if (x == 0) { tmp[n++] = '0'; }
    while (x > 0) { tmp[n++] = (char)('0' + (x & 7)); x = x >> 3; }
    ls_bit64 i = 0;
    while (i < n) { buf[i] = tmp[n - 1 - i]; i = i + 1; }
    buf[n] = 0;
    return n;
}

/* ============================================================
 * 2. 浮点 → 字符串（定点，四舍五入，含 nan/inf）
 *    返回写入字节数（不含 \0）。
 * ============================================================ */
ls_bit64 ls_f64_to_str(char *buf, ls_bit64 cap, double v, ls_bit64 precision) {
    if (cap == 0) { return 0; }
    if (precision > 17) { precision = 17; }

    ls_bit64 pos = 0;

    /* nan */
    if (v != v) {
        const char *s = "nan";
        ls_bit64 i = 0;
        while (s[i] && pos + 1 < cap) { buf[pos++] = s[i++]; }
        buf[pos] = 0;
        return pos;
    }
    /* inf */
    {
        double probe = v - v;   /* inf-inf = nan */
        if (probe != probe && (v > 0 || v < 0)) {
            if (v < 0 && pos + 1 < cap) { buf[pos++] = '-'; }
            const char *s = "inf";
            ls_bit64 i = 0;
            while (s[i] && pos + 1 < cap) { buf[pos++] = s[i++]; }
            buf[pos] = 0;
            return pos;
        }
    }

    /* 符号 + 绝对值 */
    double ax = v;
    if (v < 0) { if (pos + 1 < cap) { buf[pos++] = '-'; } ax = 0.0 - v; }

    /* 放大 10^precision，四舍五入为整数 */
    double scale = 1.0;
    ls_bit64 k = 0;
    while (k < precision) { scale = scale * 10.0; k = k + 1; }
    double scaled = ax * scale;
    /* 四舍五入（ax 正，直接 +0.5 截断）*/
    unsigned long long ipart = (unsigned long long)(scaled + 0.5);

    /* 拆整数部分与小数部分（按 10^precision 缩放后）*/
    unsigned long long iscale = 1;
    ls_bit64 k2 = 0;
    while (k2 < precision) { iscale = iscale * 10; k2 = k2 + 1; }
    unsigned long long intpart = ipart / iscale;
    unsigned long long frac = ipart - intpart * iscale;

    /* 整数部分 → ibuf（逆序）*/
    char ibuf[24];
    ls_bit64 ilen = 0;
    unsigned long long t = intpart;
    if (t == 0) { ibuf[ilen++] = '0'; }
    while (t > 0) { ibuf[ilen++] = (char)('0' + (t % 10)); t = t / 10; }

    /* 小数部分 → fbuf（固定 precision 位，补前导 0）*/
    char fbuf[20];
    ls_bit64 fi = precision;
    while (k2 > 0) {
        k2 = k2 - 1;
        fi = fi - 1;
        fbuf[fi] = (char)('0' + (frac % 10));
        frac = frac / 10;
    }

    /* 输出整数（逆序）*/
    { ls_bit64 i = ilen; while (i > 0) { i = i - 1; if (pos + 1 < cap) buf[pos] = ibuf[i]; pos = pos + 1; } }
    /* 小数点 + 小数 */
    if (precision > 0) {
        if (pos + 1 < cap) buf[pos] = '.'; pos = pos + 1;
        k = 0;
        while (k < precision) { if (pos + 1 < cap) buf[pos] = fbuf[k]; pos = pos + 1; k = k + 1; }
    }
    if (pos < cap) { buf[pos] = 0; } else { buf[cap - 1] = 0; }
    return pos;
}

/* ============================================================
 * 3. 受控 printf
 * ============================================================ */

/* 解析一个整数字段并输出；返回消耗的吗参数由调用处处理 */
static void emit_padded(g_out *o, const char *digits, ls_bit64 dlen,
                        int width, int left, int zero, int minus,
                        const char *sign, const char *prefix)
{
    ls_bit64 slen = 0; while (sign && sign[slen]) slen++;
    ls_bit64 plen = 0; while (prefix && prefix[plen]) plen++;
    ls_bit64 total = slen + plen + dlen;
    ls_bit64 pad = (width > 0 && (ls_bit64)width > total) ? (ls_bit64)width - total : 0;

    if (!left && !zero) { ls_bit64 i = 0; while (i < pad) { g_putc(o, ' '); i++; } }
    if (sign) g_putsn(o, sign, slen);
    if (prefix) g_putsn(o, prefix, plen);
    if (!left && zero) { ls_bit64 i = 0; while (i < pad) { g_putc(o, '0'); i++; } }
    (void)minus;
    g_putsn(o, digits, dlen);
    if (left) { ls_bit64 i = 0; while (i < pad) { g_putc(o, ' '); i++; } }
}

static void do_snprintf(g_out *o, const char *fmt, va_list ap) {
    const char *p = fmt;
    while (*p) {
        if (*p != '%') { g_putc(o, *p++); continue; }
        p++; /* skip % */
        if (*p == '%') { g_putc(o, '%'); p++; continue; }

        int left = 0, zero = 0, plus = 0, space = 0, alt = 0;
        for (;;) {
            if (*p == '-') { left = 1; p++; }
            else if (*p == '0') { zero = 1; p++; }
            else if (*p == '+') { plus = 1; p++; }
            else if (*p == ' ') { space = 1; p++; }
            else if (*p == '#') { alt = 1; p++; }
            else break;
        }
        int width = 0;
        if (*p == '*') { width = va_arg(ap, int); p++; }
        else { while (*p >= '0' && *p <= '9') { width = width * 10 + (*p - '0'); p++; } }
        int prec = -1;
        if (*p == '.') {
            p++; prec = 0;
            if (*p == '*') { prec = va_arg(ap, int); p++; }
            else { while (*p >= '0' && *p <= '9') { prec = prec * 10 + (*p - '0'); p++; } }
        }
        /* 长度修饰 */
        int lng = 0; /* 0=int,1=long,2=longlong,3=size */
        if (*p == 'l') { p++; if (*p == 'l') { lng = 2; p++; } else lng = 1; }
        else if (*p == 'z') { lng = 3; p++; }

        char numbuf[72];
        char signbuf[2] = {0, 0};

        switch (*p) {
        case 'd': case 'i': {
            ls_bit64 raw;
            if (lng == 0)      raw = (ls_bit64)(ls_bit64_symbol)(long)va_arg(ap, int);
            else if (lng == 1) raw = (ls_bit64)(ls_bit64_symbol)(long)va_arg(ap, long);
            else               raw = (ls_bit64)va_arg(ap, long long);
            ls_bit64_symbol sv = (ls_bit64_symbol)raw;
            ls_bit64 mag = (sv < 0) ? (ls_bit64)(0 - sv) : (ls_bit64)sv;
            ls_bit64 dl = ls_u64_to_dec(numbuf, mag);
            if (sv < 0) { signbuf[0] = '-'; }
            else if (plus) { signbuf[0] = '+'; }
            else if (space) { signbuf[0] = ' '; }
            emit_padded(o, numbuf, dl, width, left, zero, sv < 0, signbuf, NULL);
            p++; break;
        }
        case 'u': {
            ls_bit64 v;
            if (lng == 0)      v = (ls_bit64)(unsigned int)va_arg(ap, unsigned int);
            else if (lng == 1) v = (ls_bit64)va_arg(ap, unsigned long);
            else               v = (ls_bit64)va_arg(ap, unsigned long long);
            ls_bit64 dl = ls_u64_to_dec(numbuf, v);
            emit_padded(o, numbuf, dl, width, left, zero, 0, NULL, NULL);
            p++; break;
        }
        case 'x': case 'X': {
            ls_bit64 v;
            if (lng == 0)      v = (ls_bit64)(unsigned int)va_arg(ap, unsigned int);
            else if (lng == 1) v = (ls_bit64)va_arg(ap, unsigned long);
            else               v = (ls_bit64)va_arg(ap, unsigned long long);
            int up = (*p == 'X');
            ls_bit64 dl = ls_u64_to_hex(numbuf, v, up);
            const char *pfx = alt ? (up ? "0X" : "0x") : NULL;
            emit_padded(o, numbuf, dl, width, left, zero, 0, NULL, pfx);
            p++; break;
        }
        case 'o': {
            ls_bit64 v;
            if (lng == 0)      v = (ls_bit64)(unsigned int)va_arg(ap, unsigned int);
            else if (lng == 1) v = (ls_bit64)va_arg(ap, unsigned long);
            else               v = (ls_bit64)va_arg(ap, unsigned long long);
            ls_bit64 dl = ls_u64_to_oct(numbuf, v);
            emit_padded(o, numbuf, dl, width, left, zero, 0, NULL, NULL);
            p++; break;
        }
        case 'p': {
            ls_bit64 v = (ls_bit64)(ls_bit64_uintptr)va_arg(ap, void *);
            ls_bit64 dl = ls_u64_to_hex(numbuf, v, 0);
            emit_padded(o, numbuf, dl, width, left, zero, 0, NULL, "0x");
            p++; break;
        }
        case 'c': {
            char c = (char)va_arg(ap, int);
            if (!left) { int i = 0; while (i < width - 1) { g_putc(o, ' '); i++; } }
            g_putc(o, c);
            if (left) { int i = 0; while (i < width - 1) { g_putc(o, ' '); i++; } }
            p++; break;
        }
        case 's': {
            const char *s = va_arg(ap, const char *);
            if (!s) s = "(null)";
            ls_bit64 sl = 0;
            while (s[sl] && (prec < 0 || (int)sl < prec)) sl++;
            if (!left) { int i = 0; while (i < width - (int)sl) { g_putc(o, ' '); i++; } }
            g_putsn(o, s, sl);
            if (left) { int i = 0; while (i < width - (int)sl) { g_putc(o, ' '); i++; } }
            p++; break;
        }
        case 'f': case 'F': case 'e': case 'E': case 'g': case 'G': {
            double dv = va_arg(ap, double);
            char fbuf[80];
            ls_bit64 fl;
            int mode = *p;
            int up = (mode == 'E' || mode == 'G' || mode == 'F');
            if (mode == 'F') mode = 'f';
            if (mode == 'E') mode = 'e';
            if (mode == 'G') mode = 'g';
            /* %f/%e/%g 的精度语义：
               %f：小数位数（默认6）
               %e：小数位数（默认6）→ 有效数字 = prec+1
               %g：有效数字（默认6；prec==0 视为 1）*/
            int pr = prec;
            if (pr < 0) pr = 6;
            if (mode == 'g' && prec == 0) pr = 1;
            fl = ls_f64_emit(fbuf, sizeof(fbuf), dv, mode, pr, up);
            if (!left) { int i = 0; while (i < width - (int)fl) { g_putc(o, ' '); i++; } }
            g_putsn(o, fbuf, fl);
            if (left) { int i = 0; while (i < width - (int)fl) { g_putc(o, ' '); i++; } }
            p++; break;
        }
        case 0:
            /* 格式串以 % 结尾：原样输出 */
            g_putc(o, '%');
            break;
        default:
            /* 未知描述符：原样输出 %X */
            g_putc(o, '%'); g_putc(o, *p); p++; break;
        }
    }
}

ls_bit64 ls_snprintf(char *buf, ls_bit64 cap, const char *fmt, ...) {
    g_out o;
    o.buf = buf; o.cap = cap; o.len = 0;
    va_list ap;
    va_start(ap, fmt);
    do_snprintf(&o, fmt, ap);
    va_end(ap);
    /* 结尾 \0（cap>0 时）*/
    if (cap > 0) {
        if (o.len < cap) { buf[o.len] = 0; }
        else { buf[cap - 1] = 0; }
    }
    return o.len;   /* 与 C 一致：返回本应写入长度 */
}

ls_bit64 ls_vsnprintf(char *buf, ls_bit64 cap, const char *fmt, __builtin_va_list ap) {
    g_out o;
    o.buf = buf; o.cap = cap; o.len = 0;
    va_list cp;
    __builtin_va_copy(cp, ap);
    do_snprintf(&o, fmt, cp);
    __builtin_va_end(cp);
    if (cap > 0) {
        if (o.len < cap) { buf[o.len] = 0; }
        else { buf[cap - 1] = 0; }
    }
    return o.len;
}

ls_bit64 ls_printf(const char *fmt, ...) {
    char buf[1024];
    g_out o;
    o.buf = buf; o.cap = sizeof(buf); o.len = 0;
    va_list ap;
    va_start(ap, fmt);
    do_snprintf(&o, fmt, ap);
    va_end(ap);
    ls_bit64 wl = (o.len < sizeof(buf)) ? o.len : sizeof(buf) - 1;
    write(1, buf, (unsigned long)wl);
    return o.len;
}
