#!/bin/bash
# LianShan_Linker 自举测试（bootstrap / fixpoint）
#
# 含义：用链接器自己链接自己，验证 N 层收敛（fixpoint）。
#   L0: clang 原生链出 LSL0（基准，LC_MAIN + start_host）
#   L1: LSL0 链接 lslink.o + start_lslink.o + 两.a  → LSL1（LC_UNIXTHREAD 裸启动）
#   L2: LSL1 链接同上 → LSL2
#   L3: LSL2 链接同上 → LSL3
# 通过条件：
#   1) LSL1 == LSL2 == LSL3 逐字节一致（sha256 相同）= 链接器自举收敛
#   2) 各层能链 hello.o 产出可运行二进制，产物逐字节一致
#
# ★ 入口格式：LSL 产出是 LC_UNIXTHREAD（裸启动），参数在栈上 → 自举链必须用
#   start_lslink.o（从栈读 argc/argv），不能用 start_host.o（那假设 dyld 设好寄存器）。
#
# 用法：bash run_bootstrap.sh
set -u

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
CC=$ROOT/main_ls_bin4
BASE_A=$ROOT/libls_baselib.a
PLAT_A=$ROOT/libls_platform.a
WORK=$(mktemp -d /tmp/lslink_boot.XXXXXX)

cd "$HERE" || exit 1

# 启动入口
clang -c "$ROOT/libs/start_host.s"    -o "$WORK/start_host.o"    2>/dev/null || { echo "编 start_host.s 失败"; exit 1; }
clang -c "$ROOT/libs/start_lslink.s"  -o "$WORK/start_lslink.o"  2>/dev/null || { echo "编 start_lslink.s 失败"; exit 1; }

# 1. 铺平 src + 门面，编 lslink.o
for m in mo_format mo_reader mo_symtab mo_dylib mo_reloc ld_layout mo_writer ld_main ld_api lslink; do
  cp "$ROOT/src/$m.ls" "$WORK/$m.ls"
done
cp "$ROOT/libs/ls_platform.ls" "$WORK/ls_platform.ls"
"$CC" "$WORK/lslink.ls" --module-dir "$WORK" -S -o "$WORK/lslink.s" 2>"$WORK/lslink.err" \
  || { echo "编 lslink 失败"; cat "$WORK/lslink.err"; exit 1; }
clang -c "$WORK/lslink.s" -o "$WORK/lslink.o" 2>/dev/null || { echo "汇编 lslink 失败"; exit 1; }

# 2. L0: clang 原生链（LC_MAIN + start_host）
WEAK="-Wl,-U,_ls_plat_syscall0_raw -Wl,-U,_ls_plat_syscall1_raw -Wl,-U,_ls_plat_syscall2_raw -Wl,-U,_ls_plat_syscall3_raw -Wl,-U,_ls_plat_syscall4_raw -Wl,-U,_ls_plat_syscall5_raw -Wl,-U,_ls_plat_syscall6_raw"
clang -o "$WORK/LSL0" -nostartfiles -Wl,-e,_start -Wl,-stack_size,0x1000000 \
  -Wl,-ld_classic -Wl,-arch,x86_64 -Wl,-platform_version,macos,13.0,13.0 \
  "$WORK/start_host.o" "$WORK/lslink.o" "$BASE_A" "$PLAT_A" $WEAK 2>/dev/null \
  || { echo "L0 构建失败"; exit 1; }

# 3. 自举层：用上一层链接 lslink.o + start_lslink.o（LC_UNIXTHREAD 裸启动）
boot_link() {   # $1=上一层LSL $2=输出
  "$1" "$WORK/lslink.o" "$WORK/start_lslink.o" "$BASE_A" "$PLAT_A" -o "$2" 2>"$2.err"
}

echo "=== 自举链 ==="
boot_link "$WORK/LSL0" "$WORK/LSL1" || { echo "L1 链接失败"; cat "$WORK/LSL1.err"; exit 1; }
boot_link "$WORK/LSL1" "$WORK/LSL2" || { echo "L2 链接失败"; cat "$WORK/LSL2.err"; exit 1; }
boot_link "$WORK/LSL2" "$WORK/LSL3" || { echo "L3 链接失败"; cat "$WORK/LSL3.err"; exit 1; }

# 4. 验收：三层 LSL 逐字节一致
fail=0
S1=$(shasum -a 256 "$WORK/LSL1" | awk '{print $1}')
S2=$(shasum -a 256 "$WORK/LSL2" | awk '{print $1}')
S3=$(shasum -a 256 "$WORK/LSL3" | awk '{print $1}')
echo "LSL1 sha: $S1 ($(stat -f%z "$WORK/LSL1") B)"
echo "LSL2 sha: $S2 ($(stat -f%z "$WORK/LSL2") B)"
echo "LSL3 sha: $S3 ($(stat -f%z "$WORK/LSL3") B)"
if [ "$S1" = "$S2" ] && [ "$S2" = "$S3" ]; then
  echo "PASS fixpoint: LSL1 == LSL2 == LSL3 逐字节一致 ✅"
else
  echo "FAIL fixpoint: 三层未收敛"; fail=$((fail+1))
fi

# 5. 功能验证：各层链 hello.o，产物一致且可运行
for t in hello mod_a mod_b gvar; do
  cp "$HERE/$t.ls" "$WORK/$t.ls"; cp "$ROOT/libs/ls_platform.ls" "$HERE/ls_platform.ls" 2>/dev/null
done
cp "$ROOT/libs/ls_platform.ls" "$HERE/ls_platform.ls" 2>/dev/null
for t in hello mod_a mod_b gvar; do
  "$CC" "$HERE/$t.ls" -S -o "$WORK/$t.s" 2>/dev/null
  clang -c "$WORK/$t.s" -o "$WORK/$t.o" 2>/dev/null
done
rm -f "$HERE/ls_platform.ls"

# 各层链 hello，比产物
boot_prog() {  # $1=LSL $2=out
  "$1" "$WORK/hello.o" "$WORK/start_lslink.o" "$BASE_A" "$PLAT_A" -o "$2" 2>/dev/null
}
boot_prog "$WORK/LSL1" "$WORK/h1"
boot_prog "$WORK/LSL2" "$WORK/h2"
boot_prog "$WORK/LSL3" "$WORK/h3"
H1=$(shasum -a 256 "$WORK/h1" 2>/dev/null | awk '{print $1}')
H2=$(shasum -a 256 "$WORK/h2" 2>/dev/null | awk '{print $1}')
H3=$(shasum -a 256 "$WORK/h3" 2>/dev/null | awk '{print $1}')
OUT1=$("$WORK/h1" 2>&1)
if [ "$H1" = "$H2" ] && [ "$H2" = "$H3" ] && [ "$OUT1" = "hello from lslink" ]; then
  echo "PASS 功能: 三层链 hello 产物一致，运行 [$OUT1] ✅"
else
  echo "FAIL 功能: 产物不一致或运行异常 (h1=[$OUT1])"; fail=$((fail+1))
fi

echo "===== bootstrap: $([ $fail -eq 0 ] && echo 全绿 || echo "$fail 项失败") ====="
[ $fail -eq 0 ]
