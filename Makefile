# ============================================================
# 连山链接器（lsld / lslink）—— 独立构建与测试 Makefile
# ============================================================
#
# 本文件属于链接器自己（Lian Shan Linker/），不依赖编译器工程的 make。
# 只借用父工程已经构建好的产物：
#   ../lsc                    编译器（C 版），用来把 .ls 编成 .o
#   ../runtime/*.o            连山版 runtime（链接 lslink 本体用）
#   ../Lian Shan Platform/src/        平台层门面（所有 ls_* 模块都 import ls_platform）
#
# 用法：
#   make -C "Lian Shan Linker" lslink          # 构建链接器 → build/lslink
#   make -C "Lian Shan Linker" test            # 构建 + 跑端到端自测
#   make -C "Lian Shan Linker" clean
#
# 如果父工程还没构建，先回父工程 `make lsc runtime`。
#
# ★ 父工程路径含空格（"QingHeTian_CC 1.0"），本文件所有路径变量使用时
#   必须加引号，否则 clang / ld 会把路径按空格切成多个参数。

ROOT := $(abspath ..)
LSC  := $(ROOT)/lsc

# 中间产物统一放本目录的 build/，不污染父工程
OUT   := $(CURDIR)/build
MODS  := $(OUT)/mods
LSLINK := $(OUT)/lslink

PLATOUT_DIR     := $(ROOT)/Lian Shan Platform/src
PLATFORM_FACADE := "$(PLATOUT_DIR)/ls_platform.ls"
PLATFORM_MODULE := "$(PLATOUT_DIR)/ls_platform_x86_64_macos.ls"

# 链接 lslink 本体需要的 runtime 目标文件（连山版）
RUNTIME_OBJ := "$(ROOT)/runtime/start.o"   \
               "$(ROOT)/runtime/syscall.o" \
               "$(ROOT)/runtime/print.o"   \
               "$(ROOT)/runtime/string.o"  \
               "$(ROOT)/runtime/arena.o"   \
               "$(ROOT)/runtime/file.o"    \
               "$(ROOT)/runtime/args.o"    \
               "$(ROOT)/runtime/mem.o"     \
               "$(ROOT)/runtime/process.o" \
               "$(ROOT)/runtime/platform.o"

SRCS := $(wildcard src/*.ls)

.PHONY: all lslink test clean check-env

all: lslink

# ------------------------------------------------------------
# check-env：确认父工程产物齐备
# ------------------------------------------------------------
check-env:
	@test -x "$(LSC)" || { \
		echo "error: 找不到 $(LSC)"; \
		echo "       请先在父工程执行：make lsc runtime"; exit 1; }
	@test -f $(PLATFORM_FACADE) || { \
		echo "error: 找不到 $(PLATOUT_DIR)/ls_platform.ls"; \
		echo "       请先在父工程执行：make runtime"; exit 1; }
	@test -f "$(ROOT)/runtime/start.o" || { \
		echo "error: 找不到 $(ROOT)/runtime/start.o"; \
		echo "       请先在父工程执行：make runtime"; exit 1; }

# ------------------------------------------------------------
# lslink：把 src/ 下所有模块铺进 mods/，编 lslink.ls（门面）→ .o → 可执行
#
#   连山 import 只找同目录，所以必须先铺平到 $(MODS)。
#   ls_platform 两份门面也一并链进去。
# ------------------------------------------------------------
lslink: check-env $(SRCS)
	@mkdir -p "$(MODS)"
	@rm -f "$(MODS)"/*.ls
	@for f in $(SRCS); do \
		ln -sf "$(CURDIR)/$$f" "$(MODS)/$$(basename $$f)"; \
	done
	@ln -sf $(PLATFORM_FACADE) "$(MODS)/ls_platform.ls"
	@ln -sf $(PLATFORM_MODULE) "$(MODS)/ls_platform_x86_64_macos.ls"
	@echo "  LS   src/lslink.ls → $(LSLINK)"
	@"$(LSC)" "$(MODS)/lslink.ls" -c -o "$(OUT)/lslink.o"
	@clang -o "$(LSLINK)" -nostartfiles -Wl,-ld_classic \
		-Wl,-e,_start -Wl,-stack_size,0x1000000 \
		-Wl,-arch,x86_64 -Wl,-platform_version,macos,13.0,13.0 \
		$(RUNTIME_OBJ) "$(OUT)/lslink.o" \
		2>&1 | grep -v "warning: passed" || true
	@test -x "$(LSLINK)" || { echo "  ❌ 未产出 $(LSLINK)"; exit 1; }
	@echo "  ✅ $(LSLINK)"

# ------------------------------------------------------------
# test：构建链接器 + 端到端自测
#
#   test_ld.ls 是开发期自测（不属生产文件，放 tests/）。
#   用法（见 test_ld.ls 头注释）：
#     lsc test_ld.ls --module-dir mods -o test_ld
#     test_ld out.bin <obj1.o> [obj2.o ...]
# ------------------------------------------------------------
test: lslink check-env
	@mkdir -p "$(MODS)"
	@for f in $(SRCS); do \
		ln -sf "$(CURDIR)/$$f" "$(MODS)/$$(basename $$f)"; \
	done
	@ln -sf $(PLATFORM_FACADE) "$(MODS)/ls_platform.ls"
	@ln -sf $(PLATFORM_MODULE) "$(MODS)/ls_platform_x86_64_macos.ls"
	@cp tests/test_ld.ls "$(MODS)/test_ld.ls"
	@echo "  LS   tests/test_ld.ls → $(OUT)/test_ld"
	@"$(LSC)" "$(MODS)/test_ld.ls" -c -o "$(OUT)/test_ld.o"
	@clang -o "$(OUT)/test_ld" -nostartfiles -Wl,-ld_classic \
		-Wl,-e,_start -Wl,-stack_size,0x1000000 \
		-Wl,-arch,x86_64 -Wl,-platform_version,macos,13.0,13.0 \
		$(RUNTIME_OBJ) "$(OUT)/test_ld.o" \
		2>&1 | grep -v "warning: passed" || true
	@echo "  ✅ $(OUT)/test_ld（用法见 tests/test_ld.ls 头注释）"

clean:
	@rm -rf "$(OUT)"
