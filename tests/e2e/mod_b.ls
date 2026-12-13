module mod_b;
extern ls_bit64 ls_print_str:(ls_bit64)s,n:(ls_bit64)n;
extern ls_bit64 a_greet:(ls_bit64)v;
ls_bit64 main:(ls_bit64)argc,argv:(ls_bit64)argv,envp:(ls_bit64)envp{
    ls_bit64 r = a_greet:42;
    ls_print_str:" ",n:1; ls_print_str:" B main\n",n:8;
    return 0;
}
