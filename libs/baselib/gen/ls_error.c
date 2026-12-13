/* gen/ls_error.c
 *
 * J. 错误报告实现
 * 格式与编译器 C 版一致： "<file>:<line>:<col>: error: <msg>\n"
 */
#include "ls_error.h"
#include "ls_format.h"

static ls_bit64 g_file = 0;   /* C 字符串地址 */
static ls_bit64 g_line = 0;
static ls_bit64 g_col  = 0;
static ls_bit64 g_count = 0;

void ls_err_set_location(ls_bit64 file, ls_bit64 line, ls_bit64 col) {
    g_file = file;
    g_line = line;
    g_col  = col;
}

ls_bit64 ls_err_report(ls_bit64 level, const char *fmt, ...) {
    /* 需要 vprintf 语义：这里借 ls_snprintf 重新包装（可变参数转发） */
    char msg[1024];
    /* 用一个内部 va 包装函数 */
    extern ls_bit64 ls_vsnprintf(char *buf, ls_bit64 cap, const char *fmt, __builtin_va_list ap);
    __builtin_va_list ap;
    __builtin_va_start(ap, fmt);
    ls_vsnprintf(msg, sizeof(msg), fmt, ap);
    __builtin_va_end(ap);

    const char *lv = "note";
    if (level == LS_ERR_ERROR)   { lv = "error";   g_count = g_count + 1; }
    if (level == LS_ERR_WARNING) { lv = "warning"; g_count = g_count + 1; }

    if (g_file) {
        ls_printf("%s:%lu:%lu: %s: %s\n", (const char *)(ls_bit64_uintptr)g_file,
                   (unsigned long)g_line, (unsigned long)g_col, lv, msg);
    } else {
        ls_printf("%s: %s\n", lv, msg);
    }
    return g_count;
}

ls_bit64 ls_err_count(void) { return g_count; }
void     ls_err_reset(void) { g_count = 0; }
