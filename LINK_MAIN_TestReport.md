# LINK_MAIN_TestReport

- 工程：/Users/zihua/Desktop/LianShan_Linker
- 时间：2026-12-18 09:50:46
- 结论：**第一步（C 版编译） 失败**

## 详情
```
                                                ^
/tmp/link_main_TBhYQq/c/ld_main.ls:481:45: 错误：第 1 个参数类型不匹配：需要 ls_bit64，传入 LdOptions*
            ls_bit64 lkb = ls_plat_loadu64:(opt + LD_OFF_LIBKINDS);
                                                ^
/tmp/link_main_TBhYQq/c/ld_main.ls:505:46: 错误：指针不能参与运算（LdOptions* 是地址，值 是值）。要读写指向的内容请解引用 *p，要偏移请用下标 p[i]
            ls_bit64 dlkb = ls_plat_loadu64:(opt + LD_OFF_LIBKINDS);
                                                 ^
/tmp/link_main_TBhYQq/c/ld_main.ls:505:46: 错误：第 1 个参数类型不匹配：需要 ls_bit64，传入 LdOptions*
            ls_bit64 dlkb = ls_plat_loadu64:(opt + LD_OFF_LIBKINDS);
                                                 ^
```
