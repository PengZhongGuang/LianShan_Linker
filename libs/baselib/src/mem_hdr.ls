// src/memory_ls/mem_hdr.ls
// 连山内存层 —— 块 header / chunk header 的读写与校验
//
// ============================================================
// 【用途】
// ============================================================
//   块 header（32 字节）：
//     偏移 0   size       块总大小（含 header），16 字节对齐
//     偏移 8   ownership  0=OWNED 1=BORROWED 2=CONSUMED
//     偏移 16  magic      0x4C534152454E4131（"LSARENA1"）
//     偏移 24  reserved   0
//     用户指针 = 块地址 + 32
//
//   chunk header（32 字节）：
//     偏移 0   chunk_size 本 chunk 总大小（mmap 大小）
//     偏移 8   next_chunk 下一个 chunk（0 = 尾）
//     偏移 16  magic      0x4C534348554E4B31（"LSCHUNK1"）
//     偏移 24  reserved   0
//     第一个块 header 在 chunk + 32
//
// ============================================================
// 【为什么 header 要 magic】
// ============================================================
//   rc_alloc 跨 chunk 扩容后旧块仍有效，指针到处传。
//   magic 是唯一能在 realloc / dump 时识别「这个指针确实来自 arena」的手段。
//   校验失败一律返回 0，调用方视为失败。
//
// ============================================================
// 【本文件不做】
// ============================================================
//   ❌ 不分配、不扩容（arena.ls）
//   ❌ 不算 bump pointer（arena.ls）
//
// 命名：mh_*（memory header）

module mem_hdr;

import mem_ptr;

// ============================================================
// 块 header
// ============================================================
open ls_bit64 mh_hdr_size:(ls_bit64)blk
{
    or (blk == 0) { return 0; };
    ls_bit64 v = mp_load:(blk + 0);
    return v;
}
open ls_bit64 mh_hdr_own:(ls_bit64)blk
{
    or (blk == 0) { return 0; };
    ls_bit64 v = mp_load:(blk + 8);
    return v;
}
open ls_bit64 mh_hdr_magic:(ls_bit64)blk
{
    or (blk == 0) { return 0; };
    ls_bit64 v = mp_load:(blk + 16);
    return v;
}

open ls_bit64 mh_hdr_set_size:(ls_bit64)blk,v:(ls_bit64)v
{
    or (blk == 0) { return 0; };
    mp_store:(blk + 0),v:v;
    return 0 == 0;
}

open ls_bit64 mh_hdr_set_own:(ls_bit64)blk,v:(ls_bit64)v
{
    or (blk == 0) { return 0; };
    mp_store:(blk + 8),v:v;
    return 0 == 0;
}

// 写完整 header（size / ownership / magic / reserved=0）
open ls_bit64 mh_hdr_write:(ls_bit64)blk,size:(ls_bit64)size,own:(ls_bit64)own
{
    or (blk == 0) { return 0; };
    mp_store:(blk + 0),v:size;
    mp_store:(blk + 8),v:own;
    mp_store:(blk + 16),v:MP_HDR_MAGIC;
    mp_store:(blk + 24),v:0;
    return 0 == 0;
}

// 校验：magic 对 → 1，否则 0
//
// ⚠️ 必须先判地址合理性再解引用：调用方可能传进来任意垃圾指针
//    （如 realloc(layer, 12345, n)），直接读会段错误。
//    页大小 4096 → 任何合法用户地址都远大于 4096；
//    且地址必须 8 字节对齐（否则是错位的野指针）。
open ls_bit64 mh_hdr_ok:(ls_bit64)blk
{
    or (blk < MP_PAGE) { return 0; };
    or ((blk & 7) != 0) { return 0; };
    ls_bit64 m = mp_load:(blk + 16);
    or (m == MP_HDR_MAGIC) { return 1; };
    return 0 == 0;
}

// 用户指针 → 块地址
open ls_bit64 mh_to_blk:(ls_bit64)p
{
    or (p < MP_HDR_SIZE) { return 0; };
    ls_bit64 v = p - MP_HDR_SIZE;
    return v;
}

// ============================================================
// chunk header
// ============================================================
open ls_bit64 mh_chunk_size:(ls_bit64)ch
{
    or (ch == 0) { return 0; };
    ls_bit64 v = mp_load:(ch + 0);
    return v;
}
open ls_bit64 mh_chunk_next:(ls_bit64)ch
{
    or (ch == 0) { return 0; };
    ls_bit64 v = mp_load:(ch + 8);
    return v;
}
open ls_bit64 mh_chunk_magic:(ls_bit64)ch
{
    or (ch == 0) { return 0; };
    ls_bit64 v = mp_load:(ch + 16);
    return v;
}

open ls_bit64 mh_chunk_set_next:(ls_bit64)ch,v:(ls_bit64)v
{
    or (ch == 0) { return 0; };
    mp_store:(ch + 8),v:v;
    return 0 == 0;
}

// 写完整 chunk header（size / next=0 / magic / reserved=0）
open ls_bit64 mh_chunk_write:(ls_bit64)ch,size:(ls_bit64)size
{
    or (ch == 0) { return 0; };
    mp_store:(ch + 0),v:size;
    mp_store:(ch + 8),v:0;
    mp_store:(ch + 16),v:MP_CHUNK_MAGIC;
    mp_store:(ch + 24),v:0;
    return 0 == 0;
}

open ls_bit64 mh_chunk_ok:(ls_bit64)ch
{
    or (ch == 0) { return 0; };
    ls_bit64 m = mp_load:(ch + 16);
    or (m == MP_CHUNK_MAGIC) { return 1; };
    return 0 == 0;
}

// chunk 里第一个可用地址
open ls_bit64 mh_chunk_data:(ls_bit64)ch
{
    or (ch == 0) { return 0; };
    ls_bit64 v = ch + MP_CHUNK_HDR;
    return v;
}
