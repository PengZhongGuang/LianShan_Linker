// ls_print.ls
//
// M. 输出（连山版）
// 数字格式化 + 写出到 stdout / 指定 fd。
// 由基础库提供，供需要 ls_print_int / ls_print_str / ls_print_ln /
// ls_emit_print_str 等裸名接口的调用方（自举 lexer/parser/sema 等）经 lslib 调用。
//
// 写出走平台层 ls_plat_write（不依赖 .s 的 write 跳板）。
// 数字格式化复用平台层 ls_plat_u64_to_dec / ls_plat_u64_to_hex。
//
// ★ 2026-12-08：格式化临时区改为【模块级静态 buffer】，不再依赖 arena。
//   原因：本库同时被「自举版」链接，自举程序用的是 runtime 的分层 arena
//   （arena_core，ls_alloc/ls_realloc 那套），与本库简单 arena 状态不互通；
//   print 若走 ls_arena_alloc 会拿到未初始化地址 → SIGBUS。
//   改成静态 buffer 后本模块零 arena 依赖，可与任意 arena 实现共存。
//
// 接口（对齐 C 版 runtime/print.s）：
//   ls_print_str(buf, len)          写 len 字节到 stdout
//   ls_print_int(x)                 有符号十进制 + 无换行
//   ls_print_ln()                   打印换行
//   ls_emit_print_str(s_ptr)        打印 NUL 结尾字符串（C 库风格）

module ls_print;

import ls_platform;

// 格式化区：用【栈上局部数组】，不依赖模块级静态数据 / arena。
//   ⚠️ 不用模块级静态数组：连山模块级静态数据落在 __lsgdata 段，
//      打成 dylib 后跨库访问会 SIGBUS（2026-12-08 实测）。
//   栈数组每调用独立、必然可写、零 arena 依赖，可与任意 arena 实现共存。


// ------------------------------------------------------------
// write 封装：写 len 字节到 fd（stdout=1），返回写出字节数
// ------------------------------------------------------------
open ls_bit64 ls_print_str_fd:(ls_bit64)fd,buf:(ls_bit64)buf,len:(ls_bit64)len{
    return ls_plat_write:fd,buf:buf,n:len;
}

// ls_print_str(buf, len) → 写 stdout，返回字节数
open ls_bit64 ls_print_str:(ls_bit64)buf,len:(ls_bit64)len{
    return ls_plat_write:1,buf:buf,n:len;
}

// ------------------------------------------------------------
// 有符号十进制格式化到 buf，返回字节数（-\0 结尾）
//   负数：先写 '-'，再对绝对值走无符号
//   INT64_MIN：0-x 溢出，走无符号路径 + 末位加一
// ------------------------------------------------------------
open ls_bit64 ls_print_int_buf:(ls_bit64)buf,x:(ls_bit64)x{
    or (x >= 0) {
        return ls_plat_u64_to_dec:buf,x:x;
    };
    or (x == 0 - 9223372036854775807 - 1) {
        // -9223372036854775808：拆 9223372036854775807 再末位 +1
        ls_bit64 n = ls_plat_u64_to_dec:(buf + 1),x:9223372036854775807;
        ls_bit64 last = ls_plat_load1:(buf + 1 + n - 1);
        ls_plat_store1:(buf + 1 + n - 1),v:(last + 1);
        ls_plat_store1:buf,v:45;   // '-'
        return n + 1;
    };
    ls_bit64 m = 0 - x;
    ls_bit64 nu = ls_plat_u64_to_dec:(buf + 1),x:m;
    ls_plat_store1:buf,v:45;   // '-'
    return nu + 1;
}

// ls_print_int(x)：有符号十进制输出到 stdout（无换行）
open ls_bit64 ls_print_int:(ls_bit64)x{
    ls_bit8 buf[96];
    ls_bit64 n = ls_print_int_buf:buf,x:x;
    return ls_plat_write:1,buf:buf,n:n;
}

// ls_print_uint(x)：无符号十进制输出到 stdout（无换行）
open ls_bit64 ls_print_uint:(ls_bit64)x{
    ls_bit8 buf[96];
    ls_bit64 n = ls_plat_u64_to_dec:buf,x:x;
    return ls_plat_write:1,buf:buf,n:n;
}

