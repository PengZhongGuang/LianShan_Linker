/* gen/ls_loadstore.c
 *
 * F. 字节序读写实现（小端，x86_64）
 */
#include "ls_loadstore.h"

static inline unsigned char *g_p8(ls_bit64 a) {
    return (unsigned char *)(ls_bit64_uintptr)a;
}

ls_bit64 ls_load1(ls_bit64 p) {
    signed char v = (signed char)g_p8(p)[0];
    return (ls_bit64)(ls_bit64_symbol)v;
}

ls_bit64 ls_load64(ls_bit64 p) {
    unsigned char *b = g_p8(p);
    ls_bit64 v = 0;
    ls_bit64 i = 0;
    while (i < 8) { v = v | ((ls_bit64)b[i] << (i * 8)); i = i + 1; }
    return v;
}

ls_bit64 ls_loadu8(ls_bit64 p)  { return (ls_bit64)g_p8(p)[0]; }
ls_bit64 ls_loadu16(ls_bit64 p) {
    unsigned char *b = g_p8(p);
    return (ls_bit64)b[0] | ((ls_bit64)b[1] << 8);
}
ls_bit64 ls_loadu32(ls_bit64 p) {
    unsigned char *b = g_p8(p);
    return (ls_bit64)b[0] | ((ls_bit64)b[1] << 8) |
           ((ls_bit64)b[2] << 16) | ((ls_bit64)b[3] << 24);
}
ls_bit64 ls_loadu64(ls_bit64 p) { return ls_load64(p); }

ls_bit64 ls_store1(ls_bit64 p, ls_bit64 v) { g_p8(p)[0] = (unsigned char)(v & 0xFF); return v; }
ls_bit64 ls_store64(ls_bit64 p, ls_bit64 v) {
    unsigned char *b = g_p8(p);
    ls_bit64 i = 0;
    while (i < 8) { b[i] = (unsigned char)((v >> (i * 8)) & 0xFF); i = i + 1; }
    return v;
}
ls_bit64 ls_storeu8(ls_bit64 p, ls_bit64 v)  { g_p8(p)[0] = (unsigned char)(v & 0xFF); return v; }
ls_bit64 ls_storeu16(ls_bit64 p, ls_bit64 v) {
    unsigned char *b = g_p8(p);
    b[0] = (unsigned char)(v & 0xFF);
    b[1] = (unsigned char)((v >> 8) & 0xFF);
    return v;
}
ls_bit64 ls_storeu32(ls_bit64 p, ls_bit64 v) {
    unsigned char *b = g_p8(p);
    b[0] = (unsigned char)(v & 0xFF);
    b[1] = (unsigned char)((v >> 8) & 0xFF);
    b[2] = (unsigned char)((v >> 16) & 0xFF);
    b[3] = (unsigned char)((v >> 24) & 0xFF);
    return v;
}
ls_bit64 ls_storeu64(ls_bit64 p, ls_bit64 v) { return ls_store64(p, v); }

ls_bit64 ls_get_byte(ls_bit64 word, ls_bit64 k) {
    return (word >> ((k & 7) * 8)) & 0xFF;
}
ls_bit64 ls_put_byte(ls_bit64 word, ls_bit64 k, ls_bit64 b) {
    ls_bit64 shift = (k & 7) * 8;
    ls_bit64 mask = (ls_bit64)0xFF << shift;
    return (word & ~mask) | ((b & 0xFF) << shift);
}
