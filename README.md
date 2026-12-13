# LianShan_Linker —— 连山链接器

用连山语言编写的 Mach-O 链接器：读取 `.o` 目标文件 → 合并符号 → 布局各节 →
应用重定位 → 写出可执行的 Mach-O（x86_64, LC_UNIXTHREAD 静态格式）。

## 目录

```
src/                链接器源码（连山 .ls）
  mo_format.ls        Mach-O 格式常量
  mo_reader.ls        读 .o（节 / 符号表 / 重定位）
  mo_symtab.ls        符号合并（本地符号按对象隔离、全局符号合并去重）
  mo_reloc.ls         重定位应用
  ld_layout.ls        输出节布局与地址分配
  mo_writer.ls        写 Mach-O（段 / 节 / 符号表 / load commands）
  ld_main.ls          链接器入口
  lslink.ls           主程序
tests/e2e/          端到端测试（自包含，自带测试源与脚本）
libs/               自有库与编译产物
```

## 自有库（libs/）

本工程的库和启动入口都是**自有**，不依赖、不修改任何外部工具链的运行时。

| 文件 | 说明 |
|---|---|
| `libls_baselib.lslib` | 连山基础库（动态库 MH_DYLIB） |
| `libls_platform.lslib` | 连山平台库（动态库 MH_DYLIB） |
| `ls_platform.ls` | 平台门面（编译期 `import` 必需的 extern 契约，非产物） |
| `runtime/*.o` | 自有 runtime 库快照（arena/print/string/platform/file/args/mem/process/syscall/ctors） |
| `start_lslink.s` | 产物二进制入口（LC_UNIXTHREAD，从栈读 argc/argv） |
| `start_host.s` | 宿主 lslink_bin 入口（LC_MAIN，寄存器读 argc/argv） |

### 两个启动入口的区别

- **`start_lslink.s`**：链接器**产出**的二进制是 LC_UNIXTHREAD 静态格式（不经 dyld），
  内核直接跳入口，栈顶是 SysV 布局 `[argc][argv0]...[NULL][envp...]`。所以入口
  **从栈**读参数（`movq (%rsp),%rdi; lea 8(%rsp),%rsi`）再传 `main`。
- **`start_host.s`**：宿主 `lslink_bin` 本体用 clang 链接（LC_MAIN），dyld 已按 ABI 把
  `%rdi/%rsi/%rdx` 设好，入口直接 `call _main`。

重新编译入口：
```
clang -c libs/start_lslink.s -o start_lslink.o
clang -c libs/start_host.s   -o start_host.o
```

### 库来源

两个 `.lslib` 与 `runtime/*.o` 均为连山工具链的编译产物快照，置于本目录即成为工程
自有库，构建时不再引用任何外部路径。更新时整体替换即可。编译期还需门面
`ls_platform.ls`（import 用），置于 `libs/`，构建时拷入源码目录。

## 测试

```
bash tests/e2e/run_e2e.sh
```

脚本自包含：现场编译链接器本体、现场编译自有启动入口、编译测试对象、再链接成
可执行并比对输出。当前用例：

| 用例 | 验证点 | 期望 |
|---|---|---|
| single | 单对象链接运行 | `hello from lslink` |
| multi | 多对象跨模块调用 | `A says:  B main` |
| gvar | 数据段 / bss 引用 | `tab0=100 tab3=400` |
| argv | 命令行参数传递 | `argc=3` |
