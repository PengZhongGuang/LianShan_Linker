// src/linker_ls/lslink.ls
// 链接器门面：import 全部子模块，供 `lsc -c lslink.ls` 一次性编译

module lslink;

import mo_format;
import mo_reader;
import mo_symtab;
import ld_layout;
import mo_reloc;
import mo_writer;
import ld_main;

// 自举入口：runtime/start.o 的 _start 会 call _main(argc, argv, envp)
ls_bit64 main:(ls_bit64)argc,argv:(ls_bit64)argv,envp:(ls_bit64)envp){
    return lsld_main:argc,argv:argv,envp:envp;
}


/*
关键避坑清单（与 main.ls 对齐）

坑	位置	防御
arr[i] 折叠 i 成 0	mo_load_at / ss_load_at / ld_load_at	全部用指针步进（cur + 8），不用 arr[i]
src1 < 0 恒假（ls_bit64 无符号）	sym_find_defined 返回 0 - 1	用 >= 0 判成功；< 0 判失败（-1 位模式是最大无符号）
6+ 参数栈传 bug	mo_write_exec 有 4 参；sym_insert 5 参	上限 5 参，超过就拆成两个函数或过 SoA*
p.f[i] 编译坏	所有 SoA 字段	先 ls_bit64 *f[] = p.field; 再下标
grow_arr 走 TRANSIENT	mo_ensure_obj_cap / ss_ensure_cap	一律用 grow_arr_p（PERSISTENT 层）
for 四段式	全部循环	loop (i; cond; step; ;)，三个分号，} 后不加 ;
or 链末尾 ;	全部多分支	链末尾 };，单块 or(){};
else if 禁止	无	用 or 链或嵌套 if
else {} 空块禁止	无	每个 if 都有真 else
空函数 {} 禁止	无	or(1){...}; 占位
段内重定位 r_symbolnum	w_apply_sect_relocs	连山产物全走 extern，local 分支直接报错退出
strx 到 strtab 边界	w_write_symtab	逐字节写 + \0，不用 ls_memcpy（避免 strtab 尾部越界）
编译顺序（自举）

bash
# 第一版 lslink 用 clang 链接出（bootstrap）
clang -c src/linker_ls/lslink.ls      # 实际走 lsc
lsc src/linker_ls/lslink.ls -o lslink_v1  # lsc_v2 + clang 链接

# 第二版起用 lslink 自己链接
lsc src/linker_ls/lslink.ls -c -o lslink.o
lslink_v1 lslink.o runtime/*.o -o lslink_v2
lslink_v2 lslink.o runtime/*.o -o lslink_v3
cmp lslink_v2 lslink_v3 && echo "自举闭环 OK"
到 lslink_v3 与 lslink_v2 字节相同，链接器这一环完成自举。
*/
