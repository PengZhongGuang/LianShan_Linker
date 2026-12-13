// src/memory_ls/arena.ls
// 连山内存层 —— 三层 Arena 的核心：init / alloc / reset
//
// ============================================================
// 【定位】
// ============================================================
//   「指令集 → 内存 → 基础库 → 链接器」链条的中间环节。
//   把 ls_platform 的 mmap/munmap 封装成可扩容、分生命周期、
//   可确定性重放的 Arena，供编译器 / 基础库 / 链接器使用。
//
// ============================================================
// 【硬约束（来自《LianShan Design philosophy V 1.2》）】
// ============================================================
//   C1 完全放弃 malloc/free，只有 Arena
//   C2 三层分代：PERSISTENT(0) / TRANSIENT(1) / SCRATCH(2)
//   C5 分配默认**不清零**（延迟零初始化）
//   C7 零依赖：只调 ls_plat_*，不调 libc
//   C8 确定性：相同分配序列 → 相同地址布局
//
// ============================================================
// 【本文件不做】
// ============================================================
//   ❌ 不做 free —— 文档明确「无 free 概念」
//   ❌ 不做 free list / 合并空闲块 —— 纯线性 bump
//   ❌ 不做多线程锁 —— 单进程单线程
//   ❌ realloc 在 mem_realloc.ls；dump 在 mem_dump.ls
//
// ============================================================
// 【分配算法（文档 4.3）】
// ============================================================
//   user_n = align_up(n, 16)，total = 32 + user_n
//   当前 chunk 够：写 header，p = current + 32，current += total
//   不够：mmap 新 chunk（只追加、不复制），挂链尾，切 current 过去，再分配
//   几何增长：chunk_size = min(chunk_size * 2, 64MB)
//
// 命名：ar_*（arena）

module arena;

import mem_ptr;
import mem_slot;
import mem_hdr;
import mem_chunk;
// v2.0：平台层 abort。⚠️ 不能用 import ls_platform —— memory_ls 会被
//   import 进 mem_realloc.sema（arena.o 的构建链），import 会把平台层的
//   extern 声明带进作用域，与 mem_realloc.ls 自己的 extern 撞「返回类型歧义」。
//   显式 extern 单条声明没有这个问题。
extern ls_bit64 ls_plat_abort:();

// ------------------------------------------------------------
// 层默认初始大小（文档第五节）
//    PERSISTENT 16MB / TRANSIENT 4MB / SCRATCH 1MB
// ------------------------------------------------------------
open const ls_bit64 AR_INIT_P = 16777216;
open const ls_bit64 AR_INIT_T = 4194304;
open const ls_bit64 AR_INIT_S = 1048576;
open const ls_bit64 AR_GROW_CAP = 67108864;   // 单 chunk 上限 64MB

// ------------------------------------------------------------
// ar_layer_init_size(layer) → 该层默认初始大小
// ------------------------------------------------------------
open ls_bit64 ar_layer_init_size:(ls_bit64)layer{
    ls_bit64 r = 0;
    or (layer == MP_LAYER_P) { r = AR_INIT_P; };
    or (layer == MP_LAYER_T) { r = AR_INIT_T; };
    r = AR_INIT_S;
    return r;
}

// ============================================================
// ar_init(layer, initial_size) → 1 成功 / 0 失败
//
// 幂等：已初始化（first != 0）直接返回 1
// 失败：type = EXCEPTION，之后所有 alloc 一律返回 0
// ============================================================
open ls_bit64 ar_init:(ls_bit64)layer,initial_size:(ls_bit64)initial_size{
    // 已初始化 → 幂等
    or ((ms_first:layer) != 0) { return 1; };

    ls_bit64 size = initial_size;
    or (size < AR_INIT_S) { size = AR_INIT_S; };
    size = mp_align_up:size,MP_PAGE;

    ls_bit64 ch = mc_new:size;
    or (ch == 0) {
        ms_set_type:layer,MS_EXCEPTION;
        return 0;
    };

    ms_set_first:layer,ch;
    ms_set_base:layer,ch;
    ls_bit64 ch_data = mh_chunk_data:ch;
    ms_set_current:layer,ch_data;
    ms_set_end:layer,(ch + size);
    ms_set_chunk_size:layer,size;
    ms_set_n_alloc:layer,0;
    ms_set_n_bytes:layer,0;
    ms_set_layer:layer,layer;
    ms_set_type:layer,MS_NORMAL;
    return 1;
    return 1 == 1;
}

