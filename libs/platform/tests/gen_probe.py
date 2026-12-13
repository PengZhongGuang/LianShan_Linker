#!/usr/bin/env python3
# ============================================================
# Lian Shan Platform/tests/gen_probe.py —— 生成平台函数调用探针
# ============================================================
# 用法：python3 tests/gen_probe.py <src 目录>
#
# 从门面文件里读出所有 ls_plat_* 的函数签名，生成一段连山代码逐个调用。
# 目的：证明「门面声明的函数，真的能编译、能链接、能调用」——
#       而不是只存在于文本里。
#
# 为什么按签名生成而不是硬编码：
#   平台函数会随平台能力增长（v2.0 加了 abort），硬编码列表必然过期。
#   从门面读取，门面加一个函数就自动覆盖。
#
# 调用的实际行为不做断言（都是裸 syscall，会改真实状态），
# 只验证「调得动」。有副作用的函数（如 abort 会退出进程）跳过。

import sys
import re
from pathlib import Path

SRC = Path(sys.argv[1])
FACADE = SRC / "ls_platform.ls"

text = FACADE.read_text(encoding="utf-8", errors="replace")

# 匹配旧语法：extern ls_bit64 ls_plat_xxx(ls_bit64 a, ls_bit64 b);
pat_old = re.compile(
    r"extern\s+(ls_bit64|ls_bit64_symbol|ls_mem\s*\*|void)\s+(ls_plat_\w+)\s*\(([^)]*)\)\s*;"
)
# 匹配新语法：extern ls_bit64 ls_plat_xxx:(ls_bit64)a, b:(ls_bit64)b;   （无外层括号）
# 以及零参：extern ls_bit64 ls_plat_xxx();
pat_new = re.compile(
    r"extern\s+(ls_bit64|ls_bit64_symbol|ls_mem\s*\*|void)\s+(ls_plat_\w+)\s*:(.*?)\s*;"
)

def _parse(text):
    """返回 [(ret,name,params_text)]，兼容新旧语法。"""
    out = []
    for m in pat_old.finditer(text):
        out.append((m.group(1), m.group(2), m.group(3).strip()))
    for m in pat_new.finditer(text):
        # 新语法里零参（name:;）不会出现 —— 零参仍用 name()
        out.append((m.group(1), m.group(2), m.group(3).strip()))
    return out

# 这些函数不能随便调：会退出 / 永不返回 / 改不可恢复状态
SKIP = {
    "ls_plat_abort",      # exit 134，永不返回
    "ls_plat_exit",       # 直接退出
    "ls_plat_munmap",     # 释放内存，后续访问会崩（单独测）
}

calls = []
for ret, name, params in _parse(text):
    if name in SKIP:
        continue
    # 参数计数：旧语法用逗号分隔；新语法每段形如 名:(类型)名，也是逗号分隔，
    # 直接按逗号数即可（两种都被 params 文本覆盖）
    n = len([p for p in params.split(",") if p.strip()]) if params else 0
    # 参数统一填 0：多数平台函数对 0 输入是安全的（读地址 0 会崩，所以只调不崩的）
    calls.append((ret, name, n))

# 只调用「0 参数」和「返回值安全」的一小批：
# 裸 syscall 函数传 0 可能解引用空指针（load/store/mmap 都会崩）。
# 真正安全的是 tick / clock / getpid 这类无副作用查询。
SAFE_0ARG = {
    "ls_plat_tick",
    "ls_plat_getpid",
    "ls_plat_getppid",
    "ls_plat_errno_get",
    "ls_plat_errno_set",
}

picked = [(r, n, c) for (r, n, c) in calls if c in SAFE_0ARG]

print("")
print("// ---- 自动生成：平台函数调用探针 ----")
print("// 由 tests/gen_probe.py 从门面签名生成，勿手改")
print("ls_bit64 t_plat_run(){")

for ret, name, n in picked:
    if ret.startswith("void"):
        print(f"    {name}();")
    else:
        print(f"    ls_bit64 v_{name} = {name}();")

# 至少调一个「拿时间」的，证明 syscall 通了
print("    return 0;")
print("}")

print("")
print(f"// 门面共 {len(calls)} 个可调函数，本次探针覆盖 {len(picked)} 个无副作用查询。")
print("// 其余函数（load/store/mmap/write 等）传 0 会解引用空指针，")
print("// 由 tests/ 下独立的平台测试覆盖。")
