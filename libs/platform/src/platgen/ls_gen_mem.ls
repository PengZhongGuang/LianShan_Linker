// src/platform/ls_gen_mem.ls
// 连山平台代码生成器 —— 内存 / 字节 / 位 / 字符串 / 整数格式化族。
//
// ============================================================
// 【归属】
// ============================================================
//   B. memcpy / memmove / memset / memcmp / bzero
//   C. get_byte / put_byte（8 字节字内的字节存取）
//   D. 字节访问族（loadu8 / storeu8 / storeu16 ...）
//   E. 位运算族（popcount / clz / ctz / rot / bswap）
//   F. 字符串族（strlen / strcpy ...）        ← 冻结，不新增
//   G. 整数格式化族（u64_to_dec / hex / bin） ← 冻结，不新增
//
// ⚠️ 字符串与格式化按「平台层只做内存操作」铁律**冻结**：
//   现有函数保留兼容，不再新增；新的字符串需求写 ls_platform_str.ls（纯连山）。
//
// ============================================================
// 【命名】rt_gm_emit_*（generation memory）
// 【缓冲】全部经 ls_gen_buf 的 rt_gb_* 原语写入
// 【必须 open】跨模块可见 → 全部加 open（连山默认私有）
// ============================================================

module ls_gen_mem;

import ls_gen_buf;

extern ls_bit64 ls_plat_has_feature(ls_bit64 bit);

// ------------------------------------------------------------
// 生成：ls_plat_memcpy
// ------------------------------------------------------------
open ls_bit64 rt_gm_emit_memcpy(){
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_memcpy(dst, src, n) -> dst\n");
    rt_gb_puts("//   8-byte word loop + byte tail\n");
    rt_gb_puts("// ------------------------------------------------------------\n");
    rt_gb_puts("open ls_bit64 ls_plat_memcpy(ls_bit64 dst, ls_bit64 src, ls_bit64 n){\n");
    rt_gb_puts("    ls_bit64 ret = dst;\n");
    rt_gb_puts("    ls_bit64 words = n >> 3;\n");
    rt_gb_puts("    ls_bit64 i = 0;\n");
    rt_gb_puts("    loop (; i < words ; ; ;) {\n");
    rt_gb_puts("        ls_bit64 sa = src + (i << 3);\n");
    rt_gb_puts("        ls_bit64 da = dst + (i << 3);\n");
    rt_gb_puts("        ls_bit64 *sp[] = sa;\n");
    rt_gb_puts("        ls_bit64 *dp[] = da;\n");
    rt_gb_puts("        dp[0] = sp[0];\n");
    rt_gb_puts("        i = i + 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    ls_bit64 tail = words << 3;\n");
    rt_gb_puts("    loop (; tail < n ; ; ;) {\n");
    rt_gb_puts("        ls_bit64 sb = src + tail;\n");
    rt_gb_puts("        ls_bit64 db = dst + tail;\n");
    rt_gb_puts("        ls_bit64 *sp2[] = sb;\n");
    rt_gb_puts("        ls_bit64 *dp2[] = db;\n");
    rt_gb_puts("        ls_bit64 sw = sp2[0];\n");
    rt_gb_puts("        ls_bit64 dw = dp2[0];\n");
    rt_gb_puts("        ls_bit64 keep = 0 - 256;\n");
    rt_gb_puts("        dp2[0] = (dw & keep) | (sw & 255);\n");
    rt_gb_puts("        tail = tail + 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    return ret;\n");
    rt_gb_puts("}\n");
    return 0;
}

// ------------------------------------------------------------
// 生成：ls_plat_memmove
// ------------------------------------------------------------
open ls_bit64 rt_gm_emit_memmove(){
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_memmove(dst, src, n) -> dst\n");
    rt_gb_puts("//   handles overlapping regions (backward copy when dst > src)\n");
    rt_gb_puts("open ls_bit64 ls_plat_memmove(ls_bit64 dst, ls_bit64 src, ls_bit64 n){\n");
    rt_gb_puts("    or (dst == src) { return dst; };\n");
    rt_gb_puts("    or (n == 0) { return dst; };\n");
    rt_gb_puts("    or (dst < src) { return ls_plat_memcpy(dst, src, n); };\n");
    rt_gb_puts("    ls_bit64 i = n;\n");
    rt_gb_puts("    loop (; i > 0 ; ; ;) {\n");
    rt_gb_puts("        i = i - 1;\n");
    rt_gb_puts("        ls_bit64 sb = src + i;\n");
    rt_gb_puts("        ls_bit64 db = dst + i;\n");
    rt_gb_puts("        ls_bit64 *sp[] = sb;\n");
    rt_gb_puts("        ls_bit64 *dp[] = db;\n");
    rt_gb_puts("        ls_bit64 sw = sp[0];\n");
    rt_gb_puts("        ls_bit64 dw = dp[0];\n");
    rt_gb_puts("        ls_bit64 keep = 0 - 256;\n");
    rt_gb_puts("        dp[0] = (dw & keep) | (sw & 255);\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    return dst;\n");
    rt_gb_puts("}\n");
    return 0;
}

