# src/platform/ls_probe_x86_64_macos.s
#
# 连山平台探针的汇编实现（x86_64 / macOS）
#
# 为什么需要这个文件：
#   连山语言没有内联汇编、没有 syscall 语法、没有 cpuid 语法，
#   所以「探测」本体只能在汇编里做。ls_probe.ls 负责组织流程和汇总，
#   本文件提供两个底层入口：
#
#     _ls_plat_probe_syscall(nr)        → 1 = 可用 / 0 = 不可用
#     _ls_plat_probe_cpu_feature(bit)   → 1 = 可用 / 0 = 不可用
#
# ⚠️ Darwin syscall 判错方式（踩过的坑，详见 Error_Log.md B-15）：
#   失败时 **置 carry 标志**，errno 放在 rax（正数）。
#   判法必须是 `jc`，不是 `cmp $0, %rax`。
#
# ⚠️ waitpid(61) 裸调用返回 EPERM，必须用 wait4(7)。

    .text

# ============================================================
# _ls_plat_probe_syscall(nr) → 1 / 0
#   用「无副作用」的方式探测：只调用不会改变进程状态的系统调用。
#   对 fork / execve / exit 这类危险调用，改用「已知可用性表」返回。
# ============================================================
    .globl _ls_plat_probe_syscall
_ls_plat_probe_syscall:
    push %rbp
    mov %rsp, %rbp
    push %rbx
    mov %rdi, %rbx              # 保存 syscall 号

    # ---- 危险调用：不真执行，直接按已实测结论返回 ----
    cmp $1, %rbx                # exit
    je .Lprobe_danger_ok
    cmp $2, %rbx                # fork
    je .Lprobe_danger_ok
    cmp $59, %rbx               # execve
    je .Lprobe_danger_ok

    # ---- 安全调用：真调用一次，看是否被拒绝 ----
    # 无参数调用不安全的（如 write 需要 buf），逐个特判
    cmp $4, %rbx                # write：写 0 字节到 stdout，无副作用
    je .Lprobe_write
    cmp $3, %rbx                # read：读 0 字节
    je .Lprobe_read
    cmp $5, %rbx                # open：打开一个必然不存在的路径
    je .Lprobe_open
    cmp $6, %rbx                # close：关一个非法 fd（EBADF 也算 syscall 存在）
    je .Lprobe_close
    cmp $92, %rbx               # fcntl：F_GETFD on fd 1
    je .Lprobe_fcntl
    cmp $188, %rbx              # stat：stat 一个必然不存在的路径
    je .Lprobe_stat
    cmp $42, %rbx               # pipe：真建管道，随后关闭
    je .Lprobe_pipe
    cmp $41, %rbx               # dup：dup(stdout)
    je .Lprobe_dup
    cmp $90, %rbx               # dup2：dup2(1,1) 无副作用
    je .Lprobe_dup2
    cmp $97, %rbx               # socket：建 AF_UNIX 流 socket，随即关闭
    je .Lprobe_socket
    cmp $197, %rbx              # mmap：匿名映射一页，随即 munmap
    je .Lprobe_mmap
    cmp $7, %rbx                # wait4：wait4(-1, NULL, WNOHANG) 无子进程时返回 ECHILD
    je .Lprobe_wait4
    cmp $20, %rbx               # getpid：直接调
    je .Lprobe_getpid

    # 未知编号：不带参数调一次，能返回不崩就算存在
    mov $0x2000000, %rax
    add %rbx, %rax
    syscall
    jmp .Lprobe_exist

.Lprobe_danger_ok:
    mov $1, %rax
    jmp .Lprobe_done

.Lprobe_write:
    # ⚠️ 不能传 NULL buf + len 0：macOS 上会崩（不是返回 EFAULT）
    # 改为写一个真实的可读缓冲到 /dev/null 等价的 fd（先 open /dev/null）
    lea .Ldevnull(%rip), %rdi
    mov $1, %rsi                # O_WRONLY
    xor %rdx, %rdx
    mov $0x2000005, %rax
    syscall
    jc .Lprobe_write_direct
    mov %rax, %r12              # /dev/null fd
    mov %rax, %rdi
    lea .Lbytes(%rip), %rsi
    mov $1, %rdx
    mov $0x2000004, %rax
    syscall
    mov %r12, %rdi
    mov $0x2000006, %rax
    syscall
    mov $1, %rax
    jmp .Lprobe_done
