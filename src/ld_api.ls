// Lian Shan Linker/src/ld_api.ls
// 链接器 API 层（对 main.ls 的薄封装）
//
// 设计：
//   - 状态全部走调用方给的 LdCtx（指针），链接器本身无全局状态
//   - 输入是 argv 数组（char*[]），输出 out_buf/out_len，由 main.ls 落盘
//   - 只暴露两个函数：lsld_api_run / lsld_api_version
//
// 规避坑：
//   - 函数参数 ≤5
//   - 不返回 struct 值

module ld_api;

import mo_format;
import mo_reader;
import mo_symtab;
import ld_layout;
import mo_reloc;
import mo_writer;
import ld_main;
import ls_platform;


open const ls_bit64 LD_API_OK    = 0;
open const ls_bit64 LD_API_ERR   = 1;

open const ls_bit64 LD_API_VERSION = 1;

// ------------------------------------------------------------
// 链接上下文（调用方分配，通常 512 字节）
// ------------------------------------------------------------
open bitGroup LdCtx {
    ls_bit64 status;        // 0=ok 1=err
    ls_bit64 err_code;      // 见 LD_ERR_*
    ls_bit64 err_ptr;       // 出错信息（静态字符串）
    ls_bit64 n_inputs;
    ls_bit64 entry_off;
    ls_bit64 text_size;
    ls_bit64 data_size;
    ls_bit64 linkedit_size;
    ls_bit64 out_ptr;
    ls_bit64 out_len;
}

// 错误码（和文档对齐）
open const ls_bit64 LD_ERR_NONE         = 0;
open const ls_bit64 LD_ERR_BAD_INPUT    = 1;
open const ls_bit64 LD_ERR_UNDEF_SYM    = 2;
open const ls_bit64 LD_ERR_DUP_SYM      = 3;
open const ls_bit64 LD_ERR_NO_ENTRY     = 4;
open const ls_bit64 LD_ERR_BAD_RELOC    = 5;
open const ls_bit64 LD_ERR_LAYOUT       = 6;

open LdCtx *ld_ctx_new:(){
    LdCtx *c = mo_rd_grow_one:128;
    c.status = LD_API_OK;
    c.err_code = LD_ERR_NONE;
    c.err_ptr = 0;
    c.n_inputs = 0;
    c.entry_off = 0;
    c.text_size = 0;
    c.data_size = 0;
    c.linkedit_size = 0;
    c.out_ptr = 0;
    c.out_len = 0;
    return c;
}

open ls_bit64 lsld_api_version:(){
    return LD_API_VERSION;
}

// ------------------------------------------------------------
// 主入口：对 ld_main.ls 的 lsld_main 做薄封装
//   argv[0] = 程序名
//   argv[1..n] = .o/.a 路径
//   "-o" <out> 输出路径（必需）
//   真正的链接流水线在 lsld_main（读对象→合并符号→查未定义→找 _start
//   →布局→重定位→写可执行），本函数只做状态回填。
//   返回 0 成功 / 1 失败，ctx 记录状态。
// ------------------------------------------------------------
open ls_bit64 lsld_api_run:(LdCtx *)ctx,argc:(ls_bit64)argc,argv:(ls_bit64)argv{
    or (argc < 2) {
        ctx.status = LD_API_ERR;
        ctx.err_code = LD_ERR_BAD_INPUT;
        ctx.err_ptr = "lsld:no input objects";
        return 1;
    };

    // 统计输入数（非 flag 参数），便于回填 ctx
    ls_bit64 i = 1;
    ls_bit64 n_in = 0;
    loop (; i < argc ; ; ;) {
        ls_bit64 arg = mo_rd_argv:argv,i:i;
        or (arg == 0) { i = argc; };
        or (arg != 0) {
            ls_bit64 alen = mo_rd_strlen:arg;
            or (alen > 0 && (ls_plat_load1:arg) != 45) {
                n_in = n_in + 1;
            };
            i = i + 1;
        };
    };
    ctx.n_inputs = n_in;

    // 转调完整链接流水线（内部会 arena_init、解析 argv、写文件到 -o）
    ls_bit64 rc = lsld_main:argc,argv:argv,envp:0;
    or (rc != 0) {
        ctx.status = LD_API_ERR;
        ctx.err_code = LD_ERR_LAYOUT;
        ctx.err_ptr = "lsld:link failed";
        return 1;
    };

    ctx.status = LD_API_OK;
    ctx.err_code = LD_ERR_NONE;
    ctx.err_ptr = 0;
    return 0;
}
