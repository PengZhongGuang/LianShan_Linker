// src/linker_ls/lslink.ls
// 链接器门面：import 全部子模块，供 `lsc -c lslink.ls` 一次性编译

module lslink;

import mo_format;
import mo_reader;
import mo_symtab;
import mo_dylib;
import ld_layout;
import mo_reloc;
import mo_writer;
import ld_main;

// 自举入口：runtime/start.o 的 _start 会 call _main(argc, argv, envp)
open ls_bit64 main:(ls_bit64)argc,argv:(ls_bit64)argv,envp:(ls_bit64)envp{
    return lsld_main:argc,argv:argv,envp:envp;
}