// ------------------------------------------------------------
// 生成：ls_plat_memset
// ------------------------------------------------------------
open ls_bit64 rt_gm_emit_memset(){
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_memset(dst, c, n) -> dst\n");
    rt_gb_puts("//   build 8-byte repeated word, fill by word + byte tail\n");
    rt_gb_puts("open ls_bit64 ls_plat_memset(ls_bit64 dst, ls_bit64 c, ls_bit64 n){\n");
    rt_gb_puts("    ls_bit64 ret = dst;\n");
    rt_gb_puts("    ls_bit64 b = c & 255;\n");
    rt_gb_puts("    ls_bit64 word = b | (b << 8) | (b << 16) | (b << 24);\n");
    rt_gb_puts("    word = word | (word << 32);\n");
    rt_gb_puts("    ls_bit64 words = n >> 3;\n");
    rt_gb_puts("    ls_bit64 i = 0;\n");
    rt_gb_puts("    loop (; i < words ; ; ;) {\n");
    rt_gb_puts("        ls_bit64 da = dst + (i << 3);\n");
    rt_gb_puts("        ls_bit64 *dp[] = da;\n");
    rt_gb_puts("        dp[0] = word;\n");
    rt_gb_puts("        i = i + 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    ls_bit64 tail = words << 3;\n");
    rt_gb_puts("    loop (; tail < n ; ; ;) {\n");
    rt_gb_puts("        ls_bit64 db = dst + tail;\n");
    rt_gb_puts("        ls_bit64 *dp2[] = db;\n");
    rt_gb_puts("        ls_bit64 dw = dp2[0];\n");
    rt_gb_puts("        ls_bit64 keep = 0 - 256;\n");
    rt_gb_puts("        dp2[0] = (dw & keep) | b;\n");
    rt_gb_puts("        tail = tail + 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    return ret;\n");
    rt_gb_puts("}\n");
    return 0;
}

// ------------------------------------------------------------
// 生成：ls_plat_get_byte / ls_plat_put_byte
//   从 8 字节字里取 / 放第 k 个字节（k = 0..7）
//   这是 runtime 层 memcpy/memset 唯一需要的「指令级」操作
// ------------------------------------------------------------
open ls_bit64 rt_gm_emit_word_byte(){
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_get_byte(word, k) -> 0..255\n");
    rt_gb_puts("open ls_bit64 ls_plat_get_byte(ls_bit64 word, ls_bit64 k){\n");
    rt_gb_puts("    ls_bit64 v = word >> (k << 3);\n");
    rt_gb_puts("    return v & 255;\n");
    rt_gb_puts("}\n");
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_put_byte(word, k, b) -> new word\n");
    rt_gb_puts("open ls_bit64 ls_plat_put_byte(ls_bit64 word, ls_bit64 k, ls_bit64 b){\n");
    rt_gb_puts("    ls_bit64 sh = k << 3;\n");
    rt_gb_puts("    ls_bit64 mask = 255 << sh;\n");
    rt_gb_puts("    return (word & (~mask)) | ((b & 255) << sh);\n");
    rt_gb_puts("}\n");
    return 0;
}

