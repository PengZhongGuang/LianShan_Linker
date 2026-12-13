// src/memory_ls/mem_ptr.ls
// 连山内存层 —— 指针读写与常量定义（最底层，无依赖）
//
// ============================================================
// 【用途】
// ============================================================
//   给上层 arena 提供「按地址读/写 8 字节字」和 magic 校验。
//   连山没有解引用语法，只能 *p[]；本文件把这件事封成两个函数，
//   上层一律用 mp_load / mp_store，不直接写 *p[]。
//
// ============================================================
// 【本文件不做】
// ============================================================
//   ❌ 不分配内存（那是 arena.ls）
//   ❌ 不调 mmap（那是 ls_platform）
//   ❌ 不管所有权语义
//
// ============================================================
// 【限制】
// ============================================================
//   - 地址一律 ls_bit64，非法地址（0）不做检查，调用方负责
//   - 所有尺寸对齐到 16 字节，见 MP_ALIGN
//
// 命名：mp_*（memory pointer）

module mem_ptr;

// ------------------------------------------------------------
// 常量
// ------------------------------------------------------------
open const ls_bit64 MP_ALIGN         = 16;        // 分配对齐
open const ls_bit64 MP_HDR_SIZE      = 32;        // 块 header 字节数
open const ls_bit64 MP_CHUNK_HDR     = 32;        // chunk header 字节数
open const ls_bit64 MP_PAGE          = 4096;      // 页大小

// magic 值（"LSARENA1" / "LSCHUNK1" 的 ASCII）
open const ls_bit64 MP_HDR_MAGIC     = 0x4C534152454E4131;
open const ls_bit64 MP_CHUNK_MAGIC   = 0x4C534348554E4B31;

// ownership 标记
open const ls_bit64 MP_OWNED         = 0;
open const ls_bit64 MP_BORROWED      = 1;
open const ls_bit64 MP_CONSUMED      = 2;

// 层编号
open const ls_bit64 MP_LAYER_P       = 0;         // PERSISTENT
open const ls_bit64 MP_LAYER_T       = 1;         // TRANSIENT
open const ls_bit64 MP_LAYER_S       = 2;         // SCRATCH
open const ls_bit64 MP_N_LAYERS      = 3;

// ------------------------------------------------------------
// 指针读写
// ------------------------------------------------------------
open ls_bit64 mp_load:(ls_bit64)addr
{
    or (addr == 0) { return 0; };
    ls_bit64 *pp[] = addr;
    ls_bit64 r = pp[0];
    return r;
}

open ls_bit64 mp_store:(ls_bit64)addr,v:(ls_bit64)v
{
    or (addr == 0) { return 0; };
    ls_bit64 *pp[] = addr;
    pp[0] = v;
    return 0 == 0;
}

// ------------------------------------------------------------
// 对齐（a 必须是 2 的幂）
// ------------------------------------------------------------
open ls_bit64 mp_align_up:(ls_bit64)v,a:(ls_bit64)a
{
    or (a == 0) { return 0; };
    ls_bit64 r = (v + a - 1) & (0 - a);
    return r;
}
