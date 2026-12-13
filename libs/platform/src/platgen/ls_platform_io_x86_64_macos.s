# src/platform/ls_platform_io_x86_64_macos.s
#
# 平台生成器的落盘 / 存储支持（x86_64 / macOS）
#
# 提供：
#   _ls_plat_emit_open(path, path_len)  → fd（失败 < 0）
#   _ls_plat_emit_write(fd, buf, n)     → 写入字节数（失败 < 0）
#   _ls_plat_emit_close(fd)             → 0 / < 0
#   _ls_plat_gen_buf_slot()             → 16KB 生成缓冲地址
#   _ls_plat_gen_len_slot()             → 生成长度变量的地址
#
# ⚠️ Darwin syscall 判错必须用 jc（carry），errno 在 rax。
#   详见 Error_Log.md B-15。

    .text

    .macro SYS_SC_OK
        jc 9f
    .endm

# ============================================================
# _ls_plat_emit_open(path, path_len)
#   open(path, O_WRONLY|O_CREAT|O_TRUNC, 0644)
#   O_WRONLY=1, O_CREAT=0x200, O_TRUNC=0x400 → 0x601
# ============================================================
    .globl _ls_plat_emit_open
_ls_plat_emit_open:
    push %rbp
    mov %rsp, %rbp
    # 需要 NUL 结尾的副本，但调用方已保证（gen 里拼的是 C 串）
    mov $0x601, %rsi
    mov $0644, %rdx
    mov $0x2000005, %rax
    syscall
    jc 1f
    pop %rbp
    ret
1:
    mov $-1, %rax
    pop %rbp
    ret

# ============================================================
# _ls_plat_emit_write(fd, buf, n)
# ============================================================
    .globl _ls_plat_emit_write
_ls_plat_emit_write:
    push %rbp
    mov %rsp, %rbp
    mov $0x2000004, %rax
    syscall
    jc 1f
    pop %rbp
    ret
1:
    mov $-1, %rax
    pop %rbp
    ret

# ============================================================
# _ls_plat_emit_close(fd)
# ============================================================
    .globl _ls_plat_emit_close
_ls_plat_emit_close:
    push %rbp
    mov %rsp, %rbp
    mov $0x2000006, %rax
    syscall
    jc 1f
    xor %rax, %rax
    pop %rbp
    ret
1:
    mov $-1, %rax
    pop %rbp
    ret

    .data
    .p2align 3
_ls_plat_gen_len:
    .quad 0

    .bss
    .p2align 4
_ls_plat_gen_buf:
    .space 16384

    .text
# ============================================================
# 缓冲 / 长度取址
# ============================================================
    .globl _ls_plat_gen_buf_slot
_ls_plat_gen_buf_slot:
    lea _ls_plat_gen_buf(%rip), %rax
    ret

    .globl _ls_plat_gen_len_slot
_ls_plat_gen_len_slot:
    lea _ls_plat_gen_len(%rip), %rax
    ret
