# libs/ —— 链接器自有库与编译产物

本目录是链接器工程**自己的**库和编译产物，**不依赖、不修改** GCC 的 runtime（第一铁律）。

## 文件

| 文件 | 说明 |
|---|---|
| `libls_baselib.lslib` | 连山基础库（动态库 MH_DYLIB） |
| `libls_platform.lslib` | 连山平台库（动态库 MH_DYLIB） |
| `ls_platform.ls` | 平台门面（编译期 `import` 必需的 extern 契约，非产物） |
| `start_lslink.s` | ★ 自有启动入口源码（从栈读 argc/argv） |
| `start_lslink.o` | 上者编译产物，链接测试二进制时替代 GCC `runtime/start.o` |

## ★ start_lslink —— 为什么需要自有入口

链接器产出的二进制是 **LC_UNIXTHREAD 静态格式**（不经 dyld）。该模式下内核直接
跳入口，栈顶是标准 SysV 布局 `[argc][argv0]...[NULL][envp...]`。所以入口必须
**从栈**读 argc/argv（`movq (%rsp),%rdi; lea 8(%rsp),%rsi`）。

GCC 的 `runtime/start.s` 是按 **LC_MAIN 寄存器传参**写的（`_start` 直接用 %rdi/%rsi），
与 LC_UNIXTHREAD 不兼容 —— 用它链接出的二进制 argc=0、argv=0。**第一铁律：不碰
GCC start.s，用自己的 start_lslink。**

重新编译：
```
clang -c libs/start_lslink.s -o libs/start_lslink.o
```

## 库来源

两个 `.lslib` 来自连山工具链构建（QingHeTian_CC / 自举编译链）。更新时整体替换即可。
编译期还需门面 `ls_platform.ls`（import 用），置于本目录、构建时拷入源码目录。