// ------------------------------------------------------------
// 生成：ls_plat_memcmp
// ------------------------------------------------------------
open ls_bit64 rt_gm_emit_memcmp(){
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_memcmp(a, b, n) -> first differing byte delta, 0 if equal\n");
    rt_gb_puts("open ls_bit64 ls_plat_memcmp(ls_bit64 a, ls_bit64 b, ls_bit64 n){\n");
    rt_gb_puts("    ls_bit64 i = 0;\n");
    rt_gb_puts("    loop (; i < n ; ; ;) {\n");
    rt_gb_puts("        ls_bit64 pa = a + i;\n");
    rt_gb_puts("        ls_bit64 pb = b + i;\n");
    rt_gb_puts("        ls_bit64 *ppa[] = pa;\n");
    rt_gb_puts("        ls_bit64 *ppb[] = pb;\n");
    rt_gb_puts("        ls_bit64 wa = ppa[0];\n");
    rt_gb_puts("        ls_bit64 wb = ppb[0];\n");
    rt_gb_puts("        ls_bit64 ca = wa & 255;\n");
    rt_gb_puts("        ls_bit64 cb = wb & 255;\n");
    rt_gb_puts("        or (ca < cb) { return 0 - 1; };\n");
    rt_gb_puts("        or (ca > cb) { return 1; };\n");
    rt_gb_puts("        i = i + 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    return 0;\n");
    rt_gb_puts("}\n");
    return 0;
}

// ------------------------------------------------------------
// 生成：ls_plat_bzero
// ------------------------------------------------------------
open ls_bit64 rt_gm_emit_bzero(){
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_bzero(p, n) -> 0     same as memset(p, 0, n)\n");
    rt_gb_puts("open ls_bit64 ls_plat_bzero(ls_bit64 p, ls_bit64 n){\n");
    rt_gb_puts("    return ls_plat_memset(p, 0, n);\n");
    rt_gb_puts("}\n");
    return 0;
}

// ------------------------------------------------------------
// 生成：ls_plat_byte_ops
// ------------------------------------------------------------
open ls_bit64 rt_gm_emit_byte_ops(){
    rt_gb_puts("\n");
    rt_gb_puts("// ------------------------------------------------------------\n");
    rt_gb_puts("// byte / word access (Lianshan can only read 8-byte words)\n");
    rt_gb_puts("// ------------------------------------------------------------\n");
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_load1(p) -> byte at p (0..255)\n");
    rt_gb_puts("open ls_bit64 ls_plat_load1(ls_bit64 p){\n");
    rt_gb_puts("    ls_bit64 aw = p & (0 - 8);\n");
    rt_gb_puts("    ls_bit64 off = p - aw;\n");
    rt_gb_puts("    ls_bit64 *pp[] = aw;\n");
    rt_gb_puts("    return (pp[0] >> (off << 3)) & 255;\n");
    rt_gb_puts("}\n");
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_store1(p, v) -> 0    write 1 byte\n");
    rt_gb_puts("open ls_bit64 ls_plat_store1(ls_bit64 p, ls_bit64 v){\n");
    rt_gb_puts("    ls_bit64 aw = p & (0 - 8);\n");
    rt_gb_puts("    ls_bit64 off = p - aw;\n");
    rt_gb_puts("    ls_bit64 sh = off << 3;\n");
    rt_gb_puts("    ls_bit64 mask = 255;\n");
    rt_gb_puts("    mask = mask << sh;\n");
    rt_gb_puts("    ls_bit64 *pp[] = aw;\n");
    rt_gb_puts("    ls_bit64 w = pp[0];\n");
    rt_gb_puts("    pp[0] = (w & (~mask)) | ((v & 255) << sh);\n");
    rt_gb_puts("    return 0;\n");
    rt_gb_puts("}\n");
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_load64(p) -> read 8-byte word\n");
    rt_gb_puts("open ls_bit64 ls_plat_load64(ls_bit64 p){\n");
    rt_gb_puts("    ls_bit64 *pp[] = p;\n");
    rt_gb_puts("    return pp[0];\n");
    rt_gb_puts("}\n");
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_store64(p, v) -> 0   write 8-byte word\n");
    rt_gb_puts("open ls_bit64 ls_plat_store64(ls_bit64 p, ls_bit64 v){\n");
    rt_gb_puts("    ls_bit64 *pp[] = p;\n");
    rt_gb_puts("    pp[0] = v;\n");
    rt_gb_puts("    return 0;\n");
    rt_gb_puts("}\n");
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_loadu8(p) -> byte at p（load1 的对称别名，便于和 storeu8 配对）\n");
    rt_gb_puts("open ls_bit64 ls_plat_loadu8(ls_bit64 p){\n");
    rt_gb_puts("    return ls_plat_load1(p);\n");
    rt_gb_puts("}\n");
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_storeu8(p, v) -> 0   写 1 字节\n");
    rt_gb_puts("open ls_bit64 ls_plat_storeu8(ls_bit64 p, ls_bit64 v){\n");
    rt_gb_puts("    return ls_plat_store1(p, v);\n");
    rt_gb_puts("}\n");
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_loadu16(p) -> little-endian u16\n");
    rt_gb_puts("open ls_bit64 ls_plat_loadu16(ls_bit64 p){\n");
    rt_gb_puts("    return ls_plat_load1(p) | (ls_plat_load1(p + 1) << 8);\n");
    rt_gb_puts("}\n");
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_loadu32(p) -> little-endian u32\n");
    rt_gb_puts("open ls_bit64 ls_plat_loadu32(ls_bit64 p){\n");
    rt_gb_puts("    return ls_plat_loadu16(p) | (ls_plat_loadu16(p + 2) << 16);\n");
    rt_gb_puts("}\n");
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_loadu64(p) -> little-endian u64\n");
    rt_gb_puts("open ls_bit64 ls_plat_loadu64(ls_bit64 p){\n");
    rt_gb_puts("    return ls_plat_loadu32(p) | (ls_plat_loadu32(p + 4) << 32);\n");
    rt_gb_puts("}\n");
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_storeu16(p, v) -> 0\n");
    rt_gb_puts("open ls_bit64 ls_plat_storeu16(ls_bit64 p, ls_bit64 v){\n");
    rt_gb_puts("    ls_plat_store1(p, v & 255);\n");
    rt_gb_puts("    ls_plat_store1(p + 1, (v >> 8) & 255);\n");
    rt_gb_puts("    return 0;\n");
    rt_gb_puts("}\n");
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_storeu32(p, v) -> 0\n");
    rt_gb_puts("open ls_bit64 ls_plat_storeu32(ls_bit64 p, ls_bit64 v){\n");
    rt_gb_puts("    ls_plat_store1(p, v & 255);\n");
    rt_gb_puts("    ls_plat_store1(p + 1, (v >> 8) & 255);\n");
    rt_gb_puts("    ls_plat_store1(p + 2, (v >> 16) & 255);\n");
    rt_gb_puts("    ls_plat_store1(p + 3, (v >> 24) & 255);\n");
    rt_gb_puts("    return 0;\n");
    rt_gb_puts("}\n");
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_storeu64(p, v) -> 0\n");
    rt_gb_puts("open ls_bit64 ls_plat_storeu64(ls_bit64 p, ls_bit64 v){\n");
    rt_gb_puts("    ls_plat_storeu32(p, v & 4294967295);\n");
    rt_gb_puts("    ls_plat_storeu32(p + 4, (v >> 32) & 4294967295);\n");
    rt_gb_puts("    return 0;\n");
    rt_gb_puts("}\n");
    return 0;
}

