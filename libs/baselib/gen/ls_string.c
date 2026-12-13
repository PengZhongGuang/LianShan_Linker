/* gen/ls_string.c
 *
 * C. 字符串实现
 * 地址一律 ls_bit64 整数，内部强转 unsigned char*。
 */
#include "ls_string.h"

static inline unsigned char *g_p8(ls_bit64 addr) {
    return (unsigned char *)(ls_bit64_uintptr)addr;
}
static inline const unsigned char *g_cp8(ls_bit64 addr) {
    return (const unsigned char *)(ls_bit64_uintptr)addr;
}

ls_bit64 ls_strlen(ls_bit64 s) {
    const unsigned char *p = g_cp8(s);
    ls_bit64 n = 0;
    while (p[n] != 0) { n = n + 1; }
    return n;
}

ls_bit64 ls_strcmp(ls_bit64 a, ls_bit64 b) {
    const unsigned char *x = g_cp8(a);
    const unsigned char *y = g_cp8(b);
    ls_bit64 i = 0;
    while (x[i] != 0 && x[i] == y[i]) { i = i + 1; }
    return (ls_bit64)((ls_bit64)x[i] - (ls_bit64)y[i]);
}

ls_bit64 ls_strncmp(ls_bit64 a, ls_bit64 b, ls_bit64 n) {
    const unsigned char *x = g_cp8(a);
    const unsigned char *y = g_cp8(b);
    ls_bit64 i = 0;
    while (i < n && x[i] != 0 && x[i] == y[i]) { i = i + 1; }
    if (i == n) { return 0; }
    return (ls_bit64)((ls_bit64)x[i] - (ls_bit64)y[i]);
}

ls_bit64 ls_strcpy(ls_bit64 dst, ls_bit64 src) {
    unsigned char *d = g_p8(dst);
    const unsigned char *s = g_cp8(src);
    ls_bit64 i = 0;
    while (1) {
        d[i] = s[i];
        if (s[i] == 0) { break; }
        i = i + 1;
    }
    return dst;
}

ls_bit64 ls_strncpy(ls_bit64 dst, ls_bit64 src, ls_bit64 n) {
    unsigned char *d = g_p8(dst);
    const unsigned char *s = g_cp8(src);
    ls_bit64 i = 0;
    while (i < n) {
        d[i] = s[i];
        if (s[i] == 0) { break; }
        i = i + 1;
    }
    while (i < n) { d[i] = 0; i = i + 1; }
    return dst;
}

ls_bit64 ls_strcat(ls_bit64 dst, ls_bit64 src) {
    unsigned char *d = g_p8(dst);
    const unsigned char *s = g_cp8(src);
    ls_bit64 i = 0;
    while (d[i] != 0) { i = i + 1; }
    ls_bit64 j = 0;
    while (1) {
        d[i] = s[j];
        if (s[j] == 0) { break; }
        i = i + 1;
        j = j + 1;
    }
    return dst;
}

ls_bit64 ls_strchr(ls_bit64 s, ls_bit64 c) {
    const unsigned char *p = g_cp8(s);
    unsigned char target = (unsigned char)(c & 0xFF);
    ls_bit64 i = 0;
    while (1) {
        if (p[i] == target) { return s + i; }
        if (p[i] == 0) { return 0; }
        i = i + 1;
    }
}

ls_bit64 ls_char_at(ls_bit64 s, ls_bit64 i) {
    const unsigned char *p = g_cp8(s);
    return (ls_bit64)p[i];
}
