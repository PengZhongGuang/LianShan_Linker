// ls_file.ls
//
// L. 文件 IO（连山版）
// 平台库（libls_platform.lslib）已提供 open/read/write/close/lseek。
// 本模块按 runtime 的 ls_* 命名封装，供需要 ls_open / ls_read / ls_close
// 裸名接口的调用方（自举 lexer/parser/sema 等）经 lslib 调用。
//
// 返回：fd / 读取字节数 / 0；失败为负 errno（与 BSD 一致）。

module ls_file;

import ls_platform;

// 打开文件 → fd
open ls_bit64 ls_open:(ls_bit64)path,flags:(ls_bit64)flags,mode:(ls_bit64)mode{
    return ls_plat_open:path,flags:flags,mode:mode;
}

// 读取 → 实际读取字节数
open ls_bit64 ls_read:(ls_bit64)fd,buf:(ls_bit64)buf,len:(ls_bit64)len{
    return ls_plat_read:fd,buf:buf,n:len;
}

// 写出 → 实际写入字节数
open ls_bit64 ls_write:(ls_bit64)fd,buf:(ls_bit64)buf,len:(ls_bit64)len{
    return ls_plat_write:fd,buf:buf,n:len;
}

// 关闭 → 0
open ls_bit64 ls_close:(ls_bit64)fd{
    return ls_plat_close:fd;
}

// 定位 → 新偏移
open ls_bit64 ls_lseek:(ls_bit64)fd,off:(ls_bit64)off,whence:(ls_bit64)whence{
    return ls_plat_lseek:fd,off:off,whence:whence;
}