.Lprobe_write_direct:
    # 退化路径：写 0 字节到 stdout
    mov $1, %rdi
    lea .Lbytes(%rip), %rsi
    xor %rdx, %rdx
    mov $0x2000004, %rax
    syscall
    jmp .Lprobe_exist

.Lprobe_read:
    xor %rdi, %rdi              # fd 0
    xor %rsi, %rsi              # buf NULL
    xor %rdx, %rdx              # len 0
    mov $0x2000003, %rax
    syscall
    jmp .Lprobe_exist

.Lprobe_open:
    lea .Lno_such(%rip), %rdi
    xor %rsi, %rsi              # O_RDONLY
    xor %rdx, %rdx
    mov $0x2000005, %rax
    syscall
    jc .Lprobe_exist            # 打开失败(ENOENT) 也说明 syscall 存在
    mov %rax, %rdi              # 真打开了就关掉
    mov $0x2000006, %rax
    syscall
    mov $1, %rax
    jmp .Lprobe_done

.Lprobe_close:
    mov $-1, %rdi               # 非法 fd → EBADF
    mov $0x2000006, %rax
    syscall
    jmp .Lprobe_exist

.Lprobe_fcntl:
    mov $1, %rdi                # stdout
    mov $1, %rsi                # F_GETFD
    xor %rdx, %rdx
    mov $0x200005C, %rax
    syscall
    jmp .Lprobe_exist

.Lprobe_stat:
    lea .Lno_such(%rip), %rdi
    sub $256, %rsp
    mov %rsp, %rsi
    mov $0x20000BC, %rax
    syscall
    add $256, %rsp
    jmp .Lprobe_exist

.Lprobe_pipe:
    sub $16, %rsp
    mov %rsp, %rdi
    mov $0x200002A, %rax
    syscall
    jc .Lprobe_exist_pop16
    # 建成了就关两端
    mov 0(%rsp), %rdi
    mov $0x2000006, %rax
    syscall
    mov 4(%rsp), %rdi
    mov $0x2000006, %rax
    syscall
    add $16, %rsp
    mov $1, %rax
    jmp .Lprobe_done
.Lprobe_exist_pop16:
    add $16, %rsp
    mov $1, %rax
    jmp .Lprobe_done

.Lprobe_dup:
    mov $1, %rdi                # dup(stdout)
    mov $0x2000029, %rax
    syscall
    jc .Lprobe_exist
    mov %rax, %rdi              # 关掉 dup 出来的 fd
    mov $0x2000006, %rax
    syscall
    mov $1, %rax
    jmp .Lprobe_done

.Lprobe_dup2:
    # ⚠️ 不能 dup2(1,1)：在无 crt 的裸程序里会弄坏 stdout
    # 改为把 stdout 复制到一个高位 fd 再关掉
    mov $1, %rdi
    mov $99, %rsi
    mov $0x200005A, %rax
    syscall
    jc .Lprobe_exist
    mov $99, %rdi
    mov $0x2000006, %rax
    syscall
    mov $1, %rax
    jmp .Lprobe_done

.Lprobe_socket:
    mov $1, %rdi                # AF_UNIX
    mov $1, %rsi                # SOCK_STREAM
    xor %rdx, %rdx
    mov $0x2000061, %rax
    syscall
    jc .Lprobe_exist
    mov %rax, %rdi
    mov $0x2000006, %rax
    syscall
    mov $1, %rax
    jmp .Lprobe_done

.Lprobe_mmap:
    xor %rdi, %rdi              # addr NULL
    mov $4096, %rsi             # len 一页
    mov $3, %rdx                # PROT_READ|PROT_WRITE
    mov $0x1002, %r10           # MAP_ANON|MAP_PRIVATE
    mov $-1, %r8                # fd
    xor %r9, %r9                # offset
    mov $0x20000C5, %rax
    syscall
    jc .Lprobe_exist
    mov %rax, %r12              # 保留地址
    mov %rax, %rdi
    mov $4096, %rsi
    mov $0x2000049, %rax        # munmap (73)
    syscall
    mov $1, %rax
    jmp .Lprobe_done