// ------------------------------------------------------------
// 生成：ls_plat_popcount
// ------------------------------------------------------------
open ls_bit64 rt_gm_emit_popcount(ls_bit64 has_popcnt){
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_popcount(x) -> number of 1 bits\n");
    rt_gb_puts("//   platform POPCNT: ");
    rt_gb_put_int(has_popcnt);
    rt_gb_puts("\n");
    rt_gb_puts("open ls_bit64 ls_plat_popcount(ls_bit64 x){\n");
    rt_gb_puts("    ls_bit64 n = 0;\n");
    rt_gb_puts("    ls_bit64 v = x;\n");
    rt_gb_puts("    loop (; v != 0 ; ; ;) {\n");
    rt_gb_puts("        v = v & (v - 1);\n");
    rt_gb_puts("        n = n + 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    return n;\n");
    rt_gb_puts("}\n");
    return 0;
}

// ------------------------------------------------------------
// 生成：ls_plat_clz
// ------------------------------------------------------------
open ls_bit64 rt_gm_emit_clz(ls_bit64 has_lzcnt){
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_clz(x) -> leading zeros (x==0 returns 64)\n");
    rt_gb_puts("//   platform LZCNT: ");
    rt_gb_put_int(has_lzcnt);
    rt_gb_puts("\n");
    rt_gb_puts("open ls_bit64 ls_plat_clz(ls_bit64 x){\n");
    rt_gb_puts("    or (x == 0) { return 64; };\n");
    rt_gb_puts("    ls_bit64 n = 0;\n");
    rt_gb_puts("    ls_bit64 top = 1;\n");
    rt_gb_puts("    top = top << 63;\n");
    rt_gb_puts("    ls_bit64 v = x;\n");
    rt_gb_puts("    loop (; (v & top) == 0 ; ; ;) {\n");
    rt_gb_puts("        v = v << 1;\n");
    rt_gb_puts("        n = n + 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    return n;\n");
    rt_gb_puts("}\n");
    return 0;
}

