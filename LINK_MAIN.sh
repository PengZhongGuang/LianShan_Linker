#!/bin/bash
# ============================================================
# LianShan_Linker / LINK_MAIN.sh
#
#   第一步：GCC_ls_bin 编译链接器 → ls_link_C.a / ls_link_C.lslib / LSL_C
#   第二步：main_ls_bin4 编译链接器 → ls_link.a / ls_link.lslib / LSL
#   第三步：对比 C 版 / 自举版两套文件是否一致
#           一致 → 第四步；不一致 → 写 LINK_MAIN_TestReport.md 并停
#   第四步：测试 ls_link.a / ls_link.lslib / LSL（主文件）
#           通过 → 第五步；失败 → 写 LINK_MAIN_TestReport.md 并停
#   第五步：提交 git
#   第六步：把 ls_link.a / ls_link.lslib / LSL 复制到 9 个兄弟工程
#
#   用法：bash LINK_MAIN.sh
#   cd /Users/zihua/Desktop/LianShan_Linker && bash LINK_MAIN.sh
#   cd /Users/zihua/Desktop/LianShan_Linker && bash LINK_MAIN.sh --no-git
#
#   启动项目：链接器
#   链接器文件目录：`/Users/zihua/Desktop/LianShan_Linker/*.*`
#   本轮窗口对话全是本目录内容，后边的对话我就不在一一重复。
#   查看测试报告：`/Users/zihua/Desktop/LianShan_Linker/LINK_MAIN_TestReport.md`
#   根据报告修改bug，无论是否修改完成或碰到越界问题都要汇报给我。你不要测试和越界修改。
#

# ============================================================
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT" || exit 1

CC_C="$ROOT/GCC_ls_bin"          # C 版（根编译器）
CC_S="$ROOT/main_ls_bin4"        # 自举版
BASE_A="$ROOT/libls_baselib.a"
PLAT_A="$ROOT/libls_platform.a"
PLAT_LIB="$ROOT/libls_baselib.lslib"
FACADE="$ROOT/libs/ls_platform.ls"
HOST_S="$ROOT/libs/start_host.s"
OWN_S="$ROOT/libs/start_lslink.s"
REPORT="$ROOT/LINK_MAIN_TestReport.md"
WORK="$(mktemp -d /tmp/link_main_XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

DO_GIT=1
for a in "$@"; do
    case "$a" in
        --no-git) DO_GIT=0 ;;
        *) echo "未知参数: $a"; exit 2 ;;
    esac
done

STEP=0
say() { echo "[$STEP] $*"; }

write_report() {
    local title="$1"; shift
    {
        echo "# LINK_MAIN_TestReport"
        echo
        echo "- 工程：$ROOT"
        echo "- 时间：$(date '+%Y-%m-%d %H:%M:%S')"
        echo "- 结论：**$title**"
        echo
        echo "## 详情"
        echo '```'
        for ln in "$@"; do echo "$ln"; done
        echo '```'
    } > "$REPORT"
    say "报告已写入 $REPORT"
}

fail() {
    local step="$1"; shift
    say "❌ $step 失败"
    write_report "$step 失败" "$@"
    exit 1
}

# 9 个兄弟工程（第六步复制目标）
DEST_DIRS="/Users/zihua/Desktop/LianShan_Assembler
/Users/zihua/Desktop/LianShan_BaseLibrary
/Users/zihua/Desktop/LianShan_Platform
/Users/zihua/Desktop/LianShan_Scripts
/Users/zihua/Desktop/LianShan_SeeProgram
/Users/zihua/Desktop/LianShan_SysKernel
/Users/zihua/Desktop/LianShan_Toolchain
/Users/zihua/Desktop/LianShan_Compiler/lib
/Users/zihua/Desktop/LianShan_self_bootstrap"

