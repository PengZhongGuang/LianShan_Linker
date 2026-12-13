# src/memory_ls/mem_slot_x86_64_macos.s
#
# 连山内存层 —— 三层 Arena 状态静态存储（仅 x86_64 macOS）
#
# ============================================================
# 为什么这一小段必须是汇编
# ============================================================
#   连山没有「模块级可变变量」，Arena 的 first/base/current/end/... 只能
#   落在静态数据区。本文件只提供**一个取址函数**：
#       _ms_slot_base(layer) -> 该层状态块首地址
#   其余全部逻辑（分配 / 扩容 / realloc / dump）在 .ls 里，可自举。
#
#   这是「.s 只放状态、.ls 放逻辑」的分工，与 runtime/arena_state.s 同思路。
#
# ============================================================
# 字段布局 —— 必须与 src/memory_ls/mem_slot.ls 偏移表逐字段一致
# ============================================================
#    0 first / 8 base / 16 current / 24 end / 32 chunk_size
#   40 n_alloc / 48 n_bytes / 56 layer / 64 type
#   每层 72 字节（补齐到 16 的倍数 -> 80，避免相邻层共享缓存行）
#
# ============================================================
# 限制
# ============================================================
#   - layer 越界（<0 或 >2）一律钳到 0，不崩溃
#   - 状态初值全 0，未初始化的层 ms_type == 0 会被 init 识别为「未初始化」，
#     故 init 用 base==0 判断，见 arena.ls

    .data
    .align 16
_ms_slots:
    .zero 240          # 3 层 × 80 字节

    .text

# ------------------------------------------------------------
# _ms_slot_base(layer)
#   rdi = layer (0/1/2)
#   返回该层状态块地址
# ------------------------------------------------------------
    .globl _ms_slot_base
_ms_slot_base:
    mov %rdi, %rax
    # 越界钳到 0
    test %rax, %rax
    jns 1f
    xor %rax, %rax
1:
    mov $2, %rcx
    cmp %rcx, %rax
    jle 2f
    xor %rax, %rax
2:
    # offset = layer * 80
    imul $80, %rax, %rax
    lea _ms_slots(%rip), %rcx
    add %rcx, %rax
    ret

# ------------------------------------------------------------
# _ms_layer_bytes() -> 单层状态块字节数（供 .ls 侧断言用）
# ------------------------------------------------------------
    .globl _ms_layer_bytes
_ms_layer_bytes:
    mov $80, %rax
    ret

# ------------------------------------------------------------
# _md_charbuf() -> 8 字节静态字符缓冲（mem_dump 单字符输出用）
#   不占 arena，arena 损坏时 dump 仍可工作
# ------------------------------------------------------------
    .data
    .align 8
.L_md_charbuf:
    .zero 8

    .text
    .globl _md_charbuf
_md_charbuf:
    lea .L_md_charbuf(%rip), %rax
    ret
