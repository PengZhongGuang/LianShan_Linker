// ls_process.ls
//
// I. 进程 / 退出（连山版）
// 平台层没有进程族，这里直接用 ls_syscallN 封装（Darwin BSD 号）。
//   exit=1  fork=2  execve=59  wait4=61  dup=41  dup2=90

module ls_process;

import ls_platform;

// 进程退出（不返回）
open ls_bit64 ls_exit:(ls_bit64)code{
    ls_plat_syscall1:1,a1:code;
    return 0;
}

open ls_bit64 ls_fork:(){
    return ls_plat_syscall0:2;
}

open ls_bit64 ls_execve:(ls_bit64)path,argv:(ls_bit64)argv,envp:(ls_bit64)envp{
    return ls_plat_syscall3:59,a1:path,a2:argv,a3:envp;
}

// wait4(pid, status, options, 0)
open ls_bit64 ls_waitpid:(ls_bit64)pid,status:(ls_bit64)status,options:(ls_bit64)options{
    return ls_plat_syscall4:61,a1:pid,a2:status,a3:options,a4:0;
}

open ls_bit64 ls_dup:(ls_bit64)fd{
    return ls_plat_syscall1:41,a1:fd;
}

open ls_bit64 ls_dup2:(ls_bit64)oldfd,newfd:(ls_bit64)newfd{
    return ls_plat_syscall2:90,a1:oldfd,a2:newfd;
}
