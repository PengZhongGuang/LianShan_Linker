// src/platform/ls_gen_buf.ls
// 连山平台代码生成器 —— 共享输出缓冲与写入原语。
//
// ============================================================
// 【用途】
// ============================================================
// 所有 ls_gen_*.ls 分片模块（mem / syscall / str / ...）都通过本模块往同一个
// 16KB 缓冲区里拼连山源码，最后由 ls_mksrc.ls 一次性落盘。
//
// ============================================================
// 【必须 open】
// ============================================================
// 连山「所有声明默认私有」（docs/grammar.md:49），
// 跨模块调用必须加 open，故本文件所有对外函数都是 open 的 rt_gb_*。
//
// ============================================================
// 【命名规则】
// ============================================================
//   缓冲原语      →  rt_gb_*     （generation buffer）
//   生成函数分片  →  rt_gm_* / rt_gs_* / rt_gint_*   （见各分片文件头）
//   导出入口      →  ls_gen_*    （只在 ls_function_generation.ls 里）
//
// ============================================================
// 【限制】
// ============================================================
//   - 连山没有文件写入 API，这里只拼字符串，落盘由 .s 侧 _ls_plat_emit_write 完成
//   - 全模块上限 GEN_BUF_SIZE = 16384 字节（.s 侧静态数据，不在 .ls 里分配）

module ls_gen_buf;

// ------------------------------------------------------------
// 依赖
// ------------------------------------------------------------
extern ls_bit64 ls_plat_gen_buf_slot();
extern ls_bit64 ls_plat_gen_len_slot();

open const ls_bit64 GEN_BUF_SIZE = 16384;

// CPU 特性位（与 ls_probe 的 PLAT_FEAT_* 对齐）
open const ls_bit64 GEN_FEAT_SSE2   = 0;
open const ls_bit64 GEN_FEAT_AVX2   = 6;
open const ls_bit64 GEN_FEAT_BMI2   = 8;
open const ls_bit64 GEN_FEAT_POPCNT = 11;
open const ls_bit64 GEN_FEAT_LZCNT  = 12;

// ------------------------------------------------------------
// 缓冲原语
// ------------------------------------------------------------
open ls_bit64 rt_gb_buf(){
    return ls_plat_gen_buf_slot();
}

open ls_bit64 rt_gb_len(){
    return ls_plat_gen_len_slot();
}

open ls_bit64 rt_gb_load(ls_bit64 addr){
    ls_bit64 *pp[] = addr;
    return pp[0];
}

open ls_bit64 rt_gb_store(ls_bit64 addr, ls_bit64 v){
    ls_bit64 *pp[] = addr;
    pp[0] = v;
    return 0;
}

open ls_bit64 rt_gb_reset(){
    rt_gb_store(rt_gb_len(), 0);
    return 0;
}

open ls_bit64 rt_gb_putc(ls_bit64 c){
    ls_bit64 len_slot = rt_gb_len();
    ls_bit64 n = rt_gb_load(len_slot);
    ls_bit64 word_slot = rt_gb_buf() + n;
    ls_bit64 w = rt_gb_load(word_slot);
    ls_bit64 mask = 255;
    ls_bit64 clr = w & (~mask);
    rt_gb_store(word_slot, clr | (c & 255));
    rt_gb_store(len_slot, n + 1);
    return 0;
}

open ls_bit64 rt_gb_puts(ls_bit8 *s){
    ls_bit64 addr = (ls_bit64)s;
    ls_bit64 i = 0;
    loop (; ; ; ;) {
        ls_bit64 c = rt_gb_load(addr + i) & 255;
        or (c == 0) { return 0; };
        rt_gb_putc(c);
        i = i + 1;
    };
    return 0;
}

open ls_bit64 rt_gb_put_int(ls_bit64 v){
    or (v < 0) {
        rt_gb_putc(45);
        return rt_gb_put_int(0 - v);
    };
    or (v >= 10) {
        rt_gb_put_int(v / 10);
    };
    rt_gb_putc(48 + v % 10);
    return 0;
}

// 十六进制定长 8 位
open ls_bit64 rt_gb_put_hex8(ls_bit64 v){
    ls_bit64 i = 60;
    ls_bit64 cnt = 16;
    loop (; ; ; ;) {
        ls_bit64 d = (v >> i) & 15;
        ls_bit64 ch = 87 + d;
        or (d < 10) { ch = 48 + d; };
        rt_gb_putc(ch);
        i = i - 4;
        cnt = cnt - 1;
        or (cnt == 0) { loopStop; };
    };
    return 0;
}
