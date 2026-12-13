// src/memory_ls/mem_chunk.ls
// 连山内存层 —— chunk 申请 / 挂链 / 释放
//
// ============================================================
// 【用途】
// ============================================================
//   Arena 的空间来自若干块 mmap 出来的 chunk，用单向链表串起来。
//   本文件只管 chunks 本身，不管分配指针走到哪（那是 arena.ls）。
//
// ============================================================
// 【铁律：只追加，不复制】
// ============================================================
//   扩容时**永不**搬动旧 chunk 里的数据。
//   理由：分配出去的指针必须永久有效，否则编译器 AST / IR 节点会集体失效。
//   代价：旧 chunk 的剩余空隙浪费 —— 可接受，reset 时整块回收。
//
// ============================================================
// 【本文件不做】
// ============================================================
//   ❌ 不算 total / 不切 bump pointer
//   ❌ 不做 realloc
//
// 命名：mc_*（memory chunk）

module mem_chunk;

import mem_ptr;
import mem_hdr;
import mem_slot;

// 平台层
extern ls_bit64 ls_plat_mmap:(ls_bit64)addr,len:(ls_bit64)len,prot:(ls_bit64)prot,flags:(ls_bit64)flags,fd:(ls_bit64)fd,off:(ls_bit64)off;
extern ls_bit64 ls_plat_munmap:(ls_bit64)addr,len:(ls_bit64)len;
// Darwin mmap 常量（ABI 固定，与 src/platout_ls/ls_platform.ls 同值）
// 为什么不引用门面的 PLAT_*：门面是同一层的兄弟模块，跨模块引常量
// 需要 import ls_platform，会把整个 9000 行产物拖进来；这些值是 macOS
// 内核 ABI 的一部分，永远不会变，直接写死更干净。
const ls_bit64 PROT_READ   = 1;
const ls_bit64 PROT_WRITE  = 2;
const ls_bit64 MAP_PRIVATE = 2;
const ls_bit64 MAP_ANON    = 4096;

// ------------------------------------------------------------
// mc_new(size) → chunk 地址（失败 0）
//   size 内部会向上对齐到页；调用方传自己需要的下限即可
// ------------------------------------------------------------
open ls_bit64 mc_new:(ls_bit64)size
{
    or (size == 0) { return 0; };
    ls_bit64 sz = mp_align_up:size,a:MP_PAGE;
    ls_bit64 prot = PROT_READ | PROT_WRITE;
    ls_bit64 flags = MAP_PRIVATE | MAP_ANON;
    ls_bit64 ch = ls_plat_mmap:0,len:sz,prot:prot,flags:flags,fd:(0 - 1),off:0;
    or (ch < 0) { return 0; };
    or (ch == 0) { return 0; };
    mh_chunk_write:ch,size:sz;
    return ch;
}

// ------------------------------------------------------------
// mc_append(head, ch) → 尾 chunk 地址
//   把 ch 挂到 head 链表末尾；head == 0 时 ch 自己就是链头
// ------------------------------------------------------------
open ls_bit64 mc_append:(ls_bit64)head,ch:(ls_bit64)ch
{
    or (ch == 0) { return 0; };
    or (head == 0) { return ch; };
    ls_bit64 cur = head;
    loop (; ; ; ;) {
        ls_bit64 nx = mh_chunk_next:cur;
        or (nx == 0) { loopStop; };
        cur = nx;
    };
    mh_chunk_set_next:cur,v:ch;
    return ch;
}

// ------------------------------------------------------------
// mc_free_all(head) → 0
//   遍历链表逐个 munmap（reset 用）
// ------------------------------------------------------------
open ls_bit64 mc_free_all:(ls_bit64)head
{
    ls_bit64 cur = head;
    loop (; ; ; ;) {
        or (cur == 0) { loopStop; };
        ls_bit64 nx = mh_chunk_next:cur;
        ls_bit64 sz = mh_chunk_size:cur;
        ls_plat_munmap:cur,len:sz;
        cur = nx;
    };
    return 0 == 0;
}

// ------------------------------------------------------------
// mc_count(head) → chunk 个数
// ------------------------------------------------------------
open ls_bit64 mc_count:(ls_bit64)head
{
    ls_bit64 n = 0;
    ls_bit64 cur = head;
    loop (; ; ; ;) {
        or (cur == 0) { loopStop; };
        n = n + 1;
        cur = mh_chunk_next:cur;
    };
    return n;
}

// ------------------------------------------------------------
// mc_capacity(head) → 所有 chunk 容量之和（字节）
// ------------------------------------------------------------
open ls_bit64 mc_capacity:(ls_bit64)head
{
    ls_bit64 n = 0;
    ls_bit64 cur = head;
    loop (; ; ; ;) {
        or (cur == 0) { loopStop; };
        n = n + mh_chunk_size:cur;
        cur = mh_chunk_next:cur;
    };
    return n;
}