// ============================================================
// ar_alloc(layer, n, ownership) → 用户指针 / 0 失败
//
// n == 0 → 仍然分配 16 字节（保证返回非 0，调用方可安全使用）
// 不清零 —— 文档 C5「延迟零初始化」
// ============================================================
open ls_bit64 ar_alloc:(ls_bit64)layer,n:(ls_bit64)n,ownership:(ls_bit64)ownership{
    // 未初始化 → 自动按默认大小初始化（容错，但不静默失败）
    or ((ms_first:layer) == 0) {
        /* v2.0：层初始化失败 → abort（不再返回 0） */
        ls_bit64 init_size = ar_layer_init_size:layer;
        or ((ar_init:layer,initial_size:init_size) == 0) { ls_plat_abort:; return 0; };
    };
    or ((ms_type:layer) == MS_EXCEPTION) { ls_plat_abort:; return 0; };

    ls_bit64 user_n = mp_align_up:n,MP_ALIGN;
    or (user_n == 0) { user_n = MP_ALIGN; };
    ls_bit64 total = MP_HDR_SIZE + user_n;

    ls_bit64 cur = ms_current:layer;
    ls_bit64 end = ms_end:layer;

    // ---- 当前 chunk 够 ----
    or (cur + total <= end) {
        mh_hdr_write:cur,total,ownership;
        ls_bit64 p = cur + MP_HDR_SIZE;
        ms_set_current:layer,(cur + total);
        ls_bit64 na = ms_n_alloc:layer;
        ms_set_n_alloc:layer,(na + 1);
        ls_bit64 nb = ms_n_bytes:layer;
        ms_set_n_bytes:layer,(nb + total);
        return p;
    };

    // ---- 扩容：新 chunk，只追加不复制 ----
    // 新 chunk 大小 = chunk_size（记录的是「下一次扩容多大」），
    // 若单次要得比它还大（如 100MB 巨块）则按需放大。
    // 每次扩容后 chunk_size 翻倍，上限 AR_GROW_CAP。
    // want 起点是 chunk_size；若单次需求更大，则取「需求的 2 倍」，
    // 避免「刚好够」导致每次大分配都开新 chunk。
    ls_bit64 want = ms_chunk_size:layer;
    or (want < total) { want = total * 2; };
    want = mp_align_up:want,MP_PAGE;

    ls_bit64 ch = mc_new:want;
    or (ch == 0) {
        /* v2.0：mmap 失败 / 无可用 chunk → abort（不再返回 0）
         * 理由：调用方（AST / SymTab / IR / 字符串缓冲）全部无「分配失败」
         *       分支，返回 0 只会把空指针写进数据结构，事后在别处段错误。
         *       直接 abort 让失败点精确落在分配处。
         *       「一次超大分配失败不该毒化整层」的顾虑仍然成立——
         *       但它不改变结论：返回 0 的调用方一样没法处理。 */
        ls_plat_abort:;
        return 0;   /* 不可达 */
    };

    ls_bit64 first_ch = ms_first:layer;
    mc_append:first_ch,ch;

    ls_bit64 nc = mh_chunk_data:ch;
    ls_bit64 nsz = mh_chunk_size:ch;          // 实际 mmap 到的（按页对齐）
    ms_set_base:layer,ch;
    ms_set_current:layer,nc;
    ms_set_end:layer,(ch + nsz);

    // 下一次扩容大小：几何翻倍，上限 64MB
    ls_bit64 next_sz = nsz * 2;
    or (next_sz > AR_GROW_CAP) { next_sz = AR_GROW_CAP; };
    ms_set_chunk_size:layer,next_sz;

    // 在新 chunk 上分配
    mh_hdr_write:nc,total,ownership;
    ls_bit64 np = nc + MP_HDR_SIZE;
    ms_set_current:layer,(nc + total);
    ls_bit64 na2 = ms_n_alloc:layer;
    ms_set_n_alloc:layer,(na2 + 1);
    ls_bit64 nb2 = ms_n_bytes:layer;
    ms_set_n_bytes:layer,(nb2 + total);
    return np;
    return 1 == 1;
}

