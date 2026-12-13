# ============================================================
# 连山链接器（LSL / lsld）—— 独立构建与测试 Makefile
# ============================================================
#
# 本文件属于链接器自己（LianShan_Linker/），完全自包含：
#   编译器   main_ls_bin4                连山语法编译器（自举版，干净符号名）
#   静态库   libls_baselib.a             基础库（基础库工程 main_ls_bin4 编）
#   静态库   libls_platform.a            平台库（平台库工程 main_ls_bin4 编）
#   入口     libs/start_host.s           LSL 本体入口（LC_MAIN，寄存器读 argc/argv）
#   门面     libs/ls_platform.ls         平台门面（import ls_platform 需同目录）
#
# ★ 第一铁律：不依赖、不修改编译器工程的 GCC runtime/start.s，全部用自有静态库 + 自有入口。
#
# 用法：
#   make                       # 构建链接器 → ./LSL（工程根目录）
#   make test                  # 构建 + 跑端到端自测
#   make e2e                   # 只跑端到端脚本 tests/e2e/run_e2e.sh
#   make clean

CC     := $(CURDIR)/main_ls_bin4
BASE_A := $(CURDIR)/libls_baselib.a
PLAT_A := $(CURDIR)/libls_platform.a
FACADE := $(CURDIR)/libs/ls_platform.ls
HOST_S := $(CURDIR)/libs/start_host.s

OUT   := $(CURDIR)/build
MODS  := $(OUT)/mods
LSL   := $(CURDIR)/LSL
# 产物 LSL 放工程根目录

SRCS := $(wildcard src/*.ls)

# 链接 LSL 本体：自有入口 + lslink.o + 两静态库（弱符号见平台 syscall_raw）
LSL_LDFLAGS := -nostartfiles -Wl,-e,_start -Wl,-stack_size,0x1000000 \
               -Wl,-ld_classic -Wl,-arch,x86_64 -Wl,-platform_version,macos,13.0,13.0
# 产物只需 syscall_raw 在平台汇编桥里（静态库已有时无需弱声明，保险起见保留）
PLAT_WEAK := -Wl,-U,_ls_plat_syscall0_raw -Wl,-U,_ls_plat_syscall1_raw \
             -Wl,-U,_ls_plat_syscall2_raw -Wl,-U,_ls_plat_syscall3_raw \
             -Wl,-U,_ls_plat_syscall4_raw -Wl,-U,_ls_plat_syscall5_raw \
             -Wl,-U,_ls_plat_syscall6_raw

.PHONY: all lslink test e2e bootstrap clean check-env

all: lslink

# ------------------------------------------------------------
# check-env：确认编译器、静态库、门面、入口齐备
# ------------------------------------------------------------
check-env:
	@test -x "$(CC)"     || { echo "error: 找不到编译器 $(CC)"; exit 1; }
	@test -f "$(BASE_A)" || { echo "error: 找不到 $(BASE_A)"; exit 1; }
	@test -f "$(PLAT_A)" || { echo "error: 找不到 $(PLAT_A)"; exit 1; }
	@test -f "$(FACADE)" || { echo "error: 找不到门面 $(FACADE)"; exit 1; }
	@test -f "$(HOST_S)" || { echo "error: 找不到入口 $(HOST_S)"; exit 1; }

# ------------------------------------------------------------
# lslink：把 src/ 铺平到 mods/，编 lslink.ls → .o → 可执行 ./LSL
#   连山 import 只找同目录，先铺平。
# ------------------------------------------------------------
lslink: check-env $(SRCS)
	@mkdir -p "$(MODS)"
	@for f in $(SRCS); do \
		ln -sf "$(CURDIR)/$$f" "$(MODS)/$$(basename $$f)"; \
	done
	@ln -sf "$(FACADE)" "$(MODS)/ls_platform.ls"
	@echo "  LS   src/lslink.ls → $(LSL)"
	@"$(CC)" "$(MODS)/lslink.ls" --module-dir "$(MODS)" -S -o "$(OUT)/lslink.s"
	@clang -c "$(OUT)/lslink.s" -o "$(OUT)/lslink.o"
	@clang -c "$(HOST_S)" -o "$(OUT)/start_host.o"
	@clang -o "$(LSL)" $(LSL_LDFLAGS) \
		"$(OUT)/start_host.o" "$(OUT)/lslink.o" "$(BASE_A)" "$(PLAT_A)" \
		$(PLAT_WEAK) 2>&1 | grep -v "warning" || true
	@test -x "$(LSL)" || { echo "  ❌ 未产出 $(LSL)"; exit 1; }
	@echo "  ✅ $(LSL)"

# ------------------------------------------------------------
# e2e：端到端自测（脚本自编 lslink + 对象，纯静态库 + 自有入口）
# ------------------------------------------------------------
e2e: check-env
	@bash tests/e2e/run_e2e.sh

# ------------------------------------------------------------
# bootstrap：链接器自举测试（用 LSL 链接自己，N 层收敛 fixpoint）
#   L0=clang原生 → L1/L2/L3 自举；验收 LSL1==LSL2==LSL3 逐字节一致
#   注意：产出是 LC_UNIXTHREAD 裸启动，自举链用 start_lslink.o（从栈读 argc/argv）
# ------------------------------------------------------------
bootstrap: check-env
	@bash tests/e2e/run_bootstrap.sh

test: e2e bootstrap

clean:
	@rm -rf "$(OUT)"
	@rm -f "$(LSL)"
	@echo "🧹 cleaned"
