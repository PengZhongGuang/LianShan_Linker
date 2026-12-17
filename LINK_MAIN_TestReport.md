# LINK_MAIN_TestReport

- 工程：/Users/zihua/Desktop/LianShan_Linker
- 时间：2026-12-17 17:53:19
- 结论：**第三步（C 版 / 自举版不一致） 失败**

## 详情
```
== 3.1 导出 T 符号对比（nm）==
ls_link_C.a     : 93 个
ls_link.a       : 93 个
ls_link_C.lslib : 407 个
ls_link.lslib   : 408 个

-- .a 符号差异（< C 独有 / > 自举独有） --
-- .lslib 符号差异（< C 独有 / > 自举独有） --
236a237
  > 自举独有: _main

== 3.2 关键符号探针（两边都在）==
  _main                        C.a=Y S.a=Y C.lslib=N S.lslib=Y
  _ld_main_lsld_main           C.a=Y S.a=Y C.lslib=Y S.lslib=Y
  _ld_layout_ld_build          C.a=Y S.a=Y C.lslib=Y S.lslib=Y
  _mo_reader_mo_read_obj       C.a=Y S.a=Y C.lslib=Y S.lslib=Y

== 3.3 文件 sha256（.a 经 libtool 不可复现，只做参考）==
182c8bc97542d0d0a59c4bd86fa8e6cd3330f2778055431a6ef2d2a67f9a8c3c  /Users/zihua/Desktop/LianShan_Linker/ls_link_C.a
2cadce0f9aa2882b57f011efc25b21bd8863a487ef804599a58002788c80cb8e  /Users/zihua/Desktop/LianShan_Linker/ls_link.a
907402b93534a01c1d237b33be18eaf565f72fa3abff79ba61f238f4a2ce1418  /Users/zihua/Desktop/LianShan_Linker/ls_link_C.lslib
8cd72c8c30c36e20916d725175b4c22fb65c196a0d6f1cb3d41f7f4a508c731d  /Users/zihua/Desktop/LianShan_Linker/ls_link.lslib
17d09e7d02050406ec6eb80861273113d5a755c8820c5e295f7c2ca41e904b4b  /Users/zihua/Desktop/LianShan_Linker/LSL_C
7f28e2923bfeacb3e3b2a673e4f92470f7934baba5b6005c85ca2279513b78d5  /Users/zihua/Desktop/LianShan_Linker/LSL

== 结论 ==
C 版 / 自举版导出的 T 符号集合不一致，停止（不进入第四步）。
```