// ============================================================
// 便捷三层分配（OWNED）
// ============================================================
open ls_bit64 ar_alloc_p:(ls_bit64)n{ return ar_alloc:MP_LAYER_P,n:n,ownership:MP_OWNED;     return 1 == 1;
}
open ls_bit64 ar_alloc_t:(ls_bit64)n{ return ar_alloc:MP_LAYER_T,n:n,ownership:MP_OWNED;     return 1 == 1;
}
open ls_bit64 ar_alloc_s:(ls_bit64)n{ return ar_alloc:MP_LAYER_S,n:n,ownership:MP_OWNED;     return 1 == 1;
}

// v2.0：编译器内部临时缓冲专用（TRANSIENT 层，ar_reset(T) 时回收）
//   与 ar_alloc_t 同义；单独留名是为了让「编译器临时」与「用户临时」
//   在调用点一眼可分（后续阶段 1 的 hint 字符串走这里）。
open ls_bit64 ar_alloc_tmp:(ls_bit64)n{ return ar_alloc:MP_LAYER_T,n:n,ownership:MP_OWNED;     return 1 == 1;
}

// ============================================================
// ar_reset(layer) → 1 成功 / 0 失败
//
// 语义：**彻底释放**（munmap 全部 chunk 再重建），不是 current = base
// ============================================================
open ls_bit64 ar_reset:(ls_bit64)layer{
    ls_bit64 head = ms_first:layer;
    mc_free_all:head;

    ms_set_first:layer,0;
    ms_set_base:layer,0;
    ms_set_current:layer,0;
    ms_set_end:layer,0;
    ms_set_chunk_size:layer,0;
    ms_set_n_alloc:layer,0;
    ms_set_n_bytes:layer,0;
    ms_set_type:layer,MS_NORMAL;

    ls_bit64 ris = ar_layer_init_size:layer;
    return ar_init:layer,initial_size:ris;
    return 1 == 1;
}

// ============================================================
// 查询
// ============================================================
open ls_bit64 ar_used:(ls_bit64)layer{
    ls_bit64 r = ms_used:layer;
    return r;
}
open ls_bit64 ar_chunks:(ls_bit64)layer{
    ls_bit64 f = ms_first:layer;
    ls_bit64 r = mc_count:f;
    return r;
}
open ls_bit64 ar_capacity:(ls_bit64)layer{
    ls_bit64 f = ms_first:layer;
    ls_bit64 r = mc_capacity:f;
    return r;
}
open ls_bit64 ar_n_alloc:(ls_bit64)layer{
    ls_bit64 r = ms_n_alloc:layer;
    return r;
}
open ls_bit64 ar_n_bytes:(ls_bit64)layer{
    ls_bit64 r = ms_n_bytes:layer;
    return r;
}
// 注意：连山比较表达式是 ls_bool，不能直接 return 成 ls_bit64，
//       必须走 if/else 显式转换（这是本项目反复踩的坑）
open ls_bit64 ar_failed:(ls_bit64)layer{
    ls_bit64 t = ms_type:layer;
    or (t == MS_EXCEPTION) { return 1; };
    return 0;
    return 1 == 1;
}

// ============================================================
// 指针 introspection（文档 4.1：ls_ptr_size / ls_ptr_ownership）
// ============================================================
open ls_bit64 ar_ptr_size:(ls_bit64)p{
    or (p == 0) { return 0; };
    ls_bit64 blk = mh_to_blk:p;
    or ((mh_hdr_ok:blk) == 0) { return 0; };
    return mh_hdr_size:blk;
    return 1 == 1;
}

open ls_bit64 ar_ptr_ownership:(ls_bit64)p{
    or (p == 0) { return 0 - 1; };
    ls_bit64 blk = mh_to_blk:p;
    or ((mh_hdr_ok:blk) == 0) { return 0 - 1; };
    return mh_hdr_own:blk;
    return 1 == 1;
}
