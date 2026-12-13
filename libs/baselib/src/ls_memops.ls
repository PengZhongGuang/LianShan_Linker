// ls_mem.ls
//
// B'. 内存块操作（连山版）
// 平台库（libls_platform.lslib）已提供 memcpy/memmove/memset/memcmp/bzero。
// 本模块按 runtime 的 ls_* 命名封装，供需要 ls_memcpy / ls_memset 等
// 裸名接口的调用方（自举 lexer/parser/sema 等）经 lslib 调用。
//
// 命名：ls_memcpy / ls_memset / ls_memmove / ls_memcmp
// 返回：dst（与 C 版 runtime/mem.s 一致）

module ls_memops;

import ls_platform;

// 拷贝 n 字节 src → dst，返回 dst
open ls_bit64 ls_memcpy:(ls_bit64)dst,src:(ls_bit64)src,n:(ls_bit64)n{
    return ls_plat_memcpy:dst,src:src,n:n;
}

// 填充 n 字节为 c，返回 dst
open ls_bit64 ls_memset:(ls_bit64)dst,c:(ls_bit64)c,n:(ls_bit64)n{
    return ls_plat_memset:dst,c:c,n:n;
}

// 移动 n 字节（允许重叠），返回 dst
open ls_bit64 ls_memmove:(ls_bit64)dst,src:(ls_bit64)src,n:(ls_bit64)n{
    return ls_plat_memmove:dst,src:src,n:n;
}

// 比较 n 字节：相等返回 0
open ls_bit64 ls_memcmp:(ls_bit64)a,b:(ls_bit64)b,n:(ls_bit64)n{
    return ls_plat_memcmp:a,b:b,n:n;
}
