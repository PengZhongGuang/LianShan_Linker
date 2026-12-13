// ls_arena_full.ls
//
// H. 内存分配 —— 分层 Arena 对外门面（连山版）
//
// ============================================================
// 【定位】
// ============================================================
//   本模块是「基础库」对外的内存分配入口，后端是移植自编译器工程的
//   分层 chunk arena（src/arena.ls + mem_ptr/mem_hdr/mem_slot/mem_chunk/
//   mem_realloc）。
//
//   对外保留编译器/自举程序既有的名字与签名：
//     ls_alloc(n)            -> 指针（TRANSIENT 层，清零）
//     ls_realloc(p, n)       -> 新指针（原子 realloc）
//     ls_ar_alloc_t(n)       -> 指针（TRANSIENT 层临时缓冲，不清零）
//     ls_arena_init(cap)     -> 1/0（初始化 TRANSIENT 层）
//     ls_arena_reset()       -> 1/0（清空 TRANSIENT 层）
//     ls_arena_cap()         -> 总容量
//     ls_arena_used()        -> 已用字节
//   另保留旧「数组头」封装（基础库测试用）：
//     ls_array_alloc / ls_array_len / ls_array_bytes /
//     ls_array_set_len / ls_array_magic_ok
//
// ============================================================
// 【为什么放在基础库】
// ============================================================
//   基础库是「指令集 → 内存 → 基础库 → 链接器」链条里的基础库层，
//   内存分配属于基础库职责。编译器工程只做「消费方」，不再自带 arena。
//
// ============================================================
// 【语义】
// ============================================================
//   - 无 free（arena 模型）
//   - ls_alloc 保持「分配即清零」旧语义（等价替换，不动调用方）
//   - ls_ar_alloc_t 不清零（延迟零初始化，编译器临时缓冲专用）
//   - realloc 原子：失败不动旧块
//
// 命名：module ls_arena_full（符号前缀 _ls_arena_full_），
//       对外干净名由 build_lib.py 的 nm alias 生成（_ls_alloc 等）。

module ls_arena_full;

import mem_ptr;
import mem_slot;
import mem_hdr;
import mem_chunk;
import arena;
import mem_realloc;

// 数组头布局（小端，与旧 ls_alloc 一致，每字段 8 字节）：
//   base+0  : magic
//   base+8  : len（元素个数）
//   base+16 : bytes（数据区字节容量）
//   base+24 : 数据区首址（返回给调用方）
open const ls_bit64 LS_ARRAY_MAGIC = 129337024594;

// ------------------------------------------------------------
// 兼容旧契约：ls_arena_init(size)
//   初始化 TRANSIENT 层；已初始化 → 返回 1（幂等）
//   旧 .s 版是「固定容量 bump」，这里是「预留 size 给 TRANSIENT 层，
//   超出后内存层自动扩 chunk」——成功路径等价，失败点不同。
// ------------------------------------------------------------
open ls_bit64 ls_arena_init:(ls_bit64)size{
    ls_bit64 sz = size;
    or (sz < AR_INIT_T) { sz = AR_INIT_T; };
    return ar_init:MP_LAYER_T,initial_size:sz;
}

// ------------------------------------------------------------
// ls_alloc(n) -> 指针（TRANSIENT 层，清零）
// ------------------------------------------------------------
open ls_bit64 ls_alloc:(ls_bit64)n{
    ls_bit64 p = ar_alloc:MP_LAYER_T,n:n,ownership:MP_OWNED;
    or (p == 0) { return 0; };
    // 旧语义：分配即清零
    ls_bit64 words = n / 8;
    ls_bit64 i = 0;
    loop (; i < words ; ; ;) {
        mp_store:(p + i * 8),v:0;
        i = i + 1;
    };
    ls_bit64 off = words * 8;
    ls_bit64 j = 0;
    loop (; j < n - off ; ; ;) {
        mp_store:(p + off + j),v:0;
        j = j + 1;
    };
    return p;
}

// ------------------------------------------------------------
// ls_realloc(p, n) -> 新指针（原子）
// ------------------------------------------------------------
open ls_bit64 ls_realloc:(ls_bit64)p,n:(ls_bit64)n{
    return mr_realloc:MP_LAYER_T,p:p,new_n:n;
}

// ------------------------------------------------------------
// ls_ar_alloc_t(n) -> TRANSIENT 层临时缓冲（不清零）
// ------------------------------------------------------------
open ls_bit64 ls_ar_alloc_t:(ls_bit64)n{
    return ar_alloc:MP_LAYER_T,n:n,ownership:MP_OWNED;
}

// ------------------------------------------------------------
// ls_arena_alloc(n) -> 兼容旧简单 arena 名字（TRANSIENT 分配，不清零）
//   旧 ls_alloc 模块的 ls_arena_alloc 是裸 bump（不清零），这里保持同名同语义
// ------------------------------------------------------------
open ls_bit64 ls_arena_alloc:(ls_bit64)n{
    return ar_alloc:MP_LAYER_T,n:n,ownership:MP_OWNED;
}

// ------------------------------------------------------------
// ls_arena_reset() -> 清空 TRANSIENT
// ------------------------------------------------------------
open ls_bit64 ls_arena_reset:(){
    return ar_reset:MP_LAYER_T;
}

// ------------------------------------------------------------
// ls_arena_cap() -> 总容量
// ------------------------------------------------------------
open ls_bit64 ls_arena_cap:(){
    return ar_capacity:MP_LAYER_T;
}

// ------------------------------------------------------------
// ls_arena_used() -> 已用字节
// ------------------------------------------------------------
open ls_bit64 ls_arena_used:(){
    return ar_used:MP_LAYER_T;
}

// ============================================================
// 数组头封装（基础库测试 & 旧调用方）
// ============================================================
open ls_bit64 ls_array_alloc:(ls_bit64)n{
    ls_bit64 total = mp_align_up:(24 + n),a:8;
    ls_bit64 base = ls_alloc:total;
    or (base == 0) { return 0; };
    mp_store:(base + 0),v:LS_ARRAY_MAGIC;
    mp_store:(base + 8),v:0;    // len
    mp_store:(base + 16),v:n;   // bytes
    return base + 24;
}

open ls_bit64 ls_array_len:(ls_bit64)data{
    return mp_load:(data - 16);
}

open ls_bit64 ls_array_bytes:(ls_bit64)data{
    return mp_load:(data - 8);
}

open ls_bit64 ls_array_set_len:(ls_bit64)data,len:(ls_bit64)len{
    mp_store:(data - 16),v:len;
    return len;
}

open ls_bit64 ls_array_magic_ok:(ls_bit64)data{
    return (mp_load:(data - 24)) == LS_ARRAY_MAGIC;
}