// ------------------------------------------------------------
// 生成：ls_plat_ctz
// ------------------------------------------------------------
open ls_bit64 rt_gm_emit_ctz(){
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_ctz(x) -> trailing zeros (x==0 returns 64)\n");
    rt_gb_puts("open ls_bit64 ls_plat_ctz(ls_bit64 x){\n");
    rt_gb_puts("    or (x == 0) { return 64; };\n");
    rt_gb_puts("    ls_bit64 n = 0;\n");
    rt_gb_puts("    ls_bit64 v = x;\n");
    rt_gb_puts("    loop (; (v & 1) == 0 ; ; ;) {\n");
    rt_gb_puts("        v = v >> 1;\n");
    rt_gb_puts("        n = n + 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    return n;\n");
    rt_gb_puts("}\n");
    return 0;
}

// ------------------------------------------------------------
// 生成：ls_plat_rot
// ------------------------------------------------------------
open ls_bit64 rt_gm_emit_rot(){
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_rotl(x, k) -> rotate left by k (k in 0..63)\n");
    rt_gb_puts("open ls_bit64 ls_plat_rotl(ls_bit64 x, ls_bit64 k){\n");
    rt_gb_puts("    ls_bit64 kk = k & 63;\n");
    rt_gb_puts("    or (kk == 0) { return x; };\n");
    rt_gb_puts("    return (x << kk) | (x >> (64 - kk));\n");
    rt_gb_puts("}\n");
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_rotr(x, k) -> rotate right by k (k in 0..63)\n");
    rt_gb_puts("open ls_bit64 ls_plat_rotr(ls_bit64 x, ls_bit64 k){\n");
    rt_gb_puts("    ls_bit64 kk = k & 63;\n");
    rt_gb_puts("    or (kk == 0) { return x; };\n");
    rt_gb_puts("    return (x >> kk) | (x << (64 - kk));\n");
    rt_gb_puts("}\n");
    return 0;
}

// ------------------------------------------------------------
// 生成：ls_plat_bswap
// ------------------------------------------------------------
open ls_bit64 rt_gm_emit_bswap(){
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_bswap64(x) -> byte-swapped 64-bit value\n");
    rt_gb_puts("open ls_bit64 ls_plat_bswap64(ls_bit64 x){\n");
    rt_gb_puts("    ls_bit64 r = 0;\n");
    rt_gb_puts("    ls_bit64 i = 0;\n");
    rt_gb_puts("    loop (; i < 8 ; ; ;) {\n");
    rt_gb_puts("        r = r | (((x >> (i << 3)) & 255) << ((7 - i) << 3));\n");
    rt_gb_puts("        i = i + 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    return r;\n");
    rt_gb_puts("}\n");
    return 0;
}

