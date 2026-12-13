// src/platform/gen/ls_mksrc.ls
// 平台模块生成驱动（driver）：调用生成器把结果写到 src/platout_ls/
// 输出路径由 argv[1] 传入，不传则用默认路径；不硬编码。

module ls_mksrc;

import ls_probe;
import ls_function_generation;
extern ls_bit64 ls_argv_at(ls_bit64 argv, ls_bit64 i);

ls_bit64 main(ls_bit64 argc, ls_bit64 argv, ls_bit64 envp){
    ls_bit64 default_path = "src/platout_ls/ls_platform_x86_64_macos.ls";
    ls_bit64 out = default_path;
    or (argc > 1) {
        out = ls_argv_at(argv, 1);
    };
    return ls_gen_write_module(out);
}
