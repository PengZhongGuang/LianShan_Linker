# LINK_MAIN_TestReport

- 工程：/Users/zihua/Desktop/LianShan_Linker
- 时间：2026-12-19 12:26:24
- 结论：**全部通过（第一步 → 第六步）**

## 结果

| 步骤 | 结果 |
|------|------|
| 1 C 版编译（GCC_ls_bin） | ✅ |
| 2 自举版编译（main_ls_bin4） | ✅ |
| 3 C 版/自举版导出符号集合对比 | ✅ 一致 |
| 4 主文件测试（e2e + bootstrap + .lslib + LSL 可运行） | ✅ |
| 5 git 提交（9d94027） | ✅ |
| 6 复制到 9 个兄弟工程 | ✅ |

## 本轮变更

- 重名问题（函数体指纹）：
  - mo_format.ls: 新增 SEC_FINGER = 8（__TEXT,__lsfinger，只读不输出）
  - mo_reader.ls: 记录 __lsfinger 段偏移/大小（ls_fp / ls_fp_size），不进节表
  - mo_symtab.ls: 新增 FpSoA / fp_load_obj / fp_check_syms，同名全局定义按 __lsfinger 指纹比对（同体放行、异体报「同名不同体」）；去掉 sym_merge_all 里的同名全局定义 skip
  - ld_main.ls: 符号合并后调用 fp_check_syms，失败返回 1
- 测试证据：
  - 不同体撞名 k1.o + k1b.o → rc=1，lsld: 同名不同体: k1_kdup
  - 同体重复（import 场景）fp_m1.o + fp_m2.o → 链接成功，程序输出正确
  - run_e2e.sh: 4 pass / 0 fail；run_bootstrap.sh: 全绿（LSL1==LSL2==LSL3）

## 遗留

- 本轮临时测试目录 tests/e2e_dup/ 已删除（未入库）
