# LianShan_BaseLibrary Makefile
#
# 基础库构建入口（连山新语法 + 平台库 libls_platform.lslib）
#
#   make build    -> 产出根目录可执行二进制 baselib_test（跑单测，exit 0 = 全过）
#   make check    -> 只做全量编译校验（不产出根二进制）
#   make run      -> build 后运行，看退出码
#   make lib      -> 发布正式库 libls_baselib.lslib 到根目录（导出干净符号）
#   make clean    -> 清理 build/ 与根二进制
#
# ★ A 方案（2026-12-07）：
#   基础库**不再自带平台实现源码**（ls_platform_x86_64_macos.ls）。
#   平台功能一律走已编好的动态库 libls_platform.lslib：
#     - 编译期：只放门面 ls_platform.ls（extern 声明），产物 .o 里对
#               _ls_plat_* 是未定义引用
#     - 链接期：显式喂 libls_platform.lslib + rpath 提供实现
#     - 运行期：@rpath 动态链接 libls_platform.lslib

SHELL := /bin/bash
ROOT := $(abspath .)
BUILD := $(ROOT)/build
OUT := $(ROOT)/baselib_test

# 编译器
LSC := $(ROOT)/../LianShan_GCC/GCC_ls_bin
LSC_DIR := $(dir $(LSC))
LSC_BIN := $(notdir $(LSC))

# 平台动态库（基础库内自带一份）
PLAT_LIB := $(ROOT)/libls_platform.lslib

# 基础库源码 + 门面声明（注意：只放 ls_platform.ls 门面，不放实现 .ls）
SRC := $(wildcard $(ROOT)/src/*.ls)
PLAT_FACADE := $(ROOT)/platform/ls_platform.ls
TEST := $(ROOT)/tests/src/test_ls.ls

# ★ 基础库自带 runtime 启动对象（start / ctors 哨兵），不再依赖编译器工程 runtime
#   编自本目录 runtime/*.s（start.s 负责 _start 入口 / ctors 负责 __ls_ctor 段哨兵）
BR := $(ROOT)/runtime

.PHONY: all build check run lib clean boot

all: build

# 编译：先把 src + 门面 + 测试拷进同目录（import 只认同目录），只出 .o
compile:
	@test -x "$(LSC)" || { echo "❌ 找不到编译器 $(LSC)"; exit 1; }
	@test -f "$(PLAT_LIB)" || { echo "❌ 找不到平台库 $(PLAT_LIB)"; exit 1; }
	@rm -rf $(BUILD) && mkdir -p $(BUILD)
	@cp $(SRC) $(PLAT_FACADE) $(TEST) $(BUILD)/
	@cd $(LSC_DIR) && "./$(LSC_BIN)" $(BUILD)/test_ls.ls --module-dir $(BUILD) -c -o $(BUILD)/test_ls.o
	@# 内存层状态块 .s（ms_slot_base 等）编成 .o 供链接
	@clang -c $(ROOT)/src/mem_slot_x86_64_macos.s -o $(BUILD)/mem_slot.o
	@echo "✅ 编译通过（.o 生成）"

# 链接：显式喂 .lslib + rpath，产出可执行二进制
# ★ 2026-12-08：基础库全自包含 —— 启动对象用本目录 runtime/*.o，
#   其余运行时全部由 libls_platform.lslib 提供，不再链编译器工程 runtime。
build: compile boot
	@clang -o $(OUT) -nostartfiles \
	  -Wl,-e,_start -Wl,-stack_size,0x1000000 -Wl,-ld_classic \
	  -Wl,-arch,x86_64 -Wl,-platform_version,macos,13.0,13.0 \
	  $(BR)/ctors_begin.o $(BUILD)/test_ls.o $(BUILD)/mem_slot.o \
	  $(BR)/start.o \
	  $(PLAT_LIB) -Wl,-rpath,"$(ROOT)" \
	  $(BR)/ctors_end.o 2>&1 | grep -v "min versions" || true
	@test -f $(OUT) || { echo "❌ 链接失败"; exit 1; }
	@echo "✅ 产出: $(OUT)"

# 编启动对象（start / ctors 哨兵）—— 基础库自带，供 build 与 lib 使用
boot:
	@clang -c $(BR)/start.s -o $(BR)/start.o
	@clang -c $(BR)/ctors_begin.s -o $(BR)/ctors_begin.o
	@clang -c $(BR)/ctors_end.s -o $(BR)/ctors_end.o

check: compile
	@echo "✅ 全量编译通过"

run: build
	@echo "--- 运行 ---"
	@$(OUT); echo "退出码=$$?"

# 发布正式库：把基础库打成一个对外动态库 libls_baselib.lslib
#   - 导出干净符号名（_ls_<fn>，去掉模块前缀）
#   - 依赖 libls_platform.lslib（@rpath）
lib:
	@python3 $(ROOT)/scripts/build_lib.py

clean:
	@rm -rf $(BUILD) $(OUT)
	@echo "🧹 cleaned"
