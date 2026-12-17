module mod_b;
extern ls_bit64 ls_emit_print_str:(ls_bit8 *)s_ptr;
extern ls_bit64 mod_a_a_greet:(ls_bit64)v;
ls_bit64 main:(ls_bit64)argc,argv:(ls_bit64)argv,envp:(ls_bit64)envp{
    ls_bit64 r = mod_a_a_greet:42;
    ls_emit_print_str:" "; ls_emit_print_str:" B main\n";
    return 0;
}
