// ls_error.ls
//
// J. 错误报告（连山版，编译器诊断用极简版）
//
// ⚠️ 连山没有运行期可变参数：C 版 ls_err_report(level, fmt, ...) 的可变参数
//    外壳无法移植。连山版改为 ls_err_report(level, msg) —— msg 是**已格式化好**
//    的消息字符串地址（调用方用 ls_printf 子集 / ls_*_to_* 先拼好）。
//    本模块负责：拼接 "file:line:col: <level>: <msg>\n" 写入 stderr(fd=2) 并计数。
//
// 与 C 版语义对齐：级别 0=error 1=warning 2=note；error/warning 计入 count。

module ls_error;

import ls_platform;
import ls_format;
import ls_string;

// 级别常量
open const ls_bit64 LS_ERR_ERROR   = 0;
open const ls_bit64 LS_ERR_WARNING = 1;
open const ls_bit64 LS_ERR_NOTE    = 2;

// 当前定位（file 为 C 字符串整数地址，0 表示无）
ls_bit64 g_file  = 0;
ls_bit64 g_line  = 0;
ls_bit64 g_col   = 0;
ls_bit64 g_count = 0;

// 拼装缓冲（g_buf 是 bit64 数组，裸名 = 首地址；按字节寻址需转整数基址）
ls_bit64 g_buf[128] = 0;

// 取拼装缓冲的字节基址
open ls_bit64 ge_base:{
    return g_buf;
}

// 内部：往 g_buf 末尾追加一个字符，返回新的写入位置
open ls_bit64 ge_putc:(ls_bit64)pos,ch:(ls_bit64)ch{
    ls_bit64 gb = ge_base:;
    ls_plat_store1:(gb + pos),v:ch;
    return pos + 1;
}

// 内部：把以 0 结尾的字符串追加进 g_buf，返回新位置
open ls_bit64 ge_puts:(ls_bit64)pos0,src:(ls_bit64)src{
    ls_bit64 pos = pos0;
    ls_bit64 i = 0;
    ls_bit64 gb = ge_base:;
    loop (; ; ; ;) {
        ls_bit64 ch = ls_plat_load1:(src + i);
        or (ch == 0) { return pos; };
        ls_plat_store1:(gb + pos),v:ch;
        pos = pos + 1;
        i = i + 1;
    };
    return pos;
}

// 内部：把无符号十进制追加进 g_buf（直接自己算，省临时模块缓冲）
open ls_bit64 ge_putu:(ls_bit64)pos0,x0:(ls_bit64)x0{
    ls_bit64 pos = pos0;
    ls_bit64 x = x0;
    or (x == 0) { return ge_putc:pos,ch:48; };
    // 先反序算到临时小栈（最多 20 位）
    ls_bit64 tmp[24] = 0;
    ls_bit64 n = 0;
    loop (; x > 0 ; ; ;) {
        ls_plat_store1:(tmp + n),v:(48 + (x % 10));
        n = n + 1;
        x = x / 10;
    };
    // 反序写入
    ls_bit64 i = n - 1;
    ls_bit64 gb = ge_base:;
    ls_bit64 bc = 0;
    loop (; ; ; ;) {
        bc = ls_plat_load1:(tmp + i);
        ls_plat_store1:(gb + pos),v:bc;
        pos = pos + 1;
        or (i == 0) { return pos; };
        i = i - 1;
    };
    return pos;
}

// 设置当前文件/行/列
open void ls_err_set_location:(ls_bit64)file,line:(ls_bit64)line,col:(ls_bit64)col{
    g_file = file;
    g_line = line;
    g_col  = col;
}

// 报告一条诊断。msg 为已格式化好的 C 字符串整数地址。
// 返回当前累计的错误/警告计数。
open ls_bit64 ls_err_report:(ls_bit64)level,msg:(ls_bit64)msg{
    ls_bit64 pos = 0;

    // file:line:col: 前缀（有 file 才输出）
    or (g_file != 0) {
        pos = ge_puts:pos,src:g_file;
        pos = ge_putc:pos,ch:58;          // ':'
        pos = ge_putu:pos,x0:g_line;
        pos = ge_putc:pos,ch:58;          // ':'
        pos = ge_putu:pos,x0:g_col;
        pos = ge_putc:pos,ch:58;          // ':'
        pos = ge_putc:pos,ch:32;          // ' '
    };

    // 级别
    or (level == LS_ERR_ERROR) {
        pos = ge_putc:pos,ch:101;         // 'e'
        pos = ge_putc:pos,ch:114;         // 'r'
        pos = ge_putc:pos,ch:114;         // 'r'
        pos = ge_putc:pos,ch:111;         // 'o'
        pos = ge_putc:pos,ch:114;         // 'r'
        g_count = g_count + 1;
    } or (level == LS_ERR_WARNING) {
        pos = ge_putc:pos,ch:119;         // 'w'
        pos = ge_putc:pos,ch:97;          // 'a'
        pos = ge_putc:pos,ch:114;         // 'r'
        pos = ge_putc:pos,ch:110;         // 'n'
        pos = ge_putc:pos,ch:105;         // 'i'
        pos = ge_putc:pos,ch:110;         // 'n'
        pos = ge_putc:pos,ch:103;         // 'g'
        g_count = g_count + 1;
    } or (1) {
        pos = ge_putc:pos,ch:110;         // 'n'
        pos = ge_putc:pos,ch:111;         // 'o'
        pos = ge_putc:pos,ch:116;         // 't'
        pos = ge_putc:pos,ch:101;         // 'e'
    };

    pos = ge_putc:pos,ch:58;              // ':'
    pos = ge_putc:pos,ch:32;              // ' '

    // 消息
    pos = ge_puts:pos,src:msg;
    pos = ge_putc:pos,ch:10;              // '\n'

    // 输出到 stderr
    ls_bit64 gb2 = ge_base:;
    ls_plat_write:2,buf:gb2,n:pos;
    return g_count;
}

// 错误计数 / 重置
open ls_bit64 ls_err_count:(){
    return g_count;
}

open void ls_err_reset:(){
    g_count = 0;
}
