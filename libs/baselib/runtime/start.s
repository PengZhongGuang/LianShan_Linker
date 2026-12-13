# runtime/start.s
#
# 连山目标程序启动代码（macOS x86_64）
#
# macOS 系统调用号 = 0x2000000 + N
#   exit = 0x2000001
#
# ★ 事实一：dyld 走 LC_MAIN 跳到入口时，已按标准 ABI 设好
#   %rdi = argc, %rsi = argv, %rdx = envp（正是 C main 三参数约定）。
#   所以本文件**绝不能再从栈上取 argc/argv** —— 栈上此时是 dyld 私有布局
#   （实测 (%rsp)=0x10，不是 argc），覆盖会冲掉正确值。
#
# ★ 事实二：SysV ABI 要求 **call 指令执行时 %rsp % 16 == 0**（即被子函数看到的
#   %rsp % 16 == 8，因为 call 会压 8 字节返回地址）。
#   dyld 跳进 _start 时 %rsp 是 8 mod 16（实测 0x...378）——这是「刚被 call 过」
#   的状态，符合它作为被动入口的身份。但我们要**主动 call _main**，就必须先把
#   %rsp 对齐到 16 的倍数，否则 _main 里再 call libSystem（execve/fork/write）
#   时栈是歪的，表现为 #GP / 参数错乱 / 莫名返回 1。
#
# ★ 本文件存在的意义：
#   直接用 -nostartfiles 且不指定入口时，ld 把 _main 当入口；dyld 传参没问题，
#   但 _main 的 `ret` 会返回到 (%rsp) 上的随机地址——小函数碰巧能活，
#   大函数（局部变量多、栈帧深）直接错乱。实测：局部变量 257 个以上时返回值
#   莫名变成 n-256，且与栈大小无关。
#   修法：-Wl,-e,_start 把入口指向本文件，由本文件正确对齐后 call _main，
#   并在其后接管退出。

    .text
    .globl _start

_start:
    and $-16, %rsp          # 对齐到 16 字节（SysV 要求 call 时 %rsp % 16 == 0）
    call _main              # %rdi/%rsi/%rdx 已是 argc/argv/envp，不要动
    mov %rax, %rdi          # main 返回值 → exit status
    mov $0x2000001, %rax
    syscall
1:
    jmp 1b
