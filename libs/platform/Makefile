# ============================================================
# 连山平台层（ls_platform）—— 独立构建与测试 Makefile
# ============================================================
#
# 本文件属于平台层自己（Lian Shan Platform/），不依赖编译器工程的 make。
# 只借用父工程已经构建好的产物：
#   ../lsc                     编译器（C 版）
#   ../runtime/*.o             runtime 目标文件（链接平台测试程序用）
#
# 用法：
#   make -C "Lian Shan Platform" check     # 编译 + 契约自检（默认目标）
#   make -C "Lian Shan Platform" test      # check + 平台函数可调用性测试
#   make -C "Lian Shan Platform" bin       # （已改）链接可执行 plat_bin 到仓库根目录
#   make -C "Lian Shan Platform" lib       # 链接动态库 libls_platform.lslib 到仓库根目录（纯库，无 main）
#   make -C "Lian Shan Platform" lib-check # lib + 用调用方链接该 .lslib 验证可被调用
#   make -C "Lian Shan Platform" clean
#
# ★ 平台层的特殊地位：
#   全工程 68 个 .ls 都 `import ls_platform;`，是**所有模块的公共底座**。
#   所以这里的每个符号都不能随便删 —— 删一个，下游一片 undefined。
#
# ★ 两个文件的分工（别搞混）：
#   ls_platform.ls                手写门面，只写 extern 契约，无实现
#   ls_platform_x86_64_macos.ls   ★ 自动生成（make platform-gen），有实现
#   改门面语义 → 必须重新跑 make platform-gen 重生成实现，否则两边不匹配。
#
# ★ 生成器不在这里：它在编译器工程的 src/platgen/（probe + 生成器 .s/.ls）。
#   搬进来会形成「编译器 ↔ 平台生成器」循环依赖，所以留在原地。

ROOT := $(abspath ..)
LSC  := $(ROOT)/LianShan_GCC/GCC_ls_bin

OUT  := $(CURDIR)/build
MODS := $(OUT)/mods

SRC := $(CURDIR)/src

PLATFORM_LS     := $(SRC)/ls_platform.ls
PLATFORM_MODULE := $(SRC)/ls_platform_x86_64_macos.ls

.PHONY: all check test clean check-env mods bin lib lib-check

all: check

# ------------------------------------------------------------
check-env:
	@test -x "$(LSC)" || { \
		echo "error: 找不到 $(LSC)"; \
		echo "       请先在父工程执行：make lsc"; exit 1; }
	@test -f "$(PLATFORM_LS)" || { echo "error: 缺 $(PLATFORM_LS)"; exit 1; }
	@test -f "$(PLATFORM_MODULE)" || { echo "error: 缺 $(PLATFORM_MODULE)"; exit 1; }

mods: check-env
	@mkdir -p "$(MODS)"
	@ln -sf "$(PLATFORM_LS)" "$(MODS)/ls_platform.ls"
	@ln -sf "$(PLATFORM_MODULE)" "$(MODS)/ls_platform_x86_64_macos.ls"

# ------------------------------------------------------------
# check：两个文件都要能编译
#
#   门面只有 extern 声明，编出来是空 .o（正常）—— 但没有它就是编不过，
#   因为它是 import 的入口。所以必须一起验。
# ------------------------------------------------------------
check: mods
	@fail=0; \
	for m in ls_platform ls_platform_x86_64_macos; do \
		printf "  %-30s " "$$m"; \
		if "$(LSC)" "$(MODS)/$$m.ls" -c -o "$(OUT)/$$m.o" 2>"$(OUT)/$$m.err"; then \
			echo "OK"; \
		else \
			echo "FAIL"; head -3 "$(OUT)/$$m.err" | sed 's/^/      /'; fail=$$((fail+1)); \
		fi; \
	done; \
	if [ $$fail -eq 0 ]; then echo "  ✅ 2/2 编译通过"; else echo "  ❌ $$fail 项失败"; exit 1; fi
	@echo "=== 契约自检 ==="
	@python3 tests/check_contract.py "$(SRC)"

