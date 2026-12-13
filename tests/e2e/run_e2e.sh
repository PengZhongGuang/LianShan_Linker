#!/bin/bash
# LianShan_Linker 端到端测试
# 用 main_ls_bin4 编 lslink + 测试对象，再用 lslink 链接成可执行，运行对比期望输出。
#
# 依赖：
#   ../main_ls_bin4                    连山语法编译器
#   ../libs/libls_platform.lslib       平台库
#   ../libs/libls_baselib.lslib        基础库
#   ../../LianShan_GCC/runtime/*.o     GCC runtime（start/arena/print/...）
#   ./ls_platform.ls                   平台门面（编译期契约）
#
# 用法：bash run_e2e.sh
set -u

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
G=/Users/zihua/Desktop/LianShan_GCC
CC=$ROOT/main_ls_bin4
LIBS="$ROOT/libs/libls_baselib.lslib $ROOT/libs/libls_platform.lslib"
RT=( $G/runtime/start.o $G/runtime/ctors_begin.o $G/runtime/print.o $G/runtime/string.o \
     $G/runtime/arena.o $G/runtime/platform.o $G/runtime/file.o $G/runtime/args.o \
     $G/runtime/mem.o $G/runtime/process.o $G/runtime/syscall.o $G/runtime/ctors_end.o )

WORK=$(mktemp -d /tmp/lslink_e2e.XXXXXX)
cd "$HERE" || exit 1

# 编译辅助：.ls -> .o（-S 出汇编，clang 汇编）
comp() {
  local src="$1" obj="$2"
  "$CC" "$src" -S -o "$WORK/$(basename "$src" .ls).s" 2>/dev/null
  clang -c "$WORK/$(basename "$src" .ls).s" -o "$obj" 2>/dev/null
}

# 1. 编 lslink 本体（需要门面在 cwd）
cp "$ROOT/libs/ls_platform.ls" "$HERE/ls_platform.ls" 2>/dev/null
for m in mo_format mo_reader mo_symtab mo_reloc ld_layout mo_writer ld_main ld_api lslink; do
  cp "$ROOT/src/$m.ls" "$HERE/$m.ls"
done
comp "$HERE/lslink.ls" "$WORK/lslink.o" || { echo "编译 lslink 失败"; exit 1; }
clang -o "$WORK/lslink_bin" -nostartfiles -Wl,-e,_start -Wl,-stack_size,0x1000000 \
  -Wl,-ld_classic -Wl,-arch,x86_64 -Wl,-platform_version,macos,13.0,13.0 \
  $G/runtime/ctors_begin.o "$WORK/lslink.o" $G/runtime/start.o $G/runtime/arena.o \
  $G/runtime/ctors_end.o $LIBS -Wl,-rpath,"$ROOT/libs" 2>/dev/null \
  || { echo "链接 lslink 失败"; exit 1; }

# 清理拷入的中间 .ls（保持 tests/e2e 干净）—— 但 ls_platform.ls 门面要留到最后（gvar 也 import）
rm -f "$HERE"/{mo_format,mo_reader,mo_symtab,mo_reloc,ld_layout,mo_writer,ld_main,ld_api,lslink}.ls

# 2. 编测试对象
for t in hello mod_a mod_b gvar; do
  comp "$HERE/$t.ls" "$WORK/$t.o" || { echo "编译 $t 失败"; exit 1; }
done

pass=0; fail=0
run_case() {
  local name="$1" expect="$2"; shift 2
  local objs=()
  for o in "$@"; do objs+=("$WORK/$o.o"); done
  "$WORK/lslink_bin" "${objs[@]}" "${RT[@]}" -o "$WORK/${name}_bin" 2>"$WORK/${name}.err"
  local rc=$?
  if [ $rc -ne 0 ]; then
    echo "FAIL $name: lslink rc=$rc"; cat "$WORK/${name}.err"; fail=$((fail+1)); return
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

rm -f "$HERE/ls_platform.ls"
echo "===== $pass pass / $fail fail ====="
[ $fail -eq 0 ]
