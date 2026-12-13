// ls_format.ls
//
// D. 数值格式化（连山版，纯函数部分）
//
// ⚠️ 连山没有运行期可变参数：printf/snprintf 外壳（C 版的 ls_printf/...）
//    不在此实现 —— 由编译器内置 ls_printf 编译期展开。
//
// 平台库（libls_platform.lslib）已提供 u64_to_dec / i64_to_dec /
// u64_to_hex / u64_to_bin —— 这些不在基础库重复实现，直接调 ls_plat_*。
// 本模块只保留平台层**没有**的：u64_to_oct（八进制）。

module ls_format;

import ls_platform;

// 无符号 → 八进制（平台层无，自己写；不用模块级数组，避免多模块段布局耦合）
open ls_bit64 ls_u64_to_oct:(ls_bit64)buf,x:(ls_bit64)x{
    or (x == 0) {
        ls_plat_store1:(buf + 0),v:48;   // '0'
        ls_plat_store1:(buf + 1),v:0;
        return 1;
    };
    // 1) 先反序写进 buf（低位在前）
    ls_bit64 n = 0;
    ls_bit64 v = x;
    loop (; v > 0 ; ; ;) {
        ls_bit64 d = v % 8;
        ls_plat_store1:(buf + n),v:(48 + d);
        n = n + 1;
        v = v / 8;
    };
    // 2) 原地反转 buf[0..n-1]
    ls_bit64 i = 0;
    ls_bit64 j = n - 1;
    loop (; i < j ; ; ;) {
        ls_bit64 lo = ls_plat_load1:(buf + i);
        ls_bit64 hi = ls_plat_load1:(buf + j);
        ls_plat_store1:(buf + i),v:hi;
        ls_plat_store1:(buf + j),v:lo;
        i = i + 1;
        j = j - 1;
    };
    ls_plat_store1:(buf + n),v:0;
    return n;
}