// ------------------------------------------------------------
// 生成：ls_plat_str_ops
// ------------------------------------------------------------
open ls_bit64 rt_gm_emit_str_ops(){
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_strlen(s) -> byte length up to \\0\n");
    rt_gb_puts("open ls_bit64 ls_plat_strlen(ls_bit64 s){\n");
    rt_gb_puts("    ls_bit64 i = 0;\n");
    rt_gb_puts("    loop (; ls_plat_load1(s + i) != 0 ; ; ;) {\n");
    rt_gb_puts("        i = i + 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    return i;\n");
    rt_gb_puts("}\n");
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_strcmp(a, b) -> <0 / 0 / >0\n");
    rt_gb_puts("open ls_bit64 ls_plat_strcmp(ls_bit64 a, ls_bit64 b){\n");
    rt_gb_puts("    ls_bit64 i = 0;\n");
    rt_gb_puts("    loop (; ; ; ;) {\n");
    rt_gb_puts("        ls_bit64 ca = ls_plat_load1(a + i);\n");
    rt_gb_puts("        ls_bit64 cb = ls_plat_load1(b + i);\n");
    rt_gb_puts("        or (ca < cb) { return 0 - 1; };\n");
    rt_gb_puts("        or (ca > cb) { return 1; };\n");
    rt_gb_puts("        or (ca == 0) { return 0; };\n");
    rt_gb_puts("        i = i + 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    return 0;\n");
    rt_gb_puts("}\n");
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_strncmp(a, b, n) -> compare first n bytes\n");
    rt_gb_puts("open ls_bit64 ls_plat_strncmp(ls_bit64 a, ls_bit64 b, ls_bit64 n){\n");
    rt_gb_puts("    ls_bit64 i = 0;\n");
    rt_gb_puts("    loop (; i < n ; ; ;) {\n");
    rt_gb_puts("        ls_bit64 ca = ls_plat_load1(a + i);\n");
    rt_gb_puts("        ls_bit64 cb = ls_plat_load1(b + i);\n");
    rt_gb_puts("        or (ca < cb) { return 0 - 1; };\n");
    rt_gb_puts("        or (ca > cb) { return 1; };\n");
    rt_gb_puts("        or (ca == 0) { return 0; };\n");
    rt_gb_puts("        i = i + 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    return 0;\n");
    rt_gb_puts("}\n");
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_strcpy(dst, src) -> dst\n");
    rt_gb_puts("open ls_bit64 ls_plat_strcpy(ls_bit64 dst, ls_bit64 src){\n");
    rt_gb_puts("    ls_bit64 i = 0;\n");
    rt_gb_puts("    loop (; ; ; ;) {\n");
    rt_gb_puts("        ls_bit64 c = ls_plat_load1(src + i);\n");
    rt_gb_puts("        ls_plat_store1(dst + i, c);\n");
    rt_gb_puts("        or (c == 0) { return dst; };\n");
    rt_gb_puts("        i = i + 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    return dst;\n");
    rt_gb_puts("}\n");
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_strncpy(dst, src, n) -> dst   (zero-pads rest)\n");
    rt_gb_puts("open ls_bit64 ls_plat_strncpy(ls_bit64 dst, ls_bit64 src, ls_bit64 n){\n");
    rt_gb_puts("    ls_bit64 i = 0;\n");
    rt_gb_puts("    ls_bit64 done = 0;\n");
    rt_gb_puts("    loop (; i < n ; ; ;) {\n");
    rt_gb_puts("        ls_bit64 c = 0;\n");
    rt_gb_puts("        or (done == 0) { c = ls_plat_load1(src + i); };\n");
    rt_gb_puts("        ls_bit64 keep = 0;\n");
    rt_gb_puts("        or (done == 0) { keep = 1; };\n");
    rt_gb_puts("        or (keep == 1) { ls_plat_store1(dst + i, c); };\n");
    rt_gb_puts("        ls_bit64 hit0 = 0;\n");
    rt_gb_puts("        or (c == 0) { hit0 = 1; };\n");
    rt_gb_puts("        or (hit0 == 1) { done = 1; };\n");
    rt_gb_puts("        i = i + 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    return dst;\n");
    rt_gb_puts("}\n");
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_strchr(s, c) -> first occurrence, 0 if not found\n");
    rt_gb_puts("open ls_bit64 ls_plat_strchr(ls_bit64 s, ls_bit64 c){\n");
    rt_gb_puts("    ls_bit64 i = 0;\n");
    rt_gb_puts("    ls_bit64 cc = c & 255;\n");
    rt_gb_puts("    loop (; ; ; ;) {\n");
    rt_gb_puts("        ls_bit64 x = ls_plat_load1(s + i);\n");
    rt_gb_puts("        or (x == cc) { return s + i; };\n");
    rt_gb_puts("        or (x == 0) { return 0; };\n");
    rt_gb_puts("        i = i + 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    return 0;\n");
    rt_gb_puts("}\n");
    return 0;
}

