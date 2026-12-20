# LINK_MAIN_TestReport

- 工程：/Users/zihua/Desktop/LianShan_Linker
- 时间：2026-12-20 09:20
- 上一轮：2026-12-19 12:26（重名问题指纹）
- 结论：**全部通过（第一步 → 第六步）**

## 结果

| 步骤 | 结果 |
|------|------|
| 1 C 版编译（GCC_ls_bin） | ✅ |
| 2 自举版编译（main_ls_bin4） | ✅ |
| 3 C 版/自举版导出符号集合对比 | ✅ 一致 |
| 4 主文件测试（e2e + bootstrap + .lslib + LSL 可运行） | ✅ |
| 5 git 提交（36f31fe） | ✅ |
| 6 复制到 9 个兄弟工程 | ✅ |

## 本轮变更（2026-12-20）

**位置参数 `.lslib` 被当 `.o` 读 → 运行 SIGBUS(138) 修复**

- 根因：`ld_parse_body` 只看「不是 `-` 开头」就把参数塞进 `inputs[]` → 一律 `mo_read_obj`。
  位置上给 `.lslib` 时：`.lslib` 被当普通 `.o` 排进 `__text`，丢 `__stubs`/`__got`/`__LSLIB` 镜像，
  `call __stubs` 重定位到错位地址（落指令中间）→ 跑起来崩。
- 修法：`src/ld_main.ls`
  - 新增 `ld_ends_lslib(arg, alen)` — 判路径后缀 `.lslib`
  - `ld_parse_body` 非 flag 分支：`is_lslib==1` → 写 `libs[]` + `lib_kinds=1`（走 `mo_dylib_merge`
    + `__LSLIB` 整块镜像），不再进 obj 池
- 测试证据：
  - `LSL hello.o start.o libls_baselib.lslib libls_platform.lslib -o p1` → `hello from lslink` rc=0
    （`__LSLIB` 段 0x34000）
  - 回归：`-L -l`（.a 目录 / 只 .lslib 目录）、位置 `.a`、混合 `.a`+`.lslib`、反序 → 全 rc=0
  - run_e2e.sh 4 pass / 0 fail；run_bootstrap.sh LSL1==LSL2==LSL3 逐字节一致

## 上一轮变更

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
