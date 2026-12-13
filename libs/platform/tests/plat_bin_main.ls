// ============================================================
// tests/plat_bin_main.ls —— 平台层可执行产物的入口
// ============================================================
// 用途：make bin 把它和平台层两个文件（含 4 个 .s 桥接）链接成一个
//       可运行的二进制 plat_bin，放到仓库根目录。
//
// 只调用纯计算、无副作用的平台函数（popcount / clz / align_up），
// 不触发 syscall 改真实状态，运行安全。
//
// 返回值 = popcount(255) + clz(1<<63) + align_up(100,64)
//        = 8 + 0 + 128 = 136
// ============================================================

module plat_bin_main;
import ls_platform;

ls_bit64 main(ls_bit64 argc, ls_bit64 argv, ls_bit64 envp){
    ls_bit64 a_ = ls_plat_popcount:255;
    ls_bit64 b_ = ls_plat_clz:(1 << 63);
    ls_bit64 c_ = ls_plat_align_up:100, a:64;
    return a_ + b_ + c_;
}
