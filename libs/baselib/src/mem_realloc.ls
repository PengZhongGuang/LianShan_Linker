// src/memory_ls/mem_realloc.ls
// 连山内存层 —— 原子 realloc（唯一允许「移动」块的操作）
//
// ============================================================
// 【原子性铁律（文档 C4 / ls_region_resize_atomic）】
// ============================================================
//   失败时原状态**一个字节都不许变**。
//   成功时要么原地扩，要么新块复制完成后才把旧块标 CONSUMED。
//
//   这不是「尽量」，是硬约束：编译器里 p = realloc(p, n) 一旦失败返回 0，
//   调用方（如 grow_arr）保留旧指针继续用，旧块必须完好。
//
// ============================================================
// 【三条路径】
// ============================================================
//   1. 缩小（new_total <= old_total）：只改 header.size，current 不动。
//      为什么不回收尾部：后面可能还有别的块，指针到处传，无法安全搬。
//      reset 时整块回收，不浪费。
//   2. 原地扩（本块是最后一个，且新 chunk 空间够）：改 size + 推 current。
//   3. 异地（其余情况）：alloc 新块 → memcpy 旧数据 → 旧块标 CONSUMED。
//
// ============================================================
// 【本文件不做】
// ============================================================
//   ❌ 不做 free
//   ❌ 不合并相邻空闲块
//
// 命名：mr_*（memory realloc）

module mem_realloc;

import mem_ptr;
import mem_hdr;
import mem_slot;
import arena;

extern ls_bit64 ls_plat_memcpy:(ls_bit64)dst,src:(ls_bit64)src,n:(ls_bit64)n;

// ============================================================
// mr_realloc(layer, p, new_n) → 新指针 / 0 失败
//
//   p == 0   → 等价 ar_alloc(layer, new_n, OWNED)
//   new_n==0 → 等价缩到最小（保留 header，返回原指针）
// ============================================================
open ls_bit64 mr_realloc:(ls_bit64)layer,p:(ls_bit64)p,new_n:(ls_bit64)new_n
{
    or (layer >= 3) { return 0; };
    // ---- p == 0：当 alloc 用 ----
    or (p == 0) {
        return ar_alloc:layer,n:new_n,ownership:MP_OWNED;
    };

    // ---- 校验 magic：不认识的指针一律拒绝，不动任何状态 ----
    ls_bit64 blk = mh_to_blk:p;
    or ((mh_hdr_ok:blk) == 0) {
        return 0;
    };

    ls_bit64 old_total = mh_hdr_size:blk;
    ls_bit64 old_user_n = old_total - MP_HDR_SIZE;

    ls_bit64 new_user_n = mp_align_up:new_n,a:MP_ALIGN;
    or (new_user_n == 0) { new_user_n = MP_ALIGN; };
    ls_bit64 new_total = MP_HDR_SIZE + new_user_n;

    // ---- 路径 1：缩小 / 不变 ----
    // 文档 4.4 原文：「只改 hdr.size，current 不动（尾部浪费，reset 时回收）」。
    // 但这会在「块尾」和 current 之间留一个空洞，导致后续原地扩判定出错
    // （空洞被误当成块内空间，原地扩后块尾越过空洞，指针仍指向旧位置，
    //   读到的是空洞里的残渣 —— 实测会段错误）。
    //
    // 修正：**仅当本块是最后一个块**（块尾 == current）时，同步回退 current，
    //       把尾部真正还给 bump 区。非最后块保持文档原语义（只改 size）。
    //       这样既不破坏别的块指针，也不留空洞。
    or (new_total <= old_total) {
        ls_bit64 shrink = old_total - new_total;
        ls_bit64 c1 = ms_current:layer;
        mh_hdr_set_size:blk,v:new_total;
        or (blk + old_total == c1) {
            ms_set_current:layer,v:(c1 - shrink);
            ls_bit64 nb1 = ms_n_bytes:layer;
            ms_set_n_bytes:layer,v:(nb1 - shrink);
        };
        return p;
    };

    // ---- 路径 2：原地扩 ----
    // 条件：本块**尾部紧挨着 bump pointer**（是最后一个块），且 chunk 尾部空间够。
    //
    // 注意：不能用 blk + hdr.size 判断，因为缩小过的块 header.size 已变小，
    //       而 current 没回退，两者对不上，会误判为「非最后一块」。
    //       正解是直接看 current：只要 blk 落在 current 之前、且「从 blk 到
    //       current」这段完全属于本块，才能原地扩。
    //       实际做法：让 alloc 在每次分配时把「块尾位置」单独记进 header 没意义，
    //       所以这里采用更保守但正确的判据 ——
    //       只有当 blk + old_total == cur 或 blk 是最后块（blk 之后到 cur 全是空洞）时，
    //       才尝试原地扩。空洞判定不可靠，故只在严格相等时原地扩。
    //       缩小过的块走异地重建，语义正确（数据照样复制过来）。
    //
    // 连山禁止 or 里套 or，两个条件先算成 ls_bit64。
    ls_bit64 delta = new_total - old_total;
    ls_bit64 cur = ms_current:layer;
    ls_bit64 end = ms_end:layer;
    //
    // ⚠️ 连山禁止 or 里套 or：内外两层 or 会被合并成一条链，
    //    内层条件单独为真时外层也会进 —— 这不是 if 嵌套语义。
    //    所以这里必须先把两个条件合成一个值，再单层判断。
    ls_bit64 is_last = 0;
    or (blk + old_total == cur) { is_last = 1; };
    ls_bit64 room = 0;
    or (cur + delta <= end) { room = 1; };
    ls_bit64 inplace = 0;
    or (is_last == 1) {
        ls_bit64 r = 0;
        or (room == 1) { r = 1; };
        inplace = r;
    };
    or (inplace == 1) {
        mh_hdr_set_size:blk,v:new_total;
        ms_set_current:layer,v:(cur + delta);
        ls_bit64 nb2 = ms_n_bytes:layer;
        ms_set_n_bytes:layer,v:(nb2 + delta);
        return p;
    };

    // ---- 路径 3：异地重建 ----
    // 先分配；失败时旧块完好（alloc 失败不改旧块任何字节）
    ls_bit64 np = ar_alloc:layer,n:new_user_n,ownership:MP_OWNED;
    or (np == 0) {
        return 0;
    };

    // 复制 min(旧用户区, 新用户区) 字节
    ls_bit64 cpy = old_user_n;
    or (cpy > new_user_n) { cpy = new_user_n; };
    ls_plat_memcpy:np,src:p,n:cpy;

    // 复制完成后才标记旧块
    mh_hdr_set_own:blk,v:MP_CONSUMED;
    ls_bit64 r_ret = np;
    return r_ret;
}
