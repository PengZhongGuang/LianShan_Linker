# src/platform/ls_platform_mmap_x86_64_macos.s
#
# 平台层 —— mmap / munmap / mprotect / madvise 原始入口（x86_64 macOS）
#
# ============================================================
# 为什么必须在 .s
# ============================================================
#   连山没有 syscall 语法 → 系统调用只能用汇编桥接。
#   这些符号由 src/platform/ls_platform_syscall_x86_64_macos.s 里的
#   编号表 + 生成器 ls_gen_syscall.ls 调用，这里只为「平台门面」直接暴露。
#
# ============================================================
# 命名约定（与 syscall 族一致）
# ============================================================
#   汇编层一律带 `_raw` 后缀：
#       _ls_plat_mmap_raw / _ls_plat_munmap_raw /
#       _ls_plat_mprotect_raw / _ls_plat_madvise_raw
#   生成器产出的连山函数 ls_plat_mmap(...) 编译后是 _ls_plat_mmap，
#   若汇编同名 → duplicate symbol。故必须 _raw。
#
# ============================================================
# Darwin BSD syscall 号（不含 0x2000000 偏移）
# ============================================================
#   mmap     197    munmap   73
#   mprotect 74     madvise  75
#
# ============================================================
# 返回约定
# ============================================================
#   rax >= 0 成功；macOS 内核出错时 CF=1 且 rax = errno（正数）
#   本实现按「出错返回 -errno」，与 ls_plat_syscallN 一致
#
#   注意：调用方（连山侧）必须传「已展开的」参数 —— 连山无内联汇编，
#   ls_plat_mmap 的 6 个参数（addr/len/prot/flags/fd/off）由生成器
#   逐个搬到 rdi/rsi/rdx/r10/r8/r9。本文件只负责 rax 装号 + syscall。

    .text

# ------------------------------------------------------------
# _ls_plat_mmap_raw(addr, len, prot, flags, fd, off)
#   rdi=addr rsi=len rdx=prot r10=flags r8=fd r9=off
#   → rax = 映射地址 / -errno
#   额外：把 syscall 返回的 CF 转成 -errno
# ------------------------------------------------------------
    .globl _ls_plat_mmap_raw
    .p2align 4
_ls_plat_mmap_raw:
    mov $0x20000C5, %rax          # 197 | 0x2000000
    syscall
    jc 1f
    ret
1:
    neg %rax
    ret

# ------------------------------------------------------------
# _ls_plat_munmap_raw(addr, len)
# ------------------------------------------------------------
    .globl _ls_plat_munmap_raw
    .p2align 4
_ls_plat_munmap_raw:
    mov $0x2000049, %rax          # 73 | 0x2000000
    syscall
    jc 1f
    xor %rax, %rax
    ret
1:
    neg %rax
    ret

# ------------------------------------------------------------
# _ls_plat_mprotect_raw(addr, len, prot)
# ------------------------------------------------------------
    .globl _ls_plat_mprotect_raw
    .p2align 4
_ls_plat_mprotect_raw:
    mov $0x200004A, %rax          # 74 | 0x2000000
    syscall
    jc 1f
    xor %rax, %rax
    ret
1:
    neg %rax
    ret

# ------------------------------------------------------------
# _ls_plat_madvise_raw(addr, len, advice)
# ------------------------------------------------------------
    .globl _ls_plat_madvise_raw
    .p2align 4
_ls_plat_madvise_raw:
    mov $0x200004B, %rax          # 75 | 0x2000000
    syscall
    jc 1f
    xor %rax, %rax
    ret
1:
    neg %rax
    ret