# ------------------------------------------------------------
# test：check + 平台函数可调用性
#
#   平台层很难「单元测试」—— 每个函数都是裸 syscall，跑起来就改真实状态。
#   这里测的是：
#     1. 门面声明的每个函数，实现在生成文件里都有（防止两文件漂移）
#     2. 实现里的 open 函数，门面都有声明（防止有实现没人知道）
#     3. 用编译器实际编一个调用 ls_plat_* 的小程序，能过
# ------------------------------------------------------------
test: check
	@echo "=== 平台函数实际可调用 ==="
	@mkdir -p "$(OUT)/probe"
	@printf 'module t_plat;\nimport ls_platform;\n' > "$(OUT)/probe/t_plat.ls"
	@python3 tests/gen_probe.py "$(SRC)" >> "$(OUT)/probe/t_plat.ls"
	@printf '\n// 只有平台层，没有 runtime，所以不调 ls_arena_init：\n// 探针只验证「平台函数调得动」，不需要 arena。\nls_bit64 main(ls_bit64 argc, ls_bit64 argv, ls_bit64 envp){\n    return t_plat_run();\n}\n' >> "$(OUT)/probe/t_plat.ls"
	@cp "$(MODS)/ls_platform.ls" "$(OUT)/probe/ls_platform.ls"
	@cp "$(MODS)/ls_platform_x86_64_macos.ls" "$(OUT)/probe/ls_platform_x86_64_macos.ls"
	@# 用 -c 只编译不链接：平台层单独拿出来时没有全套 runtime，
	@# 链接必然缺 start.o / arena.o。这里要验的是「平台函数能被正确调用」，
	@# 编译通过即可证明签名一致、符号可见；链接验证在父工程 make runtime 里做。
	@if "$(LSC)" "$(OUT)/probe/t_plat.ls" -c -o "$(OUT)/t_plat.o" 2>"$(OUT)/t_plat.err"; then \
		echo "  PASS  调用门面无副作用函数可编译"; \
	else \
		echo "  FAIL  平台函数调用编译失败"; head -5 "$(OUT)/t_plat.err" | sed 's/^/      /'; exit 1; \
	fi
	@if [ -f "$(OUT)/t_plat.o" ]; then \
		printf "  %-26s " "探针目标文件"; ls -l "$(OUT)/t_plat.o" | awk '{print $$5" 字节"}'; \
	fi

clean:
	@rm -rf "$(OUT)"

# ------------------------------------------------------------
# lib：把平台层两个文件（+ 4 个 .s 桥接）链接成动态库
#      libls_platform.lslib，产出到仓库根目录。★ 不含 main —— 纯库功能，
#      可被 C 程序 / 连山程序链接调用 ls_plat_* 裸名接口。
#
#   为什么后缀用 .lslib 而不是 .dylib：连山库刻意与 C 库区分（语法不同，
#   避免混用）。Mach-O 动态库靠文件头 MH_DYLIB 识别，不依赖后缀名。
#   ★ 代价：ld 的 -lxxx 只会找 libxxx.dylib，找不到 .lslib —— 链接时必须
#     给**显式路径**（把 libls_platform.lslib 整个写进命令行），不能用 -l。
#
#   为什么要这堆别名桩 / 跳过 syscallN_raw：
#     平台 .ls 编出来的实现符号带模块前缀 _ls_platform_x86_64_macos_ls_plat_*；
#     而调用方（import ls_platform 的模块 / C 程序）引用的是裸名 _ls_plat_*。
#     所以现场生成 plat_alias.s：把每个裸名 jmp 到前缀符号。
#   为什么不链 runtime/platform.o：它已含全部 ls_plat_*（会 duplicate symbol），
#     而且它的 *syscallN_raw 桥接和现场 .s 重复 → 用 -Wl,-U 让 ld 跳过未定义。
# ------------------------------------------------------------
RT_DIR := $(ROOT)/LianShan_GCC/runtime
PG     := $(SRC)/platgen
LIB    := $(CURDIR)/libls_platform.lslib
LIB_INFO := $(CURDIR)/docs/LIB_USAGE.txt

