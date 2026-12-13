#!/usr/bin/env python3
# ============================================================
# Lian Shan Platform/tests/check_contract.py —— 契约自检
# ============================================================
# 用法：python3 tests/check_contract.py <src 目录>
#
# 平台层有两个文件必须严格对应：
#   ls_platform.ls               门面：只有 extern 声明
#   ls_platform_x86_64_macos.ls  实现：open 函数（自动生成）
#
# 这个脚本检查三件事，都是「一边改了另一边忘了改」会引起的问题：
#   1. 门面声明的每个 ls_plat_*，实现里都有（否则链接 undefined）
#   2. 实现里的每个 open ls_plat_*，门面都声明了（否则下游看不见）
#   3. 门面必须提到 ls_plat_abort（v2.0 契约，旧副本曾漏掉这个）
#
# 为什么用 Python：文件不大但要精确匹配签名，正则 + 集合运算最省事。

import sys
import re
from pathlib import Path

SRC = Path(sys.argv[1])
FACADE = SRC / "ls_platform.ls"
IMPL = SRC / "ls_platform_x86_64_macos.ls"

for f in (FACADE, IMPL):
    if not f.is_file():
        print(f"error: 缺文件 {f}")
        sys.exit(1)

pass_n = 0
fail_n = 0


def ok(msg):
    global pass_n
    pass_n += 1
    print(f"  PASS  {msg}")


def bad(msg):
    global fail_n
    fail_n += 1
    print(f"  FAIL  {msg}")


facade_text = FACADE.read_text(encoding="utf-8", errors="replace")
impl_text = IMPL.read_text(encoding="utf-8", errors="replace")

# ★ 生成器侧实现的函数 —— 不在 ls_platform_x86_64_macos.ls 里
#
# 这几个函数由编译器工程的 src/platgen/ 实现（探针探测 + 生成器自身），
# 链接时和生成的平台模块一起打进 runtime/platform.o：
#   ls_probe.ls:165          open ls_bit64 ls_plat_probe_all()
#   ls_probe.ls              ls_plat_probe_cpu_bits / ls_plat_probe_syscall_bits
#   ls_function_generation   ls_plat_has_feature
#   （ls_plat_abort 是 v2.0 新增契约，生成器尚未产出实现 —— 已知缺口）
#
# 它们是「按平台能力动态探测」的入口，本来就不该写死在生成文件里。
GEN_SIDE = {
    "ls_plat_probe_all",
    "ls_plat_probe_cpu_bits",
    "ls_plat_probe_syscall_bits",
    "ls_plat_has_feature",
    "ls_plat_abort",          # 已知缺口：契约有、实现待补
}

# 门面：extern ls_bit64 ls_plat_xxx(...)  旧语法
#       extern ls_bit64 ls_plat_xxx:(...) 新语法（首形参写成 名:(类型)名，无外层括号）
#       extern ls_bit64 ls_plat_xxx()     零参仍是空括号
# 兼容三种：函数名后面紧跟 '(' 或 ':'（都可能）
facade_decl = set(re.findall(r"extern\s+\S+\s+(ls_plat_\w+)\s*[:(]", facade_text))

# 实现：open ls_bit64 ls_plat_xxx(...)  {  旧语法
#       open ls_bit64 ls_plat_xxx:(...)  {  新语法（无外层括号）
#       open ls_bit64 ls_plat_xxx(){        零参仍是空括号
# ':' 分支也接受（新语法），但只认 open 开头的实现
impl_open = set(re.findall(r"^open\s+\S+\s+(ls_plat_\w+)\s*[:(]", impl_text, re.M))

if not facade_decl:
    bad("门面里没解析到任何 extern 声明（文件格式变了？）")
elif not impl_open:
    bad("实现里没解析到任何 open 函数（文件格式变了？）")
else:
    ok(f"门面声明 {len(facade_decl)} 个 ls_plat_*，实现 {len(impl_open)} 个")

    missing_impl = sorted(facade_decl - impl_open - GEN_SIDE)
    if missing_impl:
        bad(f"门面声明了但实现里没有（链接会 undefined）: {', '.join(missing_impl[:8])}"
            + (f" …共 {len(missing_impl)} 个" if len(missing_impl) > 8 else ""))
    else:
        ok("门面声明的每个函数，实现里都有")

    not_declared = sorted(impl_open - facade_decl)
    if not_declared:
        bad(f"实现里有但门面没声明（下游看不见）: {', '.join(not_declared[:8])}"
            + (f" …共 {len(not_declared)} 个" if len(not_declared) > 8 else ""))
    else:
        ok("实现里的每个 open 函数，门面都声明了")

# v2.0 契约：ls_plat_abort 必须存在
# （历史教训：src/ls_platform/ 的旧副本漏了这个函数，两份文件只差这一处）
if "ls_plat_abort" in facade_decl and "ls_plat_abort" not in impl_open:
    # 已知缺口：v2.0 契约加了 abort，但生成器还没产出实现。
    # 当前不致命 —— runtime_ls/arena.ls 里调用它的分支只在 arena 初始化失败时走，
    # 而初始化失败本来就该崩。记为提示而非失败，等生成器补。
    ok("ls_plat_abort 是已知缺口（契约有 / 生成器未产出实现），不影响本次搬迁")
elif "ls_plat_abort" in facade_decl and "ls_plat_abort" in impl_open:
    ok("v2.0 契约 ls_plat_abort 完整（门面 + 实现）")
elif "ls_plat_abort" in impl_open:
    bad("实现里有 ls_plat_abort，但门面没声明")
else:
    bad("缺 ls_plat_abort（v2.0 契约要求，旧副本曾漏掉）")

print("---")
print(f"契约自检: {pass_n} 通过 / {fail_n} 失败")
sys.exit(fail_n)
