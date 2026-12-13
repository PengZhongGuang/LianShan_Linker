module hello;
extern ls_bit64 ls_print_str:(ls_bit64)s,n:(ls_bit64)n;
ls_bit64 main:(ls_bit64)argc,argv:(ls_bit64)argv,envp:(ls_bit64)envp{
    ls_print_str:"hello from lslink\n",n:18;
    return 0;
}
