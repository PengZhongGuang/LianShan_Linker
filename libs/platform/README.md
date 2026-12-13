# LianShan_Platform —— 连山平台层

连山语言的平台抽象层。所有需要操作内存 / 系统调用的连山代码都 `import ls_platform;`。

## 目录

| 文件 | 说明 |
|------|------|
| `src/ls_platform.ls` | 手写门面，只有 `extern` 契约声明（57 个 `ls_plat_*`），无实现 |
| `src/ls_platform_x86_64_macos.ls` | 自动生成的 x86_64/macOS 实现（52 个 `open` 函数） |
| `src/platgen/*.s` | 汇编桥接（syscall / mmap / io / probe），C 侧系统调用的唯一入口 |
| `tests/check_contract.py` | 契约自检：门面声明 ↔ 实现的函数集合必须一一对应 |
| `tests/gen_probe.py` | 生成调用探针，验证门面声明的函数真能编译/链接/调用 |
| `tests/plat_bin_main.ls` | `make lib-check` 的验收入口 |
| `docs/LIB_USAGE.txt` | 库调用说明（同时内嵌进 `.lslib`） |
| `docs/连山平台.md` | 平台层设计文档 |

## 构建

```bash
make check        # 两个 .ls 编译 + 契约自检（默认）
make test         # check + 平台函数可调用性探针
make lib          # 产出动态库 libls_platform.lslib 到根目录（纯库，无 main）
make lib-check    # lib + 用调用方链接该 .lslib 验证可被调用（期望 exit=136）
make clean
```

## 动态库产物 `libls_platform.lslib`

这是**纯库**（无 `main` / 无 `_start`），导出 `_ls_plat_*` 裸名接口，可被 C 程序 / 连山程序 / 其他库链接调用。

### 后缀为什么是 `.lslib` 而不是 `.dylib`

连山库**刻意与 C 库区分**（连山语法与 C 不同，避免混链）。Mach-O 动态库靠文件头 `MH_DYLIB` 识别，**不依赖后缀名**，所以 `.lslib` 完全能当动态库用。

**代价**：`ld` 的 `-lxxx` 只会去找 `libxxx.dylib`，**找不到 `.lslib`**。所以链接必须给**显式路径**（把库完整路径写进命令行），不能用 `-l`。

### 调用方式

```bash
# C 程序（显式路径链接，不能用 -lls_platform）
clang caller.c ./libls_platform.lslib -Wl,-rpath,"." -o caller

# 连山程序（走编译器正常流程）
#   import ls_platform;  然后正常调用 ls_plat_* 接口
```

运行时靠 `install_name = @rpath/libls_platform.lslib`，确保 rpath 指向库所在目录。

### 库文件头部自带调用说明

调用方式**内嵌进 `.lslib` 文件本身**（用 `-sectcreate __TEXT __lsxinfo`），编译器 / 程序 / AI 检查文件属性时可直接读取：

```bash
otool -s __TEXT __lsxinfo libls_platform.lslib
```

源文本在 `docs/LIB_USAGE.txt`，链接时嵌入。

## 链接内部原理（为什么要别名桩）

平台 `.ls` 编出来的实现符号带**模块前缀** `_ls_platform_x86_64_macos_ls_plat_*`，而调用方（`import ls_platform` 的模块 / C 程序 / runtime）引用的是**裸名** `_ls_plat_*`。

`make lib` 现场生成 `plat_alias.s`：把每个裸名 `_ls_plat_*` 用 `jmp` 跳到对应的前缀符号，编成 `plat_alias.o` 一起链进库。

**不能链 `runtime/platform.o`**：它已含全部 `ls_plat_*`（会 52 个 duplicate symbol）；它的 `*syscallN_raw` 桥接和现场 `.s` 重复，故用 `-Wl,-U,_ls_plat_syscallN_raw` 让链接器跳过未定义。

## 连山新语法要点（本目录已全部迁移）

- **定义/声明头**：`open ls_bit64 名:(ls_bit64)首参, 次参:(ls_bit64)次参{...}`（无外层括号，零参仍 `名()`）
- **调用**：位置式 `f(a, b)`；单参纯变量 `f:p`，表达式 `f:(p+1)`，多参 `f:p, v:v`；纯数字/变量不加括号 `c:0`
- **调用结果不能直接接二元运算符** → 先落变量再运算