// ------------------------------------------------------------
// 生成：ls_plat_u64_to_dec
// ------------------------------------------------------------
open ls_bit64 rt_gm_emit_u64_to_dec(){
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_u64_to_dec(buf, x) -> written byte count (no \\0 counted)\n");
    rt_gb_puts("//   buf needs >= 21 bytes; buf[ret] = 0\n");
    rt_gb_puts("open ls_bit64 ls_plat_u64_to_dec(ls_bit64 buf, ls_bit64 x){\n");
    rt_gb_puts("    or (x == 0) {\n");
    rt_gb_puts("        ls_plat_store1(buf, 48);\n");
    rt_gb_puts("        ls_plat_store1(buf + 1, 0);\n");
    rt_gb_puts("        return 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    ls_bit64 v = x;\n");
    rt_gb_puts("    ls_bit64 n = 0;\n");
    rt_gb_puts("    loop (; v > 0 ; ; ;) {\n");
    rt_gb_puts("        ls_bit64 d = v % 10;\n");
    rt_gb_puts("        ls_plat_store1(buf + 20 - n, 48 + d);\n");
    rt_gb_puts("        v = v / 10;\n");
    rt_gb_puts("        n = n + 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    ls_bit64 start = 21 - n;\n");
    rt_gb_puts("    ls_bit64 i = 0;\n");
    rt_gb_puts("    loop (; i < n ; ; ;) {\n");
    rt_gb_puts("        ls_bit64 c = ls_plat_load1(buf + start + i);\n");
    rt_gb_puts("        ls_plat_store1(buf + i, c);\n");
    rt_gb_puts("        i = i + 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    ls_plat_store1(buf + n, 0);\n");
    rt_gb_puts("    return n;\n");
    rt_gb_puts("}\n");
    return 0;
}

// ------------------------------------------------------------
// 生成：ls_plat_i64_to_dec
// ------------------------------------------------------------
open ls_bit64 rt_gm_emit_i64_to_dec(){
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_i64_to_dec(buf, x) -> written byte count (signed)\n");
    rt_gb_puts("open ls_bit64 ls_plat_i64_to_dec(ls_bit64 buf, ls_bit64 x){\n");
    rt_gb_puts("    or (x < 0) {\n");
    rt_gb_puts("        ls_plat_store1(buf, 45);\n");
    rt_gb_puts("        ls_bit64 n = ls_plat_u64_to_dec(buf + 1, 0 - x);\n");
    rt_gb_puts("        return n + 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    return ls_plat_u64_to_dec(buf, x);\n");
    rt_gb_puts("}\n");
    return 0;
}

// ------------------------------------------------------------
// 生成：ls_plat_u64_to_hex
// ------------------------------------------------------------
open ls_bit64 rt_gm_emit_u64_to_hex(){
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_u64_to_hex(buf, x) -> 16 (fixed width, lowercase, no \\0)\n");
    rt_gb_puts("//   buf needs >= 17 bytes\n");
    rt_gb_puts("open ls_bit64 ls_plat_u64_to_hex(ls_bit64 buf, ls_bit64 x){\n");
    rt_gb_puts("    ls_bit64 i = 0;\n");
    rt_gb_puts("    loop (; i < 16 ; ; ;) {\n");
    rt_gb_puts("        ls_bit64 sh = (15 - i) << 2;\n");
    rt_gb_puts("        ls_bit64 d = (x >> sh) & 15;\n");
    rt_gb_puts("        ls_bit64 ch = 87 + d;\n");
    rt_gb_puts("        or (d < 10) { ch = 48 + d; };\n");
    rt_gb_puts("        ls_plat_store1(buf + i, ch);\n");
    rt_gb_puts("        i = i + 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    ls_plat_store1(buf + 16, 0);\n");
    rt_gb_puts("    return 16;\n");
    rt_gb_puts("}\n");
    return 0;
}

// ------------------------------------------------------------
// 生成：ls_plat_u64_to_bin
// ------------------------------------------------------------
open ls_bit64 rt_gm_emit_u64_to_bin(){
    rt_gb_puts("\n");
    rt_gb_puts("// ls_plat_u64_to_bin(buf, x) -> 64 (fixed width, no \\0)\n");
    rt_gb_puts("//   buf needs >= 65 bytes\n");
    rt_gb_puts("open ls_bit64 ls_plat_u64_to_bin(ls_bit64 buf, ls_bit64 x){\n");
    rt_gb_puts("    ls_bit64 i = 0;\n");
    rt_gb_puts("    loop (; i < 64 ; ; ;) {\n");
    rt_gb_puts("        ls_bit64 sh = 63 - i;\n");
    rt_gb_puts("        ls_bit64 d = (x >> sh) & 1;\n");
    rt_gb_puts("        ls_plat_store1(buf + i, 48 + d);\n");
    rt_gb_puts("        i = i + 1;\n");
    rt_gb_puts("    };\n");
    rt_gb_puts("    ls_plat_store1(buf + 64, 0);\n");
    rt_gb_puts("    return 64;\n");
    rt_gb_puts("}\n");
    return 0;
}


