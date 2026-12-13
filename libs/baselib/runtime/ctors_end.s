# runtime/ctors_end.s —— 构造器段终点哨兵（必须排在链接行最后）
    .section __DATA,__ls_ctor
    .p2align 3
    .globl __ls_ctor_end
__ls_ctor_end:
    .subsections_via_symbols