# ------------------------------------------------------------
# 铺平源码 + 门面
# ------------------------------------------------------------
prep_moddir() {
    local dir="$1"
    mkdir -p "$dir"
    cp "$ROOT"/src/*.ls "$dir"/
    cp "$FACADE" "$dir"/ls_platform.ls
}

# LSL 链接参数（静态库 + 自有入口，第一铁律：零 GCC runtime .o）
LSL_LDFLAGS="-nostartfiles -Wl,-e,_start -Wl,-stack_size,0x1000000 \
-Wl,-ld_classic -Wl,-arch,x86_64 -Wl,-platform_version,macos,13.0,13.0"
PLAT_WEAK="-Wl,-U,_ls_plat_syscall0_raw -Wl,-U,_ls_plat_syscall1_raw \
-Wl,-U,_ls_plat_syscall2_raw -Wl,-U,_ls_plat_syscall3_raw \
-Wl,-U,_ls_plat_syscall4_raw -Wl,-U,_ls_plat_syscall5_raw \
-Wl,-U,_ls_plat_syscall6_raw"

# ------------------------------------------------------------
# 编译一套链接器：$1=编译器 $2=输出目录 $3=前缀（C 或 空）
#   产出: $2/lslink_$3.o（汇编目标）
# ------------------------------------------------------------
build_lslink() {
    local CC="$1" WDIR="$2" TAG="$3"
    prep_moddir "$WDIR"
    "$CC" "$WDIR/lslink.ls" --module-dir "$WDIR" -S -o "$WDIR/lslink.s" \
        >"$WDIR/build.log" 2>&1
    [ -s "$WDIR/lslink.s" ] || return 1
    clang -c "$WDIR/lslink.s" -o "$WDIR/lslink.o" >>"$WDIR/build.log" 2>&1 || return 1
    clang -c "$HOST_S" -o "$WDIR/start_host.o" >>"$WDIR/build.log" 2>&1 || return 1
    return 0
}

# 从 .o 生成 .a / .lslib / 可执行（$1=WDIR $2=输出前缀名 $3=可执行名）
pack_lslink() {
    local WDIR="$1" PREFIX="$2" BIN="$3"
    libtool -static -o "$ROOT/${PREFIX}.a" "$WDIR/lslink.o" >>"$WDIR/build.log" 2>&1 || return 1
    clang -dynamiclib -o "$ROOT/${PREFIX}.lslib" "$WDIR/lslink.o" "$BASE_A" "$PLAT_A" \
        -Wl,-install_name,@rpath/${PREFIX}.lslib -Wl,-rpath,"$ROOT" \
        >>"$WDIR/build.log" 2>&1 || return 1
    clang -o "$ROOT/${BIN}" $LSL_LDFLAGS "$WDIR/start_host.o" "$WDIR/lslink.o" \
        "$BASE_A" "$PLAT_A" $PLAT_WEAK >>"$WDIR/build.log" 2>&1 || return 1
    return 0
}

# ============================================================
# 第一步：GCC_ls_bin 编译链接器 → ls_link_C.a / ls_link_C.lslib / LSL_C
# ============================================================
STEP=1
say "GCC_ls_bin 编译链接器 ..."
[ -x "$CC_C" ] || fail "第一步" "找不到编译器 $CC_C"
[ -f "$BASE_A" ] || fail "第一步" "找不到 $BASE_A"
[ -f "$PLAT_A" ] || fail "第一步" "找不到 $PLAT_A"
[ -f "$FACADE" ] || fail "第一步" "找不到门面 $FACADE"

W_C="$WORK/c"
build_lslink "$CC_C" "$W_C" "C" || fail "第一步（C 版编译）" "$(tail -10 "$W_C/build.log" 2>/dev/null)"
pack_lslink "$W_C" "ls_link_C" "LSL_C" || fail "第一步（C 版打包）" "$(tail -10 "$W_C/build.log" 2>/dev/null)"
[ -f "$ROOT/ls_link_C.a" ] && [ -f "$ROOT/ls_link_C.lslib" ] && [ -x "$ROOT/LSL_C" ] \
    || fail "第一步" "未产出 ls_link_C.a / ls_link_C.lslib / LSL_C"
say "✅ ls_link_C.a / ls_link_C.lslib / LSL_C 产出完毕"

# ============================================================
# 第二步：main_ls_bin4 编译链接器 → ls_link.a / ls_link.lslib / LSL
# ============================================================
STEP=2
say "main_ls_bin4 编译链接器 ..."
[ -x "$CC_S" ] || fail "第二步" "找不到编译器 $CC_S"

W_S="$WORK/s"
build_lslink "$CC_S" "$W_S" "" || fail "第二步（自举版编译）" "$(tail -10 "$W_S/build.log" 2>/dev/null)"
pack_lslink "$W_S" "ls_link" "LSL" || fail "第二步（自举版打包）" "$(tail -10 "$W_S/build.log" 2>/dev/null)"
[ -f "$ROOT/ls_link.a" ] && [ -f "$ROOT/ls_link.lslib" ] && [ -x "$ROOT/LSL" ] \
    || fail "第二步" "未产出 ls_link.a / ls_link.lslib / LSL"
say "✅ ls_link.a / ls_link.lslib / LSL 产出完毕"

# ============================================================
# 第三步：对比 C 版 / 自举版 两套文件是否一致
# ============================================================
STEP=3
say "对比 C 版 / 自举版 ..."
DIFF_TXT="$WORK/step3_diff.txt"
: > "$DIFF_TXT"

# 3.1 导出 T 符号对比（nm，排序去重）
norm_syms() {
    local f="$1"
    if [ -f "$f" ]; then
        nm "$f" 2>/dev/null | awk '$2=="T"{print $3}' | sort -u
    fi
}
# 3.2 关键符号
KEY_SYMS="_main _ld_main_lsld_main _ld_layout_ld_build _mo_reader_mo_read_obj"

norm_syms "$ROOT/ls_link_C.a"     > "$WORK/c_a.syms"
norm_syms "$ROOT/ls_link.a"       > "$WORK/s_a.syms"
norm_syms "$ROOT/ls_link_C.lslib" > "$WORK/c_l.syms"
norm_syms "$ROOT/ls_link.lslib"   > "$WORK/s_l.syms"

{
    echo "== 3.1 导出 T 符号对比（nm）=="
    echo "ls_link_C.a     : $(wc -l < "$WORK/c_a.syms" | tr -d ' ') 个"
    echo "ls_link.a       : $(wc -l < "$WORK/s_a.syms" | tr -d ' ') 个"
    echo "ls_link_C.lslib : $(wc -l < "$WORK/c_l.syms" | tr -d ' ') 个"
    echo "ls_link.lslib   : $(wc -l < "$WORK/s_l.syms" | tr -d ' ') 个"
    echo
    echo "-- .a 符号差异（< C 独有 / > 自举独有） --"
    diff "$WORK/c_a.syms" "$WORK/s_a.syms" | sed 's/^</  < C 独有:/; s/^>/  > 自举独有:/'
    echo "-- .lslib 符号差异（< C 独有 / > 自举独有） --"
    diff "$WORK/c_l.syms" "$WORK/s_l.syms" | sed 's/^</  < C 独有:/; s/^>/  > 自举独有:/'
    echo
    echo "== 3.2 关键符号探针（两边都在）=="
    for s in $KEY_SYMS; do
        printf "  %-28s C.a=%s S.a=%s C.lslib=%s S.lslib=%s\n" "$s" \
            "$(grep -qx "$s" "$WORK/c_a.syms" && echo Y || echo N)" \
            "$(grep -qx "$s" "$WORK/s_a.syms" && echo Y || echo N)" \
            "$(grep -qx "$s" "$WORK/c_l.syms" && echo Y || echo N)" \
            "$(grep -qx "$s" "$WORK/s_l.syms" && echo Y || echo N)"
    done
    echo
    echo "== 3.3 文件 sha256（.a 经 libtool 不可复现，只做参考）=="
    shasum -a 256 "$ROOT/ls_link_C.a" "$ROOT/ls_link.a" \
        "$ROOT/ls_link_C.lslib" "$ROOT/ls_link.lslib" 2>/dev/null
    shasum -a 256 "$ROOT/LSL_C" "$ROOT/LSL" 2>/dev/null
} >> "$DIFF_TXT" 2>&1

SAME=1
if ! cmp -s "$WORK/c_a.syms" "$WORK/s_a.syms"; then SAME=0; fi
if ! cmp -s "$WORK/c_l.syms" "$WORK/s_l.syms"; then SAME=0; fi

if [ "$SAME" != "1" ]; then
    {
        echo
        echo "== 结论 =="
        echo "C 版 / 自举版导出的 T 符号集合不一致，停止（不进入第四步）。"
    } >> "$DIFF_TXT"
    fail "第三步（C 版 / 自举版不一致）" "$(cat "$DIFF_TXT")"
fi

say "✅ 两套导出符号集合一致（.a 对 .a、.lslib 对 .lslib）"

# ============================================================
# 第四步：测试 ls_link.a / ls_link.lslib / LSL（主文件）
# ============================================================
STEP=4
say "测试主文件 ..."
TLOG="$WORK/step4.log"
TEST_OK=1

# --- 4.1 LSL（主程序）：跑自带 e2e ---
say "  4.1 e2e 测试（LSL + .a）..."
if [ -f "$ROOT/tests/e2e/run_e2e.sh" ]; then
    bash "$ROOT/tests/e2e/run_e2e.sh" >> "$TLOG" 2>&1 || TEST_OK=0
fi

# --- 4.2 自举 fixpoint 测试（LSL 链自己，三层收敛）---
say "  4.2 bootstrap 自举测试（LSL 链 LSL）..."
if [ -f "$ROOT/tests/e2e/run_bootstrap.sh" ] && [ "$TEST_OK" = "1" ]; then
    bash "$ROOT/tests/e2e/run_bootstrap.sh" >> "$TLOG" 2>&1 || TEST_OK=0
fi

# --- 4.3 ls_link.lslib（动态库）可被调用：含关键符号 ---
say "  4.3 ls_link.lslib 动态库符号检查 ..."
if [ -f "$ROOT/ls_link.lslib" ]; then
    for s in _main _ld_main_lsld_main; do
        nm "$ROOT/ls_link.lslib" 2>/dev/null | awk '$2=="T"{print $3}' | grep -qx "$s" \
            || { echo "❌ ls_link.lslib 缺符号 $s" >> "$TLOG"; TEST_OK=0; }
    done
else
    echo "❌ 找不到 ls_link.lslib" >> "$TLOG"; TEST_OK=0
fi

# --- 4.4 LSL 可运行（无参数时吐 usage）---
say "  4.4 LSL 可运行检查 ..."
if [ -x "$ROOT/LSL" ]; then
    "$ROOT/LSL" > "$WORK/lsl_usage.txt" 2>&1
    rc=$?
    if ! grep -q "usage: lsld" "$WORK/lsl_usage.txt"; then
        echo "❌ LSL 运行异常（rc=$rc）" >> "$TLOG"
        cat "$WORK/lsl_usage.txt" >> "$TLOG"
        TEST_OK=0
    fi
else
    echo "❌ 找不到 LSL" >> "$TLOG"; TEST_OK=0
fi

if [ "$TEST_OK" != "1" ]; then
    fail "第四步（主文件测试未通过）" "$(cat "$TLOG")"
fi

say "✅ 主文件测试通过（e2e + bootstrap + .lslib 符号 + LSL 可运行）"

# ============================================================
# 第五步：提交 git
# ============================================================
STEP=5
say "提交 git ..."
if [ "$DO_GIT" != 1 ]; then
    say "   --no-git：跳过提交"
else
    GIT_LOG="$WORK/step5.log"
    {
        git -C "$ROOT" add -A
        if git -C "$ROOT" diff --cached --quiet; then
            echo "工作区无改动，无需提交"
        else
            git -C "$ROOT" commit -m "chore(linker): LINK_MAIN.sh 产出并同步 ls_link 主文件" 2>&1
            git -C "$ROOT" log --oneline -1 2>&1
        fi
    } > "$GIT_LOG" 2>&1
    cat "$GIT_LOG"
    say "✅ git 已处理"
fi

# ============================================================
# 第六步：复制 ls_link.a / ls_link.lslib / LSL 到 9 个兄弟工程
# ============================================================
STEP=6
say "复制 ls_link.a / ls_link.lslib / LSL 到 9 个兄弟工程 ..."

DESTS=(
    "/Users/zihua/Desktop/LianShan_self_bootstrap"
    "/Users/zihua/Desktop/LianShan_Compiler/bin"
    "/Users/zihua/Desktop/LianShan_Assembler"
    "/Users/zihua/Desktop/LianShan_Platform"
    "/Users/zihua/Desktop/LianShan_Scripts"
    "/Users/zihua/Desktop/LianShan_SeeProgram"
    "/Users/zihua/Desktop/LianShan_SysKernel"
    "/Users/zihua/Desktop/LianShan_Toolchain"
)

for d in "${DESTS[@]}"; do
    if [ -d "$d" ]; then
        cp -f "$ROOT/ls_link.a"     "$d/" \
            && cp -f "$ROOT/ls_link.lslib" "$d/" \
            && cp -f "$ROOT/LSL"        "$d/" \
            && echo "  ✅ $d" || echo "  ❌ $d（复制失败）"
    else
        echo "  ⚠️ 目录不存在，跳过: $d"
    fi
done

echo
echo "🎉 全部完成（第一步 → 第六步）"
exit 0
