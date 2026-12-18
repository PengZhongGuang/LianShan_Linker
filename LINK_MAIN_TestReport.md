# LINK_MAIN_TestReport

- 工程：/Users/zihua/Desktop/LianShan_Linker
- 时间：2026-12-18 10:32:52
- 结论：**第一步（C 版编译） 失败**

## 详情
```
/tmp/link_main_rrsvBy/c/ld_main.ls:681:37: 错误：第 2 个参数不能传字符串：sym_synth_ctor_bounds 需要 ls_bit64
        sym_synth_ctor_bounds:syms,bptr:"__ls_ctor_begin",blen:15,eptr:"__ls_ctor_end",elen:13;
                                        ^
/tmp/link_main_rrsvBy/c/ld_main.ls:681:68: 错误：第 4 个参数不能传字符串：sym_synth_ctor_bounds 需要 ls_bit64
        sym_synth_ctor_bounds:syms,bptr:"__ls_ctor_begin",blen:15,eptr:"__ls_ctor_end",elen:13;
                                                                       ^
```