.Lprobe_wait4:
    mov $-1, %rdi               # WAIT_ANY
    xor %rsi, %rsi              # status NULL
    mov $1, %rdx                # WNOHANG
    xor %r10, %r10
    mov $0x2000007, %rax
    syscall
    # 成功(返回子 pid) 或 ECHILD 都说明 wait4 存在
    jmp .Lprobe_exist

.Lprobe_getpid:
    mov $0x2000014, %rax
    syscall
    jmp .Lprobe_exist

.Lprobe_exist:
    # 走到这里说明 syscall 返回了（不论成败）→ 存在，返回 1
    mov $1, %rax
    jmp .Lprobe_done

.Lprobe_done:
    pop %rbx
    pop %rbp
    ret

.Lno_such:
    .asciz "/nonexistent_ls_probe_path"
.Ldevnull:
    .asciz "/dev/null"
.Lbytes:
    .ascii " "

# ============================================================
# _ls_plat_probe_cpu_feature(bit) → 1 / 0
#   用 CPUID 查询。bit 含义见 ls_probe.ls 的 PLAT_FEAT_*。
#
#   CPUID 1 (EAX=1):  ECX  SSE3[0] SSSE3[9] SSE41[19] SSE42[20]
#                     POPCNT[23] AES[25] AVX[28] FMA[12]
#   CPUID 7 (EAX=7,ECX=0): EBX  BMI1[3] AVX2[5] BMI2[8]
#   CPUID 0x80000001: ECX  LZCNT[5]
#   RDRAND: CPUID 1 ECX[30]
#   SSE2: CPUID 1 EDX[26]（x86_64 必有）
# ============================================================
    .globl _ls_plat_probe_cpu_feature
_ls_plat_probe_cpu_feature:
    push %rbp
    mov %rsp, %rbp
    push %rbx
    push %r12
    mov %rdi, %r12              # bit

    # ---- SSE2：x86_64 体系结构保证，直接返回 1 ----
    cmp $0, %r12                # PLAT_FEAT_SSE2
    je .Lfeat_yes

    # ---- 读 CPUID leaf 1 ----
    mov $1, %eax
    xor %ecx, %ecx
    cpuid
    # 此时 ECX = 特性位

    cmp $1, %r12                # SSE3 → ECX[0]
    je .Lfeat_ecx_0
    cmp $2, %r12                # SSSE3 → ECX[9]
    je .Lfeat_ecx_9
    cmp $3, %r12                # SSE4.1 → ECX[19]
    je .Lfeat_ecx_19
    cmp $4, %r12                # SSE4.2 → ECX[20]
    je .Lfeat_ecx_20
    cmp $5, %r12                # AVX → ECX[28]
    je .Lfeat_ecx_28
    cmp $10, %r12               # AES → ECX[25]
    je .Lfeat_ecx_25
    cmp $11, %r12               # POPCNT → ECX[23]
    je .Lfeat_ecx_23
    cmp $9, %r12                # FMA → ECX[12]
    je .Lfeat_ecx_12
    cmp $13, %r12               # RDRAND → ECX[30]
    je .Lfeat_ecx_30

    # ---- 需要 CPUID leaf 7 ----
    cmp $6, %r12                # AVX2 → 7:EBX[5]
    je .Lfeat_7_ebx_5
    cmp $7, %r12                # BMI1 → 7:EBX[3]
    je .Lfeat_7_ebx_3
    cmp $8, %r12                # BMI2 → 7:EBX[8]
    je .Lfeat_7_ebx_8
    cmp $12, %r12               # LZCNT → 0x80000001:ECX[5]
    je .Lfeat_ext_ecx_5

    # 未知 bit
    xor %rax, %rax
    jmp .Lfeat_done

.Lfeat_ecx_0:
    bt $0, %ecx
    jc .Lfeat_yes
    jmp .Lfeat_no
.Lfeat_ecx_9:
    bt $9, %ecx
    jc .Lfeat_yes
    jmp .Lfeat_no
.Lfeat_ecx_12:
    bt $12, %ecx
    jc .Lfeat_yes
    jmp .Lfeat_no
.Lfeat_ecx_19:
    bt $19, %ecx
    jc .Lfeat_yes
    jmp .Lfeat_no
.Lfeat_ecx_20:
    bt $20, %ecx
    jc .Lfeat_yes
    jmp .Lfeat_no
