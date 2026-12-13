// src/memory_ls/mem_slot.ls
// 连山内存层 —— 三层 Arena 状态槽（.s 侧静态存储 + 连山字段访问）
//
// ============================================================
// 【用途】
// ============================================================
//   连山没有「模块级可变变量」，Arena 的可变状态必须落在 .s 静态区。
//   本文件只做两件事：
//     1. 声明 .s 侧取址函数（ms_slot_base(layer) 等）
//     2. 封装成 ms_get_xxx / ms_set_xxx，上层不直接算偏移
//
// ============================================================
// 【字段布局 —— 与 runtime/arena_state.s 逐字段对齐，改一边必须改另一边】
// ============================================================
//   偏移  字段        说明
//   ----  ----------  --------------------------------------------
//    0    first       chunk 链表头
//    8    base        当前 chunk 地址
//   16    current     bump pointer
//   24    end         当前 chunk 结束
//   32    chunk_size  下次扩容大小（几何增长）
//   40    n_alloc     分配次数
//   48    n_bytes     累计分配字节
//   56    layer       0=P 1=T 2=S
//   64    type        0=NORMAL 1=EXCEPTION（已失败，拒绝后续分配）
//
// ============================================================
// 【本文件不做】
// ============================================================
//   ❌ 不做分配逻辑（arena.ls）
//   ❌ 不做 header 校验（mem_hdr.ls）
//
// 命名：ms_*（memory slot）

module mem_slot;

import mem_ptr;

// .s 侧提供：ms_slot_base(layer) → 该层状态块首地址
extern ls_bit64 ms_slot_base:(ls_bit64)layer;

// ------------------------------------------------------------
// 字段偏移
// ------------------------------------------------------------
const ls_bit64 OFF_FIRST      = 0;
const ls_bit64 OFF_BASE       = 8;
const ls_bit64 OFF_CURRENT    = 16;
const ls_bit64 OFF_END        = 24;
const ls_bit64 OFF_CHUNK_SIZE = 32;
const ls_bit64 OFF_N_ALLOC    = 40;
const ls_bit64 OFF_N_BYTES    = 48;
const ls_bit64 OFF_LAYER      = 56;
const ls_bit64 OFF_TYPE       = 64;

// type 取值
open const ls_bit64 MS_NORMAL    = 0;
open const ls_bit64 MS_EXCEPTION = 1;

// ------------------------------------------------------------
// 通用读写：地址 = slot_base(layer) + off
// ------------------------------------------------------------
open ls_bit64 ms_get:(ls_bit64)layer,off:(ls_bit64)off
{
    or (layer >= 3) { return 0; };
    ls_bit64 base = ms_slot_base:layer;
    ls_bit64 r = mp_load:(base + off);
    return r;
}

open ls_bit64 ms_set:(ls_bit64)layer,off:(ls_bit64)off,v:(ls_bit64)v
{
    or (layer >= 3) { return 0; };
    ls_bit64 base = ms_slot_base:layer;
    mp_store:(base + off),v:v;
    return 0 == 0;
}

// ------------------------------------------------------------
// 逐字段便捷访问
// ------------------------------------------------------------
open ls_bit64 ms_first:(ls_bit64)layer
{
    or (layer >= 3) { return 0; };
    ls_bit64 r = ms_get:layer,off:OFF_FIRST;
    return r;
}
open ls_bit64 ms_base:(ls_bit64)layer
{
    or (layer >= 3) { return 0; };
    ls_bit64 r = ms_get:layer,off:OFF_BASE;
    return r;
}
open ls_bit64 ms_current:(ls_bit64)layer
{
    or (layer >= 3) { return 0; };
    ls_bit64 r = ms_get:layer,off:OFF_CURRENT;
    return r;
}
open ls_bit64 ms_end:(ls_bit64)layer
{
    or (layer >= 3) { return 0; };
    ls_bit64 r = ms_get:layer,off:OFF_END;
    return r;
}
open ls_bit64 ms_chunk_size:(ls_bit64)layer
{
    or (layer >= 3) { return 0; };
    ls_bit64 r = ms_get:layer,off:OFF_CHUNK_SIZE;
    return r;
}
open ls_bit64 ms_n_alloc:(ls_bit64)layer
{
    or (layer >= 3) { return 0; };
    ls_bit64 r = ms_get:layer,off:OFF_N_ALLOC;
    return r;
}
open ls_bit64 ms_n_bytes:(ls_bit64)layer
{
    or (layer >= 3) { return 0; };
    ls_bit64 r = ms_get:layer,off:OFF_N_BYTES;
    return r;
}
open ls_bit64 ms_layer:(ls_bit64)layer
{
    or (layer >= 3) { return 0; };
    ls_bit64 r = ms_get:layer,off:OFF_LAYER;
    return r;
}
open ls_bit64 ms_type:(ls_bit64)layer
{
    or (layer >= 3) { return 0; };
    ls_bit64 r = ms_get:layer,off:OFF_TYPE;
    return r;
}

