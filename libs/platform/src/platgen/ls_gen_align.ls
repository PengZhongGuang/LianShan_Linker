// src/platform/ls_gen_align.ls
// 连山平台代码生成器 —— 对齐辅助。
//
// ============================================================
// 【归属】
// ============================================================
//   I. ls_plat_is_aligned / ls_plat_align_up（纯算术，不涉及访存）
//
// ============================================================
// 【命名】rt_ga_emit_*（generation align）
// 【缓冲】全部经 ls_gen_buf 的 rt_gb_* 原语写入
// ============================================================

module ls_gen_align;

import ls_gen_buf;

// ============================================================
// I. 对齐辅助（纯算术，不涉及访存）
// ============================================================
open ls_bit64 rt_ga_emit_align(){
    rt_gb_puts("\n// ---- 对齐辅助 ----\n");
    rt_gb_puts("// p 是否按 a 字节对齐（a 必须是 2 的幂）\n");
    rt_gb_puts("open ls_bit64 ls_plat_is_aligned(ls_bit64 p, ls_bit64 a){\n");
    rt_gb_puts("    ls_bit64 r = 0;\n");
    rt_gb_puts("    or ((p & (a - 1)) == 0) { r = 1; };\n");
    rt_gb_puts("    return r;\n");
    rt_gb_puts("}\n");

    rt_gb_puts("// 把 v 向上对齐到 a 的整数倍（a 必须是 2 的幂）\n");
    rt_gb_puts("open ls_bit64 ls_plat_align_up(ls_bit64 v, ls_bit64 a){\n");
    rt_gb_puts("    return (v + a - 1) & (0 - a);\n");
    rt_gb_puts("}\n");
    return 0;
}

