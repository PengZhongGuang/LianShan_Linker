module hello;
extern ls_bit64 ls_emit_print_str:(ls_bit8 *)s_ptr;
ls_bit64 main:(ls_bit64)argc,argv:(ls_bit64)argv,envp:(ls_bit64)envp{
    ls_emit_print_str:"hello from lslink\n";
    return 0;
}
