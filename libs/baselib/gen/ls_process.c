/* gen/ls_process.c
 *
 * I. 进程实现（Darwin x86_64 syscall）
 */
#include "ls_process.h"
#include "ls_syscall.h"

#define SYS_exit      1
#define SYS_fork      2
#define SYS_read      3   /* unused here */
#define SYS_execve    59
#define SYS_wait4     61
#define SYS_dup       41
#define SYS_dup2      90

void ls_exit(ls_bit64 code) {
    ls_syscall1(SYS_exit, code);
    /* 不应返回 */
    for (;;) { }
}

ls_bit64 ls_fork(void) {
    return ls_syscall0(SYS_fork);
}
ls_bit64 ls_execve(ls_bit64 path, ls_bit64 argv, ls_bit64 envp) {
    return ls_syscall3(SYS_execve, path, argv, envp);
}
ls_bit64 ls_waitpid(ls_bit64 pid, ls_bit64 status, ls_bit64 options) {
    return ls_syscall4(SYS_wait4, pid, status, options, 0);
}
ls_bit64 ls_dup(ls_bit64 fd) {
    return ls_syscall1(SYS_dup, fd);
}
ls_bit64 ls_dup2(ls_bit64 oldfd, ls_bit64 newfd) {
    return ls_syscall2(SYS_dup2, oldfd, newfd);
}
