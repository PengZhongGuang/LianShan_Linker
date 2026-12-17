// src/linker_ls/ld_main.ls
// 链接器入口：解析 argv → 读 .o → 符号合并 → 布局 → 重定位 → 写可执行

module ld_main;

import mo_format;
import mo_reader;
import mo_symtab;
import ld_layout;
import mo_reloc;
import mo_writer;
import ls_platform;



// ------------------------------------------------------------
// 参数解析结果
// ------------------------------------------------------------
open bitGroup LdOptions {
    ls_bit64 inputs;         // .o 路径数组（裸地址，坑：不能写成 ls_bit64 *inputs）
    ls_bit64 n_inputs;
    ls_bit64 out_ptr;
    ls_bit64 out_len;
    ls_bit64 verbose;
}

open LdOptions *ld_opts_new:(){
    LdOptions *o = mo_rd_grow_one:256;
    o.inputs = mo_rd_alloc_p:(32 * 8);
    o.n_inputs = 0;
    o.out_ptr = 0;
    o.out_len = 0;
    o.verbose = 0;
    return o;
}

// 解析：lsld in1.o in2.o ... -o out [-v]
open ls_bit64 ld_is_flag:(ls_bit64)arg,alen:(ls_bit64)alen,ch:(ls_bit64)ch{
    ls_bit64 r = 0;
    or (alen == 2) {
        ls_bit64 c0 = ls_plat_load1:arg;
        ls_bit64 c1 = ls_plat_load1:(arg + 1);
        or (c0 == 45) { or (c1 == ch) { r = 1; }; };
    };
    return r;
}

open ls_bit64 ld_add_input:(LdOptions *)o,arg:(ls_bit64)arg{
    ls_plat_storeu64:(o.inputs + o.n_inputs * 8),v:arg;
    o.n_inputs = o.n_inputs + 1;
    return 0;
}

open ls_bit64 ld_parse_body:(ls_bit64)o0,argc:(ls_bit64)argc,argv:(ls_bit64)argv,i0:(ls_bit64)i0{
    // ⚠ 编译器 bug（2026-11-07）：结构体指针**形参**会被当成符号地址
    //    （生成 `movq $_mo_load_at, %rax`）→ 形参一律用 ls_bit64 收地址
    ls_bit64 opt = o0;
    // 坑：直接调 ld_load_at(opt,0) 会被编成 `movq $_mo_load_at, %rax`
    //     → 用平台层裸 load
    ls_bit64 inputs_ptr = ls_plat_loadu64:(opt + 0);
    ls_bit64 n_in = ls_plat_loadu64:(opt + 8);
    ls_bit64 i = i0;
    ls_bit64 nleft = argc - 1;
    loop (; nleft > 0 ; ; ;) {
        nleft = nleft - 1;
        ls_bit64 arg = mo_rd_argv:argv,i:i;
            // 防越界：i 超 argc 时 argv[i] 可能为 0
        or (arg == 0) { return 0; };
        ls_bit64 alen = mo_rd_strlen:arg;
        or ((ld_is_flag:arg,alen:alen,ch:111) == 1) {          // -o
            i = i + 1;
            or (i < argc) {
                ls_bit64 op = mo_rd_argv:argv,i:i;
                ls_plat_storeu64:(opt + 16),v:op;
                ls_plat_storeu64:(opt + 24),mo_rd_strlen:op;
            };
        };
        or ((ld_is_flag:arg,alen:alen,ch:118) == 1) {          // -v
            ls_plat_storeu64:(opt + 32),v:1;
        };
        or (alen > 0 && (ls_plat_load1:arg) != 45) {
            ls_plat_storeu64:(inputs_ptr + n_in * 8),v:arg;
            n_in = n_in + 1;
            ls_plat_storeu64:(opt + 8),v:n_in;
        };
        i = i + 1;
    };
    return 0;
}



