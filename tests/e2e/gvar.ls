module gvar;
import ls_platform;
extern ls_bit64 ls_print_int:(ls_bit64)v;
extern ls_bit64 ls_print_str:(ls_bit64)s,n:(ls_bit64)n;
extern ls_bit64 ls_print_str_fd:(ls_bit64)fd,p:(ls_bit64)p,n:(ls_bit64)n;
extern ls_bit64 ls_emit_print_str:(ls_bit8 *)s_ptr;
open ls_bit64 g:(ls_bit8 *)s,n:(ls_bit64)n{ ls_bit64 p = s; return ls_print_str_fd:1,p:p,n:n; }
// 借助外部数据：读一个全局数组
open ls_bit64 get_tab:(ls_bit64)i{
    ls_bit64 tab[8];
    tab[0] = 100; tab[1] = 200; tab[2] = 300; tab[3] = 400;
    return ls_plat_loadu64:(tab + i * 8);
}
ls_bit64 main:(ls_bit64)argc,argv:(ls_bit64)argv,envp:(ls_bit64)envp{
    ls_bit64 a = get_tab:0;
    ls_bit64 b = get_tab:3;
    g:"tab0=",n:5; ls_print_int:a; g:" tab3=",n:6; ls_print_int:b; g:"\n",n:1;
    return 0;
}
