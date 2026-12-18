# ============================================================
# libs/start_lslink.s —— 链接器自有启动入口（不依赖 GCC runtime/start.s）
#
# 背景：链接器产出的二进制是 LC_UNIXTHREAD 静态格式。该模式下内核直接
#   跳入口，栈顶布局是标准 SysV： [argc][argv0][argv1]...[NULL][envp...]
#   （不经 dyld，所以 argc/argv 在栈上，不在寄存器里）。
# 本入口从栈读取 argc/argv 后按 C 调用约定传给 main(argc,argv,0)。
#
# ★ 链接器第一铁律：绝不修改 GCC 的 runtime/start.s，用自己的入口。
# ============================================================
    .text
    .globl _start

_start:
    movq (%rsp), %rdi        # argc
    leaq 8(%rsp), %rsi       # argv
    xorq %rdx, %rdx          # envp = 0（暂不处理）
    andq $-16, %rsp          # SysV：call 前 %rsp % 16 == 0

    # ── 模块构造器表（__DATA,__ls_ctor）─────────────────────────
    #    边界符号 __ls_ctor_begin / __ls_ctor_end 由连山编译器每个 .o 提供；
    #    没有点（弱未定义 → 地址 0）时跳过。
    leaq __ls_ctor_begin(%rip), %rbx
    leaq __ls_ctor_end(%rip), %r12
    testq %rbx, %rbx
    jz .L_ctor_done
.L_ctor_loop:
    cmpq %r12, %rbx
    jae .L_ctor_done
    movq (%rbx), %rax
    testq %rax, %rax
    jz .L_ctor_next          # 0 = 空槽/哨兵
    callq *%rax
.L_ctor_next:
    addq $8, %rbx
    jmp .L_ctor_loop
.L_ctor_done:

    callq _main
    movq %rax, %rdi          # exit code
    movl $0x2000001, %eax    # sys_exit
    syscall
    hlt
