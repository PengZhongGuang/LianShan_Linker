// Lian Shan Linker/src/test_ld.ls —— 链接器开发期端到端自测（不属生产文件）
// 用法：make -C "Lian Shan Linker" test   → 产出 build/test_ld
//       build/test_ld out.bin <obj1.o> [obj2.o ...]
//       /tmp/lnk/test_ld out.bin <obj1.o> [obj2.o ...]
//
// 阶段 1：读 .o → 合并符号 → 布局 → 重定位规划 → 写出可执行

module main_test_ld;

import ld_layout;
import mo_format;
import mo_reader;
import mo_symtab;
import mo_reloc;
import mo_writer;


ls_bit64 main:(ls_bit64)argc,argv:(ls_bit64)argv){
    mo_rd_arena_init:268435456;

    // argv[1] = 输出文件，其余为 .o
    or (argc < 3) {
        mo_rd_print_cstr:"usage: test_ld <out> <obj...>\n";
        return 1;
    };

    ls_bit64 out_path = mo_rd_argv:argv,i:1;
    ls_bit64 out_len = mo_rd_strlen:out_path;

    MoObjSoA *objs = mo_objs_new:8;
    ls_bit64 i = 2;
    loop (; i < argc ; ; ;) {
        ls_bit64 p = mo_rd_argv:argv,i:i;
        ls_bit64 pl = mo_rd_strlen:p;
        or ((mo_read_obj:objs,path_ptr:p,path_len:pl) == 0) { return 1; };
        i = i + 1;
    };
    SymSoA *syms = sym_new:;
    or ((sym_merge_all:objs,syms:syms) == 0) { return 1; };
    or ((sym_check_undef:syms) == 0) { return 1; };

    ls_bit64 start_idx = sym_find_defined:syms,name_ptr:"_start",name_len:6;
    or (start_idx == (0 - 1)) {
        mo_rd_print_cstr:"no _start\n";
        return 1;
    };

    LdLayout *l = ld_new:;
    or ((ld_build:l,objs:objs,syms:syms) == 0) { return 1; };
    sym_assign_addrs:syms,objs:objs,l:l;
    l.entry_off = (mo_load_at:syms.out_addr,i:start_idx) - MO_TEXT_VMADDR;

    RelPatch *rl = rel_new:8192;
    or ((rel_plan_all:objs,syms:syms,l:l,rl:rl) == 0) { return 1; };
    mo_rd_print_cstr:"relocs=";
    mo_rd_print_int:rl.n;
    mo_rd_print_cstr:"\n";

    ls_bit64 fd = mo_rd_open:out_path,f:0x601,m:493;
    or (fd < 0) {
        mo_rd_print_cstr:"cannot create output\n";
        return 1;
    };
    ls_bit64 ok = mo_write_exec:objs,syms:syms,l:l,rl:rl,fd64:fd;
    mo_rd_close:fd;
    or (ok == 1) {
        mo_rd_print_cstr:"wrote ";
        mo_rd_print:out_path,n:out_len;
        mo_rd_print_cstr:"\n";
        return 0;
    };
    mo_rd_print_cstr:"write failed\n";
    return 1;
}
