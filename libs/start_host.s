# ============================================================
# libs/start_host.s —— 宿主编译链（clang, LC_MAIN）自有启动入口
#
# 本入口用于 clang 链接出来的 lslink_bin 本体（LC_MAIN 格式）。
# LC_MAIN 下 dyld 按标准 ABI 把 %rdi=argc %rsi=argv %rdx=envp 设好寄存器，
# 因此从寄存器取参数直接传 main。不依赖任何外部运行时 start。
#
# 注意：产物二进制用 start_lslink.s（LC_UNIXTHREAD，从栈取）；两者用途不同。
# ============================================================
    .text
    .globl _start

_start:
    andq $-16, %rsp          # SysV：call 前 %rsp % 16 == 0
    callq _main              # rdi/rsi/rdx 已由 dyld 按 ABI 设好
    movq %rax, %rdi          # exit code
    movl $0x2000001, %eax    # sys_exit
    syscall
    hlt