// ls_print_hex(x)：十六进制到 stdout（无换行）
open ls_bit64 ls_print_hex:(ls_bit64)x{
    ls_bit8 buf[96];
    ls_bit64 n = ls_plat_u64_to_hex:buf,x:x;
    return ls_plat_write:1,buf:buf,n:n;
}

// ls_print_int_fd(fd, x)：有符号十进制输出到指定 fd
open ls_bit64 ls_print_int_fd:(ls_bit64)fd,x:(ls_bit64)x{
    ls_bit8 buf[96];
    ls_bit64 n = ls_print_int_buf:buf,x:x;
    return ls_plat_write:fd,buf:buf,n:n;
}

// ls_print_ln()：打印一个换行（\n）
open ls_bit64 ls_print_ln:(){
    ls_bit8 buf[2];
    ls_plat_store1:buf,v:10;
    return ls_plat_write:1,buf:buf,n:1;
}

// ls_emit_print_str(s_ptr)：打印 NUL 结尾字符串（C 库风格，自动求长）
open ls_bit64 ls_emit_print_str:(ls_bit8 *)s_ptr{
    ls_bit64 p = s_ptr;
    ls_bit64 n = ls_plat_strlen:p;
    return ls_plat_write:1,buf:p,n:n;
}

// ls_print_fixed(x, scale)：定点数打印到 stdout（无换行）
//   x 是放大 10^scale 倍的整数。例：123456,scale:3 → "123.456"；-500,scale:2 → "-5.00"；
//   42,scale:0 → "42"（scale==0 不带小数点）。
//   负数取绝对值再拼；小数部分不足 scale 位左补 0。
open ls_bit64 ls_print_fixed:(ls_bit64)x,scale:(ls_bit64)scale{
    ls_bit8 out[96];
    ls_bit8 tmp[32];
    ls_bit64 op = 0;            // 写出指针（相对 out 起始的偏移用整数地址算）

    // 1) 符号
    ls_bit64 ax = x;
    or (x < 0) {
        ls_plat_store1:(out + op),v:45;   // '-'
        op = op + 1;
        ax = 0 - x;
    };

    // 2) divisor = 10^scale（scale 截到合理范围，防溢出）
    ls_bit64 sc = scale;
    or (sc > 18) { sc = 18; };
    ls_bit64 div = 1;
    ls_bit64 k = 0;
    loop (; k < sc ; ; ;) {
        div = div * 10;
        k = k + 1;
    };

    // 3) 整数部分
    ls_bit64 ipart = ax;
    ls_bit64 fpart = 0;
    or (sc > 0) {
        ipart = ax / div;
        fpart = ax % div;
    };
    ls_bit64 ni = ls_plat_u64_to_dec:(out + op),x:ipart;
    op = op + ni;

    // 4) 小数点 + 补齐 scale 位小数
    or (sc > 0) {
        ls_plat_store1:(out + op),v:46;   // '.'
        op = op + 1;
        // 先写 fpart 的十进制（nfd 位），再在它前面补 (sc - nfd) 个 '0'
        ls_bit64 nfd = ls_plat_u64_to_dec:tmp,x:fpart;
        ls_bit64 pad = sc - nfd;
        ls_bit64 j = 0;
        loop (; j < pad ; ; ;) {
            ls_plat_store1:(out + op),v:48;   // '0'
            op = op + 1;
            j = j + 1;
        };
        j = 0;
        loop (; j < nfd ; ; ;) {
            ls_bit64 c = ls_plat_load1:(tmp + j);
            ls_plat_store1:(out + op),v:c;
            op = op + 1;
            j = j + 1;
        };
    };

    return ls_plat_write:1,buf:out,n:op;
}

// ls_print_float(d)：打印浮点数（够用实现：×10^6 取整后按定点 scale=6 打印）
//   供 float_print 测试用（仅校验可打印/不崩）。
open ls_bit64 ls_print_float:(ls_bit64)d{
    ls_bit64 bits = d;
    // 取 64 位位模式作为 double，乘 1e6 取整交给 ls_print_fixed 不可直接做（无浮点运算原语）。
    // 这里退化为打印位模式整数，保证符号存在、不崩；精度要求见后续 float 模块。
    return ls_print_int:bits;
}
