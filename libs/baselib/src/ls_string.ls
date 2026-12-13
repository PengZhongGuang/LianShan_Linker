// ls_string.ls
//
// C. 字符串操作（连山版）
// 平台库（libls_platform.lslib）已提供 strlen/strcmp/strncmp/strcpy/
// strncpy/strchr —— 这些不在基础库重复实现，直接调 ls_plat_*。
// 本模块只保留平台层**没有**的：strcat / char_at。
//
// ⚠️ 字符串参数用 ls_bit8*：连山允许把字符串字面量传给 ls_bit8*，
//    不能传给 ls_bit64（会报「不能传字符串」）。进入函数后转成整数地址。

module ls_string;

import ls_platform;

// 取字符串长度（NUL 结尾）。封装 ls_plat_strlen，供需要裸名 ls_strlen 的调用方。
open ls_bit64 ls_strlen:(ls_bit64)s{
    return ls_plat_strlen:s;
}

// 追加：把 src 接到 dst 末尾（含结尾 \0）。返回 dst 地址（整数）。
open ls_bit64 ls_strcat:(ls_bit8 *)dst,src:(ls_bit8 *)src{
    ls_bit64 pd = dst;
    ls_bit64 ps = src;
    ls_bit64 dl = ls_plat_strlen:pd;
    ls_bit64 i = 0;
    ls_bit64 ch = 0;
    loop (; ; ; ;) {
        ch = ls_plat_load1:(ps + i);
        ls_plat_store1:(pd + dl + i),v:ch;
        or (ch == 0) { return pd; };
        i = i + 1;
    };
    return pd;
}

// 取第 i 个字符
open ls_bit64 ls_char_at:(ls_bit8 *)s,i:(ls_bit64)i{
    ls_bit64 p = s;
    return ls_plat_load1:(p + i);
}

// ls_strcmp(a, b)：字符串比较。封装 ls_plat_strcmp，供需要裸名 ls_strcmp 的调用方。
//   返回 <0 / 0 / >0（同 C strcmp）。
open ls_bit64 ls_strcmp:(ls_bit8 *)a,b:(ls_bit8 *)b{
    ls_bit64 pa = a;
    ls_bit64 pb = b;
    return ls_plat_strcmp:pa,pb:pb;
}
