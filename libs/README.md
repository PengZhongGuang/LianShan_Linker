# libs —— 链接器依赖的已编译库（仅二进制，不放源码）

源码在各自主工程维护，本目录只同步编译产物，避免源码分叉难同步。

| 文件 | 来源 | 说明 |
|------|------|------|
| `libls_platform.lslib` | LianShan_Platform | 平台层实现（ls_plat_*） |
| `libls_baselib.lslib` | LianShan_BaseLibrary | 基础库 |
| `ls_platform.ls` | LianShan_Platform/src | 平台层门面（编译期 import 需要，手写契约） |
| `runtime/*.o` | LianShan_GCC/runtime | 运行时基线（start/syscall/print/string/file/args/mem/process/arena/platform） |

**更新方法：** 从各主工程重新拷贝覆盖，`.ls` 门面同样覆盖后重新转新语法（零参 extern 需 `f:()`）。
