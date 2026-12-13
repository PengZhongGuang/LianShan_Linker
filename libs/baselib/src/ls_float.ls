// ls_float.ls
//
// D'. 浮点 → 字符串（连山版）：定点
//
// 与 C 版 ls_f64_to_str 一一对应。浮点类型：ls_bit1_bit8_bit23（f32）。
//
// ⚠️ 连山铁律：同一函数体内变量名唯一（不可跨作用域重名），所有临时变量函数顶部声明一次。
// ⚠️ 不用模块级数组（会触发全局段布局限制）；位数反序直接在 buf 内原地反转。

module ls_float;

import ls_platform;

// 原地反转 buf[start..start+len-1]
open ls_bit64 ls_rev_range:(ls_bit64)buf,start:(ls_bit64)start,len:(ls_bit64)len{
    ls_bit64 i = 0;
    ls_bit64 j = len - 1;
    loop (; i < j ; ; ;) {
        ls_bit64 lo = ls_plat_load1:(buf + start + i);
        ls_bit64 hi = ls_plat_load1:(buf + start + j);
        ls_plat_store1:(buf + start + i),v:hi;
        ls_plat_store1:(buf + start + j),v:lo;
        i = i + 1;
        j = j - 1;
    };
    return len;
}

open ls_bit64 ls_f64_to_str:(ls_bit64)buf,cap:(ls_bit64)cap,v:(ls_bit1_bit8_bit23)v,precision:(ls_bit64)precision{
    or (buf == 0) { return 0; };
    or (cap <= 0) { return 0; };

    ls_bit64_symbol prec = precision;
    or (prec < 0) { prec = 0; };
    or (prec > 12) { prec = 12; };

    ls_bit64 pos = 0;
    ls_bit64 i = 0;
    ls_bit64 k = 0;
    ls_bit64 n = 0;
    ls_bit64 ch = 0;

    // nan
    or (v != v) {
        ls_plat_store1:(buf + 0),v:110;   // 'n'
        or (cap > 1) { ls_plat_store1:(buf + 1),v:97; };   // 'a'
        or (cap > 2) { ls_plat_store1:(buf + 2),v:110; };  // 'n'
        pos = 3;
        or (pos > cap - 1) { pos = cap - 1; };
        ls_plat_store1:(buf + pos),v:0;
        return pos;
    };
    // inf
    ls_bit1_bit8_bit23 probe = v - v;
    or (probe != probe) {
        pos = 0;
        or (v < 0.0) { ls_plat_store1:(buf + 0),v:45; pos = 1; };   // '-'
        or (pos < cap - 1) { ls_plat_store1:(buf + pos),v:105; pos = pos + 1; };  // 'i'
        or (pos < cap - 1) { ls_plat_store1:(buf + pos),v:110; pos = pos + 1; };  // 'n'
        or (pos < cap - 1) { ls_plat_store1:(buf + pos),v:102; pos = pos + 1; };  // 'f'
        ls_plat_store1:(buf + pos),v:0;
        return pos;
    };

    // 符号 + 绝对值
    ls_bit1_bit8_bit23 ax = v;
    or (v < 0.0) { ls_plat_store1:(buf + 0),v:45; pos = 1; ax = 0.0 - v; };

    // scale = 10^prec
    ls_bit1_bit8_bit23 scale = 1.0;
    k = 0;
    loop (; k < prec ; ; ;) {
        scale = scale * 10.0;
        k = k + 1;
    };
    ls_bit1_bit8_bit23 scaled = ax * scale;
    // 四舍五入（scaled>=0，+0.5 后赋给 ls_bit64 自动截断）
    ls_bit64 ipart = scaled + 0.5;

    // 拆整数/小数
    ls_bit64 iscale = 1;
    k = 0;
    loop (; k < prec ; ; ;) {
        iscale = iscale * 10;
        k = k + 1;
    };
    ls_bit64 intpart = ipart / iscale;
    ls_bit64 frac = ipart - intpart * iscale;

    // 整数部分：反序写入 buf[pos..]，再原地反转
    ls_bit64 int_start = pos;
    n = 0;
    or (intpart == 0) {
        or (pos + 1 < cap) { ls_plat_store1:(buf + pos),v:48; };   // '0'
        pos = pos + 1;
        n = 1;
    };
    ls_bit64 t = intpart;
    loop (; t > 0 ; ; ;) {
        or (pos + 1 < cap) { ls_plat_store1:(buf + pos),v:(48 + (t % 10)); };
        pos = pos + 1;
        n = n + 1;
        t = t / 10;
    };
    ls_rev_range:buf,start:int_start,len:n;

    // 小数点 + 小数（prec 位，高位在前）
    or (prec > 0) {
        or (pos + 1 < cap) { ls_plat_store1:(buf + pos),v:46; };   // '.'
        pos = pos + 1;
        // 小数部分：先反序写入（低位先），再原地反转成高位在前
        ls_bit64 frac_start = pos;
        ls_bit64 d = frac;
        i = 0;
        loop (; i < prec ; ; ;) {
            or (pos + 1 < cap) { ls_plat_store1:(buf + pos),v:(48 + (d % 10)); };
            pos = pos + 1;
            d = d / 10;
            i = i + 1;
        };
        ls_rev_range:buf,start:frac_start,len:prec;
    };

    or (pos > cap - 1) { pos = cap - 1; };
    ls_plat_store1:(buf + pos),v:0;
    return pos;
}
