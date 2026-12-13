/* gen/ls_alloc.c
 *
 * H. 分配实现
 * arena 走 ls_mmap（PROT_READ|WRITE = 3，MAP_PRIVATE|ANON = 0x1002/0x02）。
 */
#include "ls_alloc.h"
#include "ls_syscall.h"
#include "ls_loadstore.h"
#include "ls_memory.h"

#define PROT_READ_WRITE 0x3UL
#define MAP_PRIVATE     0x02UL
#define MAP_ANON        0x1000UL   /* Darwin MAP_ANON */

static ls_bit64 g_arena_base = 0;
static ls_bit64 g_arena_cap  = 0;
static ls_bit64 g_arena_used = 0;

ls_bit64 ls_array_alloc(ls_bit64 n) {
    /* 头 24 字节 + 数据 n，按 8 对齐 */
    ls_bit64 total = ls_align_up(24 + n, 8);
    ls_bit64 base = ls_arena_alloc(total);
    if (base == 0) { return 0; }
    /* 头：base[0] magic, base[8] len, base[16] bytes */
    ls_storeu64(base + 0,  LS_ARRAY_MAGIC);
    ls_storeu64(base + 8,  0);         /* len */
    ls_storeu64(base + 16, n);         /* bytes */
    return base + 24;                    /* 数据区 */
}

ls_bit64 ls_array_len(ls_bit64 data) {
    return ls_loadu64(data - 16);   /* base+8：len */
}
ls_bit64 ls_array_bytes(ls_bit64 data) {
    return ls_loadu64(data - 8);    /* base+16：bytes */
}
ls_bit64 ls_array_set_len(ls_bit64 data, ls_bit64 len) {
    ls_storeu64(data - 16, len);
    return len;
}
ls_bit64 ls_array_magic_ok(ls_bit64 data) {
    return ls_loadu64(data - 24) == LS_ARRAY_MAGIC;
}

ls_bit64 ls_arena_init(ls_bit64 cap) {
    if (g_arena_base != 0) { return g_arena_base; }   /* 已初始化 */
    ls_bit64 base = ls_mmap(0, cap, PROT_READ_WRITE, MAP_PRIVATE | MAP_ANON, (ls_bit64)-1, 0);
    /* Darwin 失败时 syscall 返回小整数 errno（>0 且 < 0x7f），合法用户地址是高位大数。
       用「返回值 <= 0xFFFF」判失败，足够区分 errno(EINVAL=22 等) 与合法地址。 */
    if (base == 0 || base <= (ls_bit64)0xFFFFUL) {
        g_arena_base = 0; g_arena_cap = 0; g_arena_used = 0;
        return 0;
    }
    g_arena_base = base;
    g_arena_cap = cap;
    g_arena_used = 0;
    return base;
}

ls_bit64 ls_arena_alloc(ls_bit64 need) {
    if (g_arena_base == 0) { return 0; }
    ls_bit64 n = ls_align_up(need, 8);
    if (g_arena_used + n > g_arena_cap) { return 0; }
    ls_bit64 p = g_arena_base + g_arena_used;
    g_arena_used = g_arena_used + n;
    return p;
}

ls_bit64 ls_arena_reset(ls_bit64 cap) {
    if (cap > g_arena_cap) { return 0; }
    g_arena_used = 0;
    (void)cap;
    return g_arena_base;
}

ls_bit64 ls_arena_destroy(void) {
    if (g_arena_base == 0) { return 0; }
    ls_bit64 r = ls_munmap(g_arena_base, g_arena_cap);
    g_arena_base = 0;
    g_arena_cap = 0;
    g_arena_used = 0;
    return r;
}