.Lfeat_ecx_23:
    bt $23, %ecx
    jc .Lfeat_yes
    jmp .Lfeat_no
.Lfeat_ecx_25:
    bt $25, %ecx
    jc .Lfeat_yes
    jmp .Lfeat_no
.Lfeat_ecx_28:
    bt $28, %ecx
    jc .Lfeat_yes
    jmp .Lfeat_no
.Lfeat_ecx_30:
    bt $30, %ecx
    jc .Lfeat_yes
    jmp .Lfeat_no

.Lfeat_7_ebx_3:
    mov $7, %eax
    xor %ecx, %ecx
    cpuid
    bt $3, %ebx
    jc .Lfeat_yes
    jmp .Lfeat_no
.Lfeat_7_ebx_5:
    mov $7, %eax
    xor %ecx, %ecx
    cpuid
    bt $5, %ebx
    jc .Lfeat_yes
    jmp .Lfeat_no
.Lfeat_7_ebx_8:
    mov $7, %eax
    xor %ecx, %ecx
    cpuid
    bt $8, %ebx
    jc .Lfeat_yes
    jmp .Lfeat_no

.Lfeat_ext_ecx_5:
    mov $0x80000000, %eax
    cpuid
    cmp $0x80000001, %eax
    jb .Lfeat_no               # 不支持扩展 leaf
    mov $0x80000001, %eax
    xor %ecx, %ecx
    cpuid
    bt $5, %ecx
    jc .Lfeat_yes
    jmp .Lfeat_no

.Lfeat_yes:
    mov $1, %rax
    jmp .Lfeat_done
.Lfeat_no:
    xor %rax, %rax
.Lfeat_done:
    pop %r12
    pop %rbx
    pop %rbp
    ret

# ============================================================
# _ls_plat_vendor(buf) — 写 12 字节 vendor 字符串到 buf
#   如 "GenuineIntel" / "AuthenticAMD"
# ============================================================
    .globl _ls_plat_vendor
_ls_plat_vendor:
    push %rbp
    mov %rsp, %rbp
    push %rbx
    mov %rdi, %r8               # buf
    xor %eax, %eax
    cpuid
    mov %ebx, 0(%r8)
    mov %edx, 4(%r8)
    mov %ecx, 8(%r8)
    pop %rbx
    pop %rbp
    ret

# ============================================================
# _ls_plat_cpu_flags(cpuid_leaf, subleaf) → 返回 64 位特性字
#   bit n = 对应寄存器的第 n 位
#   leaf=1    → ECX 打包到低 32 位
#   leaf=7    → EBX 打包到低 32 位
# ============================================================
    .globl _ls_plat_cpu_flags
_ls_plat_cpu_flags:
    push %rbp
    mov %rsp, %rbp
    push %rbx
    push %r12
    mov %rdi, %r12
    mov %rsi, %rcx
    mov %r12, %rax
    cpuid
    # 按 leaf 选择返回哪个寄存器
    cmp $1, %r12
    je .Lflags_ecx
    cmp $7, %r12
    je .Lflags_ebx
    # 默认返回 EDX
    mov %edx, %eax
    jmp .Lflags_done
.Lflags_ecx:
    mov %ecx, %eax
    jmp .Lflags_done
.Lflags_ebx:
    mov %ebx, %eax
.Lflags_done:
    pop %r12
    pop %rbx
    pop %rbp
    ret

    .section __TEXT,__cstring,cstring_literals

# ============================================================
# 位图静态存储（连山无模块级可变变量，放在这里）
# ============================================================
    .data
    .p2align 3
_ls_plat_syscall_bits:
    .quad 0
_ls_plat_cpu_bits:
    .quad 0

    .text
# ------------------------------------------------------------
# _ls_plat_syscall_bits_slot() → 位图地址
# ------------------------------------------------------------
    .globl _ls_plat_syscall_bits_slot
_ls_plat_syscall_bits_slot:
    lea _ls_plat_syscall_bits(%rip), %rax
    ret

# ------------------------------------------------------------
# _ls_plat_cpu_bits_slot() → 位图地址
# ------------------------------------------------------------
    .globl _ls_plat_cpu_bits_slot
_ls_plat_cpu_bits_slot:
    lea _ls_plat_cpu_bits(%rip), %rax
    ret
