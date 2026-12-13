/* gen/ls_process.h
 *
 * I. 进程 / 退出（与 ls_exit / fork / execve / waitpid 对齐）
 */
#ifndef LS_GEN_PROCESS_H
#define LS_GEN_PROCESS_H

#include "ls_types.h"

void    ls_exit(ls_bit64 code);
ls_bit64 ls_fork(void);
ls_bit64 ls_execve(ls_bit64 path, ls_bit64 argv, ls_bit64 envp);
ls_bit64 ls_waitpid(ls_bit64 pid, ls_bit64 status, ls_bit64 options);
ls_bit64 ls_dup(ls_bit64 fd);
ls_bit64 ls_dup2(ls_bit64 oldfd, ls_bit64 newfd);

#endif /* LS_GEN_PROCESS_H */
