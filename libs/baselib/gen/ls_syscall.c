/* gen/ls_syscall.c
 *
 * G. 系统调用实现 —— Darwin x86_64
 *
 * 用内联汇编直接发 syscall（与编译器 ls_plat_syscall*_raw 等价）。
 * Darwin：syscall 号需加 0x2000000 基址；错误时 CF=1，rax=errno。
 * 本层返回 rax 原值，调用方判断负值/进位。
 */
#include "ls_syscall.h"

#define SYS_BASE 0x2000000UL

static inline ls_bit64 sc0(ls_bit64 nr, ls_bit64 a1, ls_bit64 a2, ls_bit64 a3,
                           ls_bit64 a4, ls_bit64 a5, ls_bit64 a6, int nargs) {
    ls_bit64 ret;
    register ls_bit64 r10 __asm__("r10") = a4;
    register ls_bit64 r8  __asm__("r8")  = a5;
    register ls_bit64 r9  __asm__("r9")  = a6;
    (void)nargs;
    __asm__ volatile(
        "syscall"
        : "=a"(ret)
        : "a"((nr) + SYS_BASE), "D"(a1), "S"(a2), "d"(a3),
          "r"(r10), "r"(r8), "r"(r9)
        : "rcx", "r11", "memory");
    return ret;
}

ls_bit64 ls_syscall0(ls_bit64 nr) { return sc0(nr,0,0,0,0,0,0,0); }
ls_bit64 ls_syscall1(ls_bit64 nr, ls_bit64 a1) { return sc0(nr,a1,0,0,0,0,0,1); }
ls_bit64 ls_syscall2(ls_bit64 nr, ls_bit64 a1, ls_bit64 a2) { return sc0(nr,a1,a2,0,0,0,0,2); }
ls_bit64 ls_syscall3(ls_bit64 nr, ls_bit64 a1, ls_bit64 a2, ls_bit64 a3) { return sc0(nr,a1,a2,a3,0,0,0,3); }
ls_bit64 ls_syscall4(ls_bit64 nr, ls_bit64 a1, ls_bit64 a2, ls_bit64 a3, ls_bit64 a4) { return sc0(nr,a1,a2,a3,a4,0,0,4); }
ls_bit64 ls_syscall5(ls_bit64 nr, ls_bit64 a1, ls_bit64 a2, ls_bit64 a3, ls_bit64 a4, ls_bit64 a5) { return sc0(nr,a1,a2,a3,a4,a5,0,5); }
ls_bit64 ls_syscall6(ls_bit64 nr, ls_bit64 a1, ls_bit64 a2, ls_bit64 a3, ls_bit64 a4, ls_bit64 a5, ls_bit64 a6) { return sc0(nr,a1,a2,a3,a4,a5,a6,6); }

/* Darwin syscall 编号 */
#define SYS_mmap      197
#define SYS_munmap    73
#define SYS_open      5
#define SYS_read      3
#define SYS_write     4
#define SYS_close     6
#define SYS_lseek     199

/* Darwin mmap 通过 syscall 200 (SYS_mmap 旧编号) 传指针不便；这里改用 syscall 197 的 6 参数形态。
   Darwin x86_64 mmap 号 = 197，参数 (addr,len,prot,flags,fd,off)。 */
ls_bit64 ls_mmap(ls_bit64 addr, ls_bit64 len, ls_bit64 prot, ls_bit64 flags, ls_bit64 fd, ls_bit64 off) {
    return ls_syscall6(SYS_mmap, addr, len, prot, flags, fd, off);
}
ls_bit64 ls_munmap(ls_bit64 addr, ls_bit64 len) {
    return ls_syscall2(SYS_munmap, addr, len);
}
ls_bit64 ls_open(ls_bit64 path, ls_bit64 flags, ls_bit64 mode) {
    return ls_syscall3(SYS_open, path, flags, mode);
}
ls_bit64 ls_read(ls_bit64 fd, ls_bit64 buf, ls_bit64 n) {
    return ls_syscall3(SYS_read, fd, buf, n);
}
ls_bit64 ls_write(ls_bit64 fd, ls_bit64 buf, ls_bit64 n) {
    return ls_syscall3(SYS_write, fd, buf, n);
}
ls_bit64 ls_close(ls_bit64 fd) {
    return ls_syscall1(SYS_close, fd);
}
ls_bit64 ls_lseek(ls_bit64 fd, ls_bit64 off, ls_bit64 whence) {
    return ls_syscall3(SYS_lseek, fd, off, whence);
}