open ls_bit64 ms_set_first:(ls_bit64)layer,v:(ls_bit64)v
{
    or (layer >= 3) { return 0; };
    ls_bit64 r = ms_set:layer,off:OFF_FIRST,v:v;
    return r;
}
open ls_bit64 ms_set_base:(ls_bit64)layer,v:(ls_bit64)v
{
    or (layer >= 3) { return 0; };
    ls_bit64 r = ms_set:layer,off:OFF_BASE,v:v;
    return r;
}
open ls_bit64 ms_set_current:(ls_bit64)layer,v:(ls_bit64)v
{
    or (layer >= 3) { return 0; };
    ls_bit64 r = ms_set:layer,off:OFF_CURRENT,v:v;
    return r;
}
open ls_bit64 ms_set_end:(ls_bit64)layer,v:(ls_bit64)v
{
    or (layer >= 3) { return 0; };
    ls_bit64 r = ms_set:layer,off:OFF_END,v:v;
    return r;
}
open ls_bit64 ms_set_chunk_size:(ls_bit64)layer,v:(ls_bit64)v
{
    or (layer >= 3) { return 0; };
    ls_bit64 r = ms_set:layer,off:OFF_CHUNK_SIZE,v:v;
    return r;
}
open ls_bit64 ms_set_n_alloc:(ls_bit64)layer,v:(ls_bit64)v
{
    or (layer >= 3) { return 0; };
    ls_bit64 r = ms_set:layer,off:OFF_N_ALLOC,v:v;
    return r;
}
open ls_bit64 ms_set_n_bytes:(ls_bit64)layer,v:(ls_bit64)v
{
    or (layer >= 3) { return 0; };
    ls_bit64 r = ms_set:layer,off:OFF_N_BYTES,v:v;
    return r;
}
open ls_bit64 ms_set_layer:(ls_bit64)layer,v:(ls_bit64)v
{
    or (layer >= 3) { return 0; };
    ls_bit64 r = ms_set:layer,off:OFF_LAYER,v:v;
    return r;
}
open ls_bit64 ms_set_type:(ls_bit64)layer,v:(ls_bit64)v
{
    or (layer >= 3) { return 0; };
    ls_bit64 r = ms_set:layer,off:OFF_TYPE,v:v;
    return r;
}

// ------------------------------------------------------------
// 已用字节（当前 chunk 里已分配掉的字节，**不含** chunk header 的 32 字节）
//
// 注意：current 起点是 mh_chunk_data(base) = base + 32，
//       若直接 current - base 会把 chunk header 算进去，虚高 32 字节。
//       同时不含已切走的旧 chunk（那些整块仍有效，算在 capacity 里）。
// ------------------------------------------------------------
open ls_bit64 ms_used:(ls_bit64)layer
{
    or (layer >= 3) { return 0; };
    ls_bit64 c = ms_current:layer;
    ls_bit64 b = ms_base:layer;
    or (b == 0) {
        return 0;
    };
    or (c <= b + MP_CHUNK_HDR) {
        return 0;
    };
    ls_bit64 r = c - b - MP_CHUNK_HDR;
    return r;
}
