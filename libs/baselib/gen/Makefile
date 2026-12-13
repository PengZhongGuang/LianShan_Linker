# gen/Makefile —— 0 层基础点（C 版）构建 + 单测
#
# 在 gen/ 目录下执行：make
#   make        编译并运行 gen 单测
#   make build  只编译
#   make clean

CC      ?= gcc
CFLAGS  ?= -std=c11 -Wall -Wextra -Werror -g -O0
INC     := -I .
BUILD   := build

SRCS := ls_memory.c ls_string.c ls_format.c ls_float.c ls_bits.c \
        ls_loadstore.c ls_syscall.c ls_alloc.c ls_process.c ls_error.c
TEST := ../tests/gen/test_ls.c

BIN := $(BUILD)/test_ls

.PHONY: all build test clean
all: test

build: $(BIN)

$(BIN): $(SRCS) $(TEST) ls.h
	@mkdir -p $(BUILD)
	$(CC) $(CFLAGS) $(INC) $(SRCS) $(TEST) -o $@

test: $(BIN)
	@echo "==== run gen tests ===="
	@./$(BIN)

clean:
	rm -rf $(BUILD)
