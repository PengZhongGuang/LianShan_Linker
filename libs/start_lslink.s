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
    callq _main
    movq %rax, %rdi          # exit code
    movl $0x2000001, %eax    # sys_exit
    syscall
    hlt
