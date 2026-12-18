#!/bin/bash
# LianShan_Linker 端到端测试
# 用 main_ls_bin4 编 lslink + 测试对象，再用 lslink 链接成可执行，运行对比期望输出。
#
# ★ 新体系（静态库版，零 GCC runtime .o 依赖）：
#   编译器  main_ls_bin4                             连山语法编译器（自举版，干净符号名）
#   静态库  libls_baselib.a                         基础库（main_ls_bin4 编）
#   静态库  libls_platform.a                        平台库（main_ls_bin4 编）
#   入口    libs/start_host.s                       宿主 LSL 入口（LC_MAIN，寄存器读 argc/argv）
#   入口    libs/start_lslink.s                      产物二进制入口（LC_UNIXTHREAD，从栈读 argc/argv）
#   门面    libs/ls_platform.ls                     平台门面（编译期契约，import ls_platform 需要）
#
# 用法：bash run_e2e.sh
set -u

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
CC=$ROOT/main_ls_bin4
BASE_A=$ROOT/libls_baselib.a
PLAT_A=$ROOT/libls_platform.a
WORK=$(mktemp -d /tmp/lslink_e2e.XXXXXX)

# 启动入口（现场编译，*.o 不入库；第一铁律：不碰外部 start.s）
HOST_START=$WORK/start_host.o
OWN_START=$WORK/start_lslink.o
clang -c "$ROOT/libs/start_host.s" -o "$HOST_START" 2>/dev/null \
  || { echo "编译 start_host.s 失败"; exit 1; }
clang -c "$ROOT/libs/start_lslink.s" -o "$OWN_START" 2>/dev/null \
  || { echo "编译 start_lslink.s 失败"; exit 1; }

cd "$HERE" || exit 1

# 编译辅助：.ls -> .o（main_ls_bin4 -S 出汇编，clang 汇编）
comp() {
  local src="$1" obj="$2"
  "$CC" "$src" -S -o "$WORK/$(basename "$src" .ls).s" 2>/dev/null
  clang -c "$WORK/$(basename "$src" .ls).s" -o "$obj" 2>/dev/null
}

# 1. 编 lslink 本体（需要门面在 cwd + --module-dir 铺平 src）
for m in mo_format mo_reader mo_symtab mo_dylib mo_reloc ld_layout mo_writer ld_main ld_api lslink; do
  cp "$ROOT/src/$m.ls" "$WORK/$m.ls"
done
cp "$ROOT/libs/ls_platform.ls" "$WORK/ls_platform.ls"
"$CC" "$WORK/lslink.ls" --module-dir "$WORK" -S -o "$WORK/lslink.s" 2>"$WORK/lslink.err"
if [ ! -s "$WORK/lslink.s" ]; then echo "编译 lslink 失败"; cat "$WORK/lslink.err"; exit 1; fi
clang -c "$WORK/lslink.s" -o "$WORK/lslink.o" 2>/dev/null || { echo "汇编 lslink 失败"; exit 1; }
clang -o "$WORK/LSL" -nostartfiles -Wl,-e,_start -Wl,-stack_size,0x1000000 \
  -Wl,-ld_classic -Wl,-arch,x86_64 -Wl,-platform_version,macos,13.0,13.0 \
  $HOST_START "$WORK/lslink.o" "$BASE_A" "$PLAT_A" \
  -Wl,-U,_ls_plat_syscall0_raw -Wl,-U,_ls_plat_syscall1_raw \
  -Wl,-U,_ls_plat_syscall2_raw -Wl,-U,_ls_plat_syscall3_raw \
  -Wl,-U,_ls_plat_syscall4_raw -Wl,-U,_ls_plat_syscall5_raw \
  -Wl,-U,_ls_plat_syscall6_raw 2>/dev/null \
  || { echo "链接 LSL 失败"; exit 1; }

# 2. 编测试对象（gvar 等 import ls_platform，需门面在 cwd）
cp "$ROOT/libs/ls_platform.ls" "$HERE/ls_platform.ls" 2>/dev/null
for t in hello mod_a mod_b gvar argv; do
  comp "$HERE/$t.ls" "$WORK/$t.o" || { echo "编译 $t 失败"; rm -f "$HERE/ls_platform.ls"; exit 1; }
done
rm -f "$HERE/ls_platform.ls"

pass=0; fail=0

# LSL 链接单个用例：objs + 自有入口 + 两静态库 → 可执行
link_case() {
  local out="$1"; shift
  local objs=()
  for o in "$@"; do objs+=("$WORK/$o.o"); done
  "$WORK/LSL" "${objs[@]}" "$OWN_START" "$BASE_A" "$PLAT_A" -o "$out"
}

run_case() {
  local name="$1" expect="$2"; shift 2
  link_case "$WORK/${name}_bin" "$@" 2>"$WORK/${name}.err"
  local rc=$?
  if [ $rc -ne 0 ]; then
    echo "FAIL $name: LSL rc=$rc"; cat "$WORK/${name}.err"; fail=$((fail+1)); return
  fi
  local out; out=$("$WORK/${name}_bin" 2>&1)
  if [ "$out" = "$expect" ]; then
    echo "PASS $name: $out"; pass=$((pass+1))
  else
    echo "FAIL $name: got [$out] expect [$expect]"; fail=$((fail+1))
  fi
}

run_case single "hello from lslink" hello
run_case multi  "A says:  B main" mod_b mod_a
run_case gvar   "tab0=100 tab3=400" gvar

# argv 用例：带 2 个参数运行，验证自有 _start 从栈读到 argc=3
if link_case "$WORK/argv_bin" argv 2>"$WORK/argv.err"; then
  aout=$("$WORK/argv_bin" foo bar 2>&1)
  if [ "$aout" = "argc=3" ]; then
    echo "PASS argv: $aout"; pass=$((pass+1))
  else
    echo "FAIL argv: got [$aout] expect [argc=3]"; fail=$((fail+1))
  fi
else
  echo "FAIL argv: LSL 失败"; cat "$WORK/argv.err"; fail=$((fail+1))
fi

echo "===== $pass pass / $fail fail ====="
[ $fail -eq 0 ]
