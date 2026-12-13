# src/platform/ls_platform_syscall_x86_64_macos.s
#
# 平台层通用 syscall 入口（x86_64 / macOS）
#
# 为什么需要这个文件：
#   连山语言没有 syscall 语法，任何系统调用最终都必须落到汇编。
#   本项目在 ls_probe 里已有「探测」，但那是只管「能不能用」的内部工具；
#   这里提供的是一组**业务可用**的通用入口，供 ls_platform 门面导出。
#
# 约定（全平台统一，上层只需记这一条）：
#   返回值 rax >= 0  → 成功（语义由具体 syscall 决定）
#   返回值 rax <  0  → 失败，rax = -errno
#
# ⚠️ Darwin syscall 判错方式（踩过的坑，详见 Error_Log.md B-15）：
#   失败时置 carry 标志，errno 放在 rax（正数）。
#   判法必须是 `jc`，不是 `cmp $0, %rax`。
#
# ⚠️ Darwin 参数寄存器与 Linux 不同：
#   Linux : rdi rsi rdx rcx r8  r9
#   Darwin: rdi rsi rdx r8  r9  r10   ← 第 4 参在 r8/r9，不是 rcx
#   所以第 4 个参数要写回 r10，第 5 个写回 r8，第 6 个写回 r9。
#
# ⚠️ Darwin syscall 号要加 0x2000000（BSD 类）。
#
# 文件内布局：
#   _ls_plat_syscall6_raw(nr, a1..a6)   通用入口（其余全部转调它）
#   _ls_plat_syscall0_raw..5            便捷入口（少传的参一律补 0）

    .text

# ============================================================
# _ls_plat_syscall6_raw(nr, a1, a2, a3, a4, a5, a6) → rax
#   参数：rdi=nr  rsi=a1  rdx=a2  rcx=a3  r8=a4  r9=a5  栈=a6
# ============================================================
    .globl _ls_plat_syscall6_raw
_ls_plat_syscall6_raw:
    push %rbp
    mov %rsp, %rbp
    push %rbx                    # 保持 16 字节对齐
    push %r12

    mov %rdi, %rax               # syscall 号
    add $0x2000000, %rax         # Darwin BSD 类

    mov %rsi, %rdi               # a1
    mov %rdx, %rsi               # a2
    mov %rcx, %rdx               # a3
    mov %r8,  %r10               # a4 → r10（Darwin）
    mov %r9,  %r8                # a5 → r8
    mov 16(%rbp), %r9            # a6（栈上第一个参数）

    syscall
    jc 1f
    pop %r12
    pop %rbx
    pop %rbp
    ret
1:
    neg %rax                     # carry 置位：rax 是 errno，转成负值
    pop %r12
    pop %rbx
    pop %rbp
    ret

# ============================================================
# _ls_plat_syscall0_raw(nr) → rax
# ============================================================
    .globl _ls_plat_syscall0_raw
_ls_plat_syscall0_raw:
    push %rbp
    mov %rsp, %rbp
    sub $48, %rsp
    movq $0, 0(%rsp)
    movq $0, 8(%rsp)
    movq $0, 16(%rsp)
    movq $0, 24(%rsp)
    movq $0, 32(%rsp)
    movq $0, 40(%rsp)
    xor %esi, %esi
    xor %edx, %edx
    xor %ecx, %ecx
    xor %r8d, %r8d
    xor %r9d, %r9d
    call _ls_plat_syscall6_raw
    leave
    ret

# ============================================================
# _ls_plat_syscall1_raw(nr, a1) → rax
# ============================================================
    .globl _ls_plat_syscall1_raw
_ls_plat_syscall1_raw:
    push %rbp
    mov %rsp, %rbp
    sub $48, %rsp
    movq $0, 0(%rsp)
    movq $0, 8(%rsp)
    movq $0, 16(%rsp)
    movq $0, 24(%rsp)
    movq $0, 32(%rsp)
    movq $0, 40(%rsp)
    # rdi=nr 已是，a1 在 rsi 已是
    xor %edx, %edx
    xor %ecx, %ecx
    xor %r8d, %r8d
    xor %r9d, %r9d
    call _ls_plat_syscall6_raw
    leave
    ret

# ============================================================
# _ls_plat_syscall2_raw(nr, a1, a2) → rax
# ============================================================
    .globl _ls_plat_syscall2_raw
_ls_plat_syscall2_raw:
    push %rbp
    mov %rsp, %rbp
    sub $48, %rsp
    movq $0, 0(%rsp)
    movq $0, 8(%rsp)
    movq $0, 16(%rsp)
    movq $0, 24(%rsp)
    movq $0, 32(%rsp)
    movq $0, 40(%rsp)
    # rdi=nr rsi=a1 rdx=a2 已是
    xor %ecx, %ecx
    xor %r8d, %r8d
    xor %r9d, %r9d
    call _ls_plat_syscall6_raw
    leave
    ret

# ============================================================
# _ls_plat_syscall3_raw(nr, a1, a2, a3) → rax
# ============================================================
    .globl _ls_plat_syscall3_raw
_ls_plat_syscall3_raw:
    push %rbp
    mov %rsp, %rbp
    sub $48, %rsp
    movq $0, 0(%rsp)
    movq $0, 8(%rsp)
    movq $0, 16(%rsp)
    movq $0, 24(%rsp)
    movq $0, 32(%rsp)
    movq $0, 40(%rsp)
    # rdi=nr rsi=a1 rdx=a2 rcx=a3 已是
    xor %r8d, %r8d
    xor %r9d, %r9d
    call _ls_plat_syscall6_raw
    leave
    ret

# ============================================================
# _ls_plat_syscall4_raw(nr, a1, a2, a3, a4) → rax
# ============================================================
    .globl _ls_plat_syscall4_raw
_ls_plat_syscall4_raw:
    push %rbp
    mov %rsp, %rbp
    sub $48, %rsp
    movq $0, 0(%rsp)
    movq $0, 8(%rsp)
    movq $0, 16(%rsp)
    movq $0, 24(%rsp)
    movq $0, 32(%rsp)
    movq $0, 40(%rsp)
    # rdi=nr rsi=a1 rdx=a2 rcx=a3 r8=a4 已是
    xor %r9d, %r9d
    call _ls_plat_syscall6_raw
    leave
    ret

# ============================================================
# _ls_plat_syscall5_raw(nr, a1, a2, a3, a4, a5) → rax
# ============================================================
    .globl _ls_plat_syscall5_raw
_ls_plat_syscall5_raw:
    push %rbp
    mov %rsp, %rbp
    sub $48, %rsp
    movq $0, 0(%rsp)
    movq $0, 8(%rsp)
    movq $0, 16(%rsp)
    movq $0, 24(%rsp)
    movq $0, 32(%rsp)
    movq $0, 40(%rsp)
    call _ls_plat_syscall6_raw
    leave
    ret

# ============================================================
# _ls_plat_abort() → 永不返回
#
# v2.0：失败路径专用（内存分配无可用 chunk 等不可恢复错误）
#   语义等价 SIGABRT 默认处置：进程以 exit 134（= 128 + 6）结束，
#   父进程 waitpid 看到的是「正常退出码 134」而非 signal 6 ——
#   对编译器和测试脚本而言判定方式一致（非 0 即失败）。
# ============================================================
    .globl _ls_plat_abort
_ls_plat_abort:
    movq $0x2000001, %rax        # SYS_exit (macOS BSD: 0x2000000 + 1)
    movq $134, %rdi
    syscall
    ret                          # 不可达