.PHONY: lib
lib: check-env
	@mkdir -p "$(OUT)/lib"
	@set -e; \
	  B="$(OUT)/lib"; \
	  echo "[1/4] 编译平台层两个 .ls"; \
	  "$(LSC)" "$(PLATFORM_LS)" -c -o "$$B/ls_platform.o"; \
	  "$(LSC)" "$(PLATFORM_MODULE)" -c -o "$$B/ls_platform_x86_64_macos.o"; \
	  echo "[2/4] 汇编 4 个 .s 桥接"; \
	  for a in ls_probe_x86_64_macos ls_platform_syscall_x86_64_macos ls_platform_mmap_x86_64_macos ls_platform_io_x86_64_macos; do \
	    clang -c "$(PG)/$$a.s" -o "$$B/$$a.o"; \
	  done; \
	  echo "[3/4] 生成裸名别名桩"; \
	  nm -gU "$$B/ls_platform_x86_64_macos.o" | awk '{print $$3}' \
	    | grep '^_ls_platform_x86_64_macos_ls_plat_' \
	    | sed 's/^_ls_platform_x86_64_macos_ls_plat_//' | sort -u > "$$B/allplat.txt"; \
	  { echo "// AUTO-GENERATED —— 裸名 _ls_plat_* → 模块前缀符号的 jmp 别名"; echo ".text"; \
	    while read -r fn; do [ -z "$$fn" ] && continue; [ "$$fn" = abort ] && continue; \
	      echo ".globl _ls_plat_$$fn"; echo "_ls_plat_$$fn:"; \
	      echo "    jmp _ls_platform_x86_64_macos_ls_plat_$$fn"; \
	    done < "$$B/allplat.txt"; } > "$$B/plat_alias.s"; \
	  clang -c "$$B/plat_alias.s" -o "$$B/plat_alias.o"; \
	  echo "[4/4] 链接动态库 → $(LIB)"; \
	  clang -dynamiclib -o "$(LIB)" -Wl,-install_name,@rpath/libls_platform.lslib \
	    -Wl,-arch,x86_64 -Wl,-platform_version,macos,13.0,13.0 \
	    -sectcreate __TEXT __lsxinfo "$(LIB_INFO)" \
	    -Wl,-U,_ls_plat_syscall0_raw -Wl,-U,_ls_plat_syscall1_raw -Wl,-U,_ls_plat_syscall2_raw \
	    -Wl,-U,_ls_plat_syscall3_raw -Wl,-U,_ls_plat_syscall4_raw -Wl,-U,_ls_plat_syscall5_raw \
	    -Wl,-U,_ls_plat_syscall6_raw \
	    "$$B/ls_probe_x86_64_macos.o" "$$B/ls_platform_syscall_x86_64_macos.o" \
	    "$$B/ls_platform_mmap_x86_64_macos.o" "$$B/ls_platform_io_x86_64_macos.o" \
	    "$$B/ls_platform_x86_64_macos.o" "$$B/plat_alias.o"; \
	  echo "  ✅ 产出 $(LIB)（纯库，无 main）"; \
	  ls -l "$(LIB)" | awk '{print "     大小: "$$5" 字节"}'; \
	  echo "     ↳ 查看内嵌调用说明: otool -s __TEXT __lsxinfo $(notdir $(LIB))"

# lib-check：验收 —— 用入口 main 链接「根目录的 .lslib」调平台函数，
#            证明这个库真的能被别的程序链接调用（可用 make lib-check）。
.PHONY: lib-check
lib-check: lib
	@mkdir -p "$(OUT)/libcheck"
	@set -e; \
	  K="$(OUT)/libcheck"; \
	  cp "$(CURDIR)/tests/plat_bin_main.ls" "$$K/m.ls"; \
	  "$(LSC)" "$$K/m.ls" -c --module-dir "$(MODS)" -o "$$K/m.o"; \
	  clang -o "$$K/m" -nostartfiles -Wl,-e,_start -Wl,-stack_size,0x1000000 \
	    -Wl,-ld_classic -Wl,-arch,x86_64 -Wl,-platform_version,macos,13.0,13.0 \
	    "$(CURDIR)/libls_platform.lslib" -Wl,-rpath,"$(CURDIR)" \
	    "$(RT_DIR)/ctors_begin.o" "$(RT_DIR)/start.o" \
	    "$$K/m.o" "$(RT_DIR)/ctors_end.o"; \
	  set +e; "$$K/m"; rc=$$?; set -e; \
	  if [ "$$rc" = "136" ]; then echo "  ✅ exit=$$rc (期望 136，通过)"; \
	  else echo "  ❌ exit=$$rc (期望 136)"; exit 1; fi
