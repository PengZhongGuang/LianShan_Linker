# runtime/ctors_begin.s —— 构造器段起点哨兵
# ★ 2026-11-23（module §1.2.9）
#   codegen 把 `open ls_void f(){}` 的地址写进 .section __DATA,__ls_ctor。
#   Mach-O 按**输入顺序**拼接同名段，所以本 .o 必须排在链接行最前，
#   下一条目用 ctors_end.o 收尾（必须排最后，紧贴主目标 .o 之后）。
    .section __DATA,__ls_ctor
    .p2align 3
    .globl __ls_ctor_begin
__ls_ctor_begin:
    .subsections_via_symbols
