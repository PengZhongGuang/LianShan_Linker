/* gen/ls_syscall.h
 *
 * G. 系统调用 / 平台（与 ls_plat_syscall / mmap / open / read / write 对齐）
 *
 * 本层直接封装 Darwin x86_64 的 syscall（0x2000000 + 号），
 * 供上层 ls_alloc / ls_process / ls_printf 使用。
 * 0 层基础点：这里是最贴近裸机的一层。
 */
#ifndef LS_GEN_SYSCALL_H
#define LS_GEN_SYSCALL_H

#include "ls_types.h"

/* 原始 syscall（Darwin 编号需 +0x2000000，本函数接收「已加基址」的号）*/
ls_bit64 ls_syscall0(ls_bit64 nr);
ls_bit64 ls_syscall1(ls_bit64 nr, ls_bit64 a1);
ls_bit64 ls_syscall2(ls_bit64 nr, ls_bit64 a1, ls_bit64 a2);
ls_bit64 ls_syscall3(ls_bit64 nr, ls_bit64 a1, ls_bit64 a2, ls_bit64 a3);
ls_bit64 ls_syscall4(ls_bit64 nr, ls_bit64 a1, ls_bit64 a2, ls_bit64 a3, ls_bit64 a4);
ls_bit64 ls_syscall5(ls_bit64 nr, ls_bit64 a1, ls_bit64 a2, ls_bit64 a3, ls_bit64 a4, ls_bit64 a5);
ls_bit64 ls_syscall6(ls_bit64 nr, ls_bit64 a1, ls_bit64 a2, ls_bit64 a3, ls_bit64 a4, ls_bit64 a5, ls_bit64 a6);

/* 内存映射（Darwin mmap 直接 syscall）*/
ls_bit64 ls_mmap(ls_bit64 addr, ls_bit64 len, ls_bit64 prot, ls_bit64 flags, ls_bit64 fd, ls_bit64 off);
ls_bit64 ls_munmap(ls_bit64 addr, ls_bit64 len);

/* 文件 IO */
ls_bit64 ls_open(ls_bit64 path, ls_bit64 flags, ls_bit64 mode);
ls_bit64 ls_read(ls_bit64 fd, ls_bit64 buf, ls_bit64 n);
ls_bit64 ls_write(ls_bit64 fd, ls_bit64 buf, ls_bit64 n);
ls_bit64 ls_close(ls_bit64 fd);
ls_bit64 ls_lseek(ls_bit64 fd, ls_bit64 off, ls_bit64 whence);

#endif /* LS_GEN_SYSCALL_H */
