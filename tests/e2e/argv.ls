module argv;
// 测试：读到命令行 argc/argv（验证自有 _start 从栈传参正确）
import ls_platform;
extern ls_bit64 ls_print_int:(ls_bit64)v;
extern ls_bit64 ls_print_str_fd:(ls_bit64)fd,p:(ls_bit64)p,n:(ls_bit64)n;

open ls_bit64 say:(ls_bit8 *)s,n:(ls_bit64)n{ ls_bit64 p = s; return ls_print_str_fd:2,p:p,n:n; }

ls_bit64 main:(ls_bit64)argc,argv:(ls_bit64)argv,envp:(ls_bit64)envp{
    say:"argc=",n:5;
    ls_print_int:argc;
    say:"\n",n:1;
    return 0;
}