// ------------------------------------------------------------
// 主入口
// ------------------------------------------------------------
open ls_bit64 lsld_main:(ls_bit64)argc,argv:(ls_bit64)argv,envp:(ls_bit64)envp{
    mo_rd_arena_init:268435456;

    LdOptions *opt = ld_opts_new:;
    // 坑：4 参包装函数会被编译器错误内联（i 初值丢失）→ 直接调 body
    ls_bit64 opt_addr = opt;
    ld_parse_body:opt_addr,argc:argc,argv:argv,i0:1;

    or (opt.n_inputs == 0) {
        mo_rd_print_cstr:"usage: lsld <obj...> -o <out> [-v]\n";
        return 1;
    };
    or (opt.out_ptr == 0) {
        mo_rd_print_cstr:"lsld: missing -o\n";
        return 1;
    };

    // 1. 读所有 .o
    MoObjSoA *objs = mo_objs_new:8;
    ls_bit64 i = 0;
    loop (; i < opt.n_inputs ; ; ;) {
        ls_bit64 p = ls_plat_loadu64:(opt.inputs + i * 8);
            ls_bit64 pl = mo_rd_strlen:p;
        or ((mo_read_obj:objs,path_ptr:p,path_len:pl) == 0) {
            mo_rd_print_cstr:"lsld: read_obj failed\n";
            return 1;
        };
        i = i + 1;
    };

    // 2. 符号合并
    SymSoA *syms = sym_new:;
    or ((sym_merge_all:objs,syms:syms) == 0) {
        mo_rd_print_cstr:"lsld: sym_merge failed\n";
        return 1;
    };
    or ((sym_check_undef:syms) == 0) {
        mo_rd_print_cstr:"lsld: undefined symbols\n";
        return 1;
    };

    // 3. 找入口 _start
    ls_bit64 _sname = "_start";
    ls_bit64 start_idx = sym_find_defined:syms,name_ptr:_sname,name_len:6;
    or (opt.verbose == 1) {
        mo_rd_print_cstr:"lsld: start_idx=";
        mo_rd_print_int:start_idx;
        mo_rd_print_cstr:"\n";
    };
    or (start_idx == (0 - 1)) {
        mo_rd_print_cstr:"lsld: no _start\n";
        return 1;
    };

    // 4. 段布局
    LdLayout *l = ld_new:;
    or ((ld_build:l,objs:objs,syms:syms) == 0) {
        mo_rd_print_cstr:"lsld: layout failed\n";
        return 1;
    };

    // 5. 算符号地址
    sym_assign_addrs:syms,objs:objs,l:l;

    // 6. 入口偏移
    ls_bit64 start_addr = mo_load_at:syms.out_addr,i:start_idx;
    l.entry_off = start_addr - MO_TEXT_VMADDR;
    or (opt.verbose == 1) {
        mo_rd_print_cstr:"lsld: start_addr=";
        mo_rd_print_int:start_addr;
        mo_rd_print_cstr:" entry_off=";
        mo_rd_print_int:l.entry_off;
        mo_rd_print_cstr:"\n";
    };

    // 6.5 重定位规划
    RelPatch *rl = rel_new:65536;
    or ((rel_plan_all:objs,syms:syms,l:l,rl:rl) == 0) {
        mo_rd_print_cstr:"lsld: reloc plan failed\n";
        return 1;
    };

    // 7. 写文件
    ls_bit64 fd = mo_rd_open:opt.out_ptr,f:0x601,m:493;   // O_CREAT|O_TRUNC|O_WRONLY, 0755
    or (fd < 0) {
        mo_rd_print_cstr:"lsld: cannot create output\n";
        return 1;
    };
    ls_bit64 ok = mo_write_exec:objs,syms:syms,l:l,rl:rl,fd64:fd;
    mo_rd_close:fd;

    or (ok == 1) {
        or (opt.verbose == 1) {
            mo_rd_print_cstr:"lsld: wrote ";
            mo_rd_print:opt.out_ptr,n:opt.out_len;
            mo_rd_print_cstr:"\n";
        };
        return 0;
    };
    return 1;
}

// ============================================================
// 连山编译器 main 的约定：入口符号 _ls_main
// ============================================================
open ls_bit64 ld_entry:(ls_bit64)argc,argv:(ls_bit64)argv,envp:(ls_bit64)envp{
    return lsld_main:argc,argv:argv,envp:envp;
}
