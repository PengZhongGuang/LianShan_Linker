// src/linker_ls/ld_main.ls
// 链接器入口：解析 argv → 读 .o → 符号合并 → 布局 → 重定位 → 写可执行

module ld_main;

import mo_format;
import mo_reader;
import mo_symtab;
import mo_dylib;
import ld_layout;
import mo_reloc;
import mo_writer;
import ls_platform;



// ------------------------------------------------------------
// 参数解析结果
// ------------------------------------------------------------
open bitGroup LdOptions {
    ls_bit64 inputs;         // .o 路径数组（裸地址，坑：不能写成 ls_bit64 *inputs）
    ls_bit64 n_inputs;
    ls_bit64 out_ptr;
    ls_bit64 out_len;
    ls_bit64 verbose;

    // 2026-12-18 补齐：clang 风格参数 / -L -l / -U / -e / -v
    ls_bit64 libdirs;        // -L 目录数组（裸地址）
    ls_bit64 n_libdirs;
    ls_bit64 libnames;       // -l 库名数组（裸地址，存 "foo" 形式）
    ls_bit64 n_libnames;
    ls_bit64 undefs;         // -U 弱符号名数组（裸地址）
    ls_bit64 n_undefs;
    ls_bit64 entry_ptr;      // -e 入口符号名（0 = 默认 _start）
    ls_bit64 entry_len;
    ls_bit64 n_unknown;      // 不认识的 flag 数（非致命，verbose 打印）
    ls_bit64 libs;           // 解析出的库文件路径数组（-l 展开后）
    ls_bit64 n_libs;
    ls_bit64 lib_kinds;      // 每库 0=.a 1=.lslib（G1）
    ls_bit64 map_ptr;        // -map <file>（G13）
    ls_bit64 map_len;
}

open LdOptions *ld_opts_new:(){
    LdOptions *o = mo_rd_grow_one:512;
    o.inputs = mo_rd_alloc_p:(32 * 8);
    o.n_inputs = 0;
    o.out_ptr = 0;
    o.out_len = 0;
    o.verbose = 0;
    o.libdirs = mo_rd_alloc_p:(16 * 8);
    o.n_libdirs = 0;
    o.libnames = mo_rd_alloc_p:(32 * 8);
    o.n_libnames = 0;
    o.undefs = mo_rd_alloc_p:(32 * 8);
    o.n_undefs = 0;
    o.entry_ptr = 0;
    o.entry_len = 0;
    o.n_unknown = 0;
    o.libs = mo_rd_alloc_p:(32 * 8);
    o.n_libs = 0;
    o.lib_kinds = mo_rd_alloc_p:(32 * 8);
    o.map_ptr = 0;
    o.map_len = 0;
    return o;
}

// LdOptions 字段偏移（与上面 bitGroup 顺序一一对应；冒号语法下不能跨文件取址）
// 2026-12-18：新增字段全部接在原有 5 字段之后，旧偏移不变
open const ls_bit64 LD_OFF_VERBOSE    = 32;
open const ls_bit64 LD_OFF_DIRS      = 40;
open const ls_bit64 LD_OFF_NDIRS     = 48;
open const ls_bit64 LD_OFF_LIBNAMES  = 56;
open const ls_bit64 LD_OFF_NLIBNAMES = 64;
open const ls_bit64 LD_OFF_UNDEFS    = 72;
open const ls_bit64 LD_OFF_NUNDEFS   = 80;
open const ls_bit64 LD_OFF_ENTRY_PTR = 88;
open const ls_bit64 LD_OFF_ENTRY_LEN = 96;
open const ls_bit64 LD_OFF_NUNKNOWN  = 104;
open const ls_bit64 LD_OFF_LIBS      = 112;
open const ls_bit64 LD_OFF_NLIBS     = 120;
open const ls_bit64 LD_OFF_LIBKINDS  = 128;   // 0=.a，1=.lslib（G1，2026-12-18）
open const ls_bit64 LD_OFF_MAP_PTR   = 136;   // -map（G13，2026-12-18）
open const ls_bit64 LD_OFF_MAP_LEN   = 144;

// 解析：lsld in1.o in2.o ... -o out [-v]
open ls_bit64 ld_is_flag:(ls_bit64)arg,alen:(ls_bit64)alen,ch:(ls_bit64)ch{
    ls_bit64 r = 0;
    or (alen == 2) {
        ls_bit64 c0 = ls_plat_load1:arg;
        ls_bit64 c1 = ls_plat_load1:(arg + 1);
        or (c0 == 45) { or (c1 == ch) { r = 1; }; };
    };
    return r;
}

// 2026-12-20：判断路径是否以 ".lslib" 结尾（6 字符）
open ls_bit64 ld_ends_lslib:(ls_bit64)arg,alen:(ls_bit64)alen{
    or (alen < 6) { return 0; };
    ls_bit64 b = alen - 6;
    ls_bit64 c0 = ls_plat_load1:(arg + b);
    ls_bit64 c1 = ls_plat_load1:(arg + b + 1);
    ls_bit64 c2 = ls_plat_load1:(arg + b + 2);
    ls_bit64 c3 = ls_plat_load1:(arg + b + 3);
    ls_bit64 c4 = ls_plat_load1:(arg + b + 4);
    ls_bit64 c5 = ls_plat_load1:(arg + b + 5);
    or (c0 == 46 && c1 == 108 && c2 == 115 && c3 == 108 && c4 == 105 && c5 == 98) { return 1; };
    return 0;
}

open ls_bit64 ld_add_input:(LdOptions *)o,arg:(ls_bit64)arg{
    ls_plat_storeu64:(o.inputs + o.n_inputs * 8),v:arg;
    o.n_inputs = o.n_inputs + 1;
    return 0;
}

// 2026-12-18（G2/G4/G7）：处理 `-Wl,xxx,yyy,...`
//   -Wl,-e,_start        → 入口符号
//   -Wl,-U,_sym          → 弱白名单
//   -Wl,-L,dir / -Wl,-l,name
//   其余 -Wl, 项（-arch/-platform_version/-stack_size/-ld_classic/-rpath/...）静默忽略
//   返回 1 表示已识别（是 -Wl, 参数）
open ls_bit64 ld_wl_seg_end:(ls_bit64)arg,alen:(ls_bit64)alen,s:(ls_bit64)s{
    ls_bit64 e = s;
    // 找第一个逗号或结尾；无 break 语言 → 用 found 标记
    ls_bit64 found = 0;
    loop (; e < alen && found == 0 ; ; ;) {
        ls_bit64 cc = ls_plat_load1:(arg + e);
        or (cc == 44) { found = 1; };
        or (found == 0) { e = e + 1; };
    };
    return e;
}

open ls_bit64 ld_wl_take:(ls_bit64)opt,arg:(ls_bit64)arg,seg_e:(ls_bit64)seg_e,alen:(ls_bit64)alen,slot_ptr:(ls_bit64)slot_ptr,slot_cnt_ptr:(ls_bit64)slot_cnt_ptr,cap:(ls_bit64)cap,as_entry:(ls_bit64)as_entry{
    ls_bit64 np = seg_e + 1;
    or (np >= alen) { return 0; };
    ls_bit64 ne = ld_wl_seg_end:arg,alen:alen,s:np;
    ls_bit64 nlen = ne - np;
    or (nlen == 0) { return 0; };
    or (as_entry == 1) {
        ls_plat_storeu64:(opt + 88),v:(arg + np);
        ls_plat_storeu64:(opt + 96),v:nlen;
        return 1;
    };
    ls_bit64 cnt = ls_plat_loadu64:slot_cnt_ptr;
    or (cnt >= cap) { return 0; };
    ls_bit64 cp = mo_rd_alloc_copy:(arg + np),n:nlen;
    ls_plat_storeu64:(slot_ptr + cnt * 8),v:cp;
    ls_plat_storeu64:slot_cnt_ptr,v:(cnt + 1);
    return 1;
}

open ls_bit64 ld_wl_flag:(ls_bit64)opt,arg:(ls_bit64)arg,alen:(ls_bit64)alen{
    or (alen < 4) { return 0; };
    ls_bit64 c0 = ls_plat_load1:arg;
    ls_bit64 c1 = ls_plat_load1:(arg + 1);
    ls_bit64 c2 = ls_plat_load1:(arg + 2);
    ls_bit64 c3 = ls_plat_load1:(arg + 3);
    or (c0 != 45 || c1 != 87 || c2 != 108 || c3 != 44) { return 0; };

    ls_bit64 pos = 4;
    ls_bit64 done = 0;
    loop (; pos <= alen && done == 0 ; ; ;) {
        ls_bit64 e = ld_wl_seg_end:arg,alen:alen,s:pos;
        ls_bit64 slen = e - pos;
        or (slen == 2) {
            ls_bit64 s0 = ls_plat_load1:(arg + pos);
            ls_bit64 s1 = ls_plat_load1:(arg + pos + 1);
            or (s0 == 45 && s1 == 101) {    // -e
                ls_bit64 unused_e = ld_wl_take:opt,arg:arg,seg_e:e,alen:alen,slot_ptr:0,slot_cnt_ptr:0,cap:0,as_entry:1;
            };
            or (s0 == 45 && s1 == 85) {    // -U
                ls_bit64 uptr = ls_plat_loadu64:(opt + 72);
                ls_bit64 uc = ls_plat_loadu64:(opt + 80);
                ls_bit64 unused_u = ld_wl_take:opt,arg:arg,seg_e:e,alen:alen,slot_ptr:uptr,slot_cnt_ptr:(opt + 80),cap:32,as_entry:0;
            };
            or (s0 == 45 && s1 == 76) {    // -L
                ls_bit64 dptr = ls_plat_loadu64:(opt + 40);
                ls_bit64 dc = ls_plat_loadu64:(opt + 48);
                ls_bit64 unused_d = ld_wl_take:opt,arg:arg,seg_e:e,alen:alen,slot_ptr:dptr,slot_cnt_ptr:(opt + 48),cap:16,as_entry:0;
            };
            or (s0 == 45 && s1 == 108) {   // -l
                ls_bit64 lptr = ls_plat_loadu64:(opt + 56);
                ls_bit64 lc = ls_plat_loadu64:(opt + 64);
                ls_bit64 unused_l = ld_wl_take:opt,arg:arg,seg_e:e,alen:alen,slot_ptr:lptr,slot_cnt_ptr:(opt + 64),cap:32,as_entry:0;
            };
        };
        // -map（-Wl,-map,<file>）→ 记到 opt+136/144
        or (slen == 4) {
            ls_bit64 t0 = ls_plat_load1:(arg + pos);
            ls_bit64 t1 = ls_plat_load1:(arg + pos + 1);
            ls_bit64 t2 = ls_plat_load1:(arg + pos + 2);
            ls_bit64 t3 = ls_plat_load1:(arg + pos + 3);
            or (t0 == 45 && t1 == 109 && t2 == 97 && t3 == 112) {
                ls_bit64 mup = e + 1;
                or (mup < alen) {
                    ls_bit64 mne = ld_wl_seg_end:arg,alen:alen,s:mup;
                    ls_bit64 mlen = mne - mup;
                    or (mlen > 0) {
                        ls_bit64 mcp = mo_rd_alloc_copy:(arg + mup),n:mlen;
                        ls_plat_storeu64:(opt + 136),v:mcp;
                        ls_plat_storeu64:(opt + 144),v:mlen;
                    };
                };
            };
        };
        or (e >= alen) { done = 1; };
        or (e < alen) { pos = e + 1; };
    };
    return 1;
}

open ls_bit64 ld_parse_body:(ls_bit64)o0,argc:(ls_bit64)argc,argv:(ls_bit64)argv,i0:(ls_bit64)i0{
    // ⚠ 编译器 bug（2026-11-07）：结构体指针**形参**会被当成符号地址
    //    （生成 `movq $_mo_load_at, %rax`）→ 形参一律用 ls_bit64 收地址
    ls_bit64 opt = o0;
    // 坑：直接调 ld_load_at(opt,0) 会被编成 `movq $_mo_load_at, %rax`
    //     → 用平台层裸 load
    ls_bit64 inputs_ptr = ls_plat_loadu64:(opt + 0);
    ls_bit64 n_in = ls_plat_loadu64:(opt + 8);
    // 2026-12-18：改用 手写 i 扫描（不再用 nleft 计数）
    //   旧写法用 nleft，配合分支内 i=i+1 时编译器对自增后的 i 读不到新值
    //   → -o 的实参又被当输入。改成"先决定本参数要不要吃下一个，再统一 i+=1"。
    ls_bit64 i = i0;
    ls_bit64 has_extra = 0;      // 本参数会吃掉要另一个 argv（-o/-L/-l/-U/-e 后置空格形式）
    loop (; i < argc ; ; ;) {
        ls_bit64 arg = mo_rd_argv:argv,i:i;
        or (arg == 0) { return 0; };
        ls_bit64 alen = mo_rd_strlen:arg;
        has_extra = 0;
        or ((ld_is_flag:arg,alen:alen,ch:111) == 1) {          // -o
            ls_bit64 oi = i + 1;
            or (oi < argc) {
                ls_bit64 op = mo_rd_argv:argv,i:oi;
                ls_bit64 opl = mo_rd_strlen:op;
                ls_plat_storeu64:(opt + 16),v:op;
                ls_plat_storeu64:(opt + 24),v:opl;
            };
            has_extra = 1;
        };
        or ((ld_is_flag:arg,alen:alen,ch:118) == 1) {          // -v
            ls_plat_storeu64:(opt + 32),v:1;
        };
        // ===== 2026-12-18 补齐：clang 风格参数（G2）=====
        or (alen > 0 && (ls_plat_load1:arg) == 45) {
            ls_bit64 handled = 0;
            // -L dir  /  -Ldir
            or (alen >= 2 && (ls_plat_load1:(arg + 1)) == 76) {
                handled = 1;
                ls_bit64 d = 0;
                or (alen > 2) { d = arg + 2; };
                or (alen == 2) {
                    ls_bit64 di = i + 1;
                    or (di < argc) { d = mo_rd_argv:argv,i:di; };
                    has_extra = 1;
                };
                or (d != 0) {
                    ls_bit64 tl = mo_rd_strlen:d;
                    or (tl == 0) { d = 0; };
                    or (d != 0) {
                        ls_bit64 nd = ls_plat_loadu64:(opt + 48);
                        or (nd < 16) {
                            ls_bit64 dbase = ls_plat_loadu64:(opt + 40);
                            ls_plat_storeu64:(dbase + nd * 8),v:d;
                            ls_plat_storeu64:(opt + 48),v:(nd + 1);
                        };
                    };
                };
            };
            // -lname  /  -l name
            or (handled == 0 && alen >= 2 && (ls_plat_load1:(arg + 1)) == 108) {
                handled = 1;
                ls_bit64 ln = 0;
                or (alen > 2) { ln = arg + 2; };
                or (alen == 2) {
                    ls_bit64 li = i + 1;
                    or (li < argc) { ln = mo_rd_argv:argv,i:li; };
                    has_extra = 1;
                };
                or (ln != 0) {
                    ls_bit64 nl = mo_rd_strlen:ln;
                    or (nl > 0) {
                        ls_bit64 nnl = ls_plat_loadu64:(opt + 64);
                        or (nnl < 32) {
                            ls_bit64 lbase = ls_plat_loadu64:(opt + 56);
                            ls_plat_storeu64:(lbase + nnl * 8),v:ln;
                            ls_plat_storeu64:(opt + 64),v:(nnl + 1);
                        };
                    };
                };
            };
            // -U sym  /  -Usym   (弱符号白名单)
            or (handled == 0 && alen >= 2 && (ls_plat_load1:(arg + 1)) == 85) {
                handled = 1;
                ls_bit64 un = 0;
                or (alen > 2) { un = arg + 2; };
                or (alen == 2) {
                    ls_bit64 ui = i + 1;
                    or (ui < argc) { un = mo_rd_argv:argv,i:ui; };
                    has_extra = 1;
                };
                or (un != 0) {
                    ls_bit64 ul = mo_rd_strlen:un;
                    or (ul > 0) {
                        ls_bit64 nu = ls_plat_loadu64:(opt + 80);
                        or (nu < 32) {
                            ls_bit64 ubase = ls_plat_loadu64:(opt + 72);
                            ls_plat_storeu64:(ubase + nu * 8),v:un;
                            ls_plat_storeu64:(opt + 80),v:(nu + 1);
                        };
                    };
                };
            };
            // -e sym  /  -esym   (入口符号)
            or (handled == 0 && alen >= 2 && (ls_plat_load1:(arg + 1)) == 101) {
                handled = 1;
                ls_bit64 en = 0;
                or (alen > 2) { en = arg + 2; };
                or (alen == 2) {
                    ls_bit64 ei = i + 1;
                    or (ei < argc) { en = mo_rd_argv:argv,i:ei; };
                    has_extra = 1;
                };
                or (en != 0) {
                    ls_plat_storeu64:(opt + 88),v:en;
                    ls_bit64 enl = mo_rd_strlen:en;
                    ls_plat_storeu64:(opt + 96),v:enl;
                };
            };
            // -map <file> / -mapfile（G13，2026-12-18）
            or (handled == 0 && alen >= 4 && (ls_plat_load1:(arg + 1)) == 109 && (ls_plat_load1:(arg + 2)) == 97 && (ls_plat_load1:(arg + 3)) == 112) {
                handled = 1;
                ls_bit64 mp = 0;
                or (alen > 4) { mp = arg + 4; };
                or (alen == 4) {
                    ls_bit64 mi = i + 1;
                    or (mi < argc) { mp = mo_rd_argv:argv,i:mi; };
                    has_extra = 1;
                };
                or (mp != 0) {
                    ls_plat_storeu64:(opt + 136),v:mp;
                    ls_bit64 ml = mo_rd_strlen:mp;
                    ls_plat_storeu64:(opt + 144),v:ml;
                };
            };
            // -Wl,...（G2/G4/G7）：-e / -U / -L / -l 提取；其余忽略
            or (handled == 0 && (ld_wl_flag:opt,arg:arg,alen:alen) == 1) {
                handled = 1;
                ls_bit64 nu2a = ls_plat_loadu64:(opt + 104);
                ls_plat_storeu64:(opt + 104),v:(nu2a + 1);
            };
            // 其他 flag（-arch / -x86_64 / -nostartfiles / -platform_version 等）
            //   全部静默忽略；计入 n_unknown 供 -v 报告（G2）
            or (handled == 0) {
                ls_bit64 nu2 = ls_plat_loadu64:(opt + 104);
                ls_plat_storeu64:(opt + 104),v:(nu2 + 1);
            };
        };
        or (alen > 0 && (ls_plat_load1:arg) != 45) {
            // 2026-12-20：位置上直接给 .lslib → 当库处理（libs + kind=1），
            //   不能进 obj 池（当 .o 读会丢 __stubs/__got/__LSLIB 镜像 → 运行 SIGBUS）
            ls_bit64 is_lslib = ld_ends_lslib:arg,alen:alen;
            or (is_lslib == 1) {
                ls_bit64 pls = ls_plat_loadu64:(opt + 112);
                ls_bit64 nls = ls_plat_loadu64:(opt + 120);
                ls_bit64 pks = ls_plat_loadu64:(opt + 128);
                ls_plat_storeu64:(pls + nls * 8),v:arg;
                ls_plat_storeu64:(pks + nls * 8),v:1;
                nls = nls + 1;
                ls_plat_storeu64:(opt + 120),v:nls;
            };
            or (is_lslib == 0) {
                ls_plat_storeu64:(inputs_ptr + n_in * 8),v:arg;
                n_in = n_in + 1;
                ls_plat_storeu64:(opt + 8),v:n_in;
            };
        };
        // 吃掉了下一个 argv 的话多跳一格，否则只跳自己
        or (has_extra == 1) {
            i = i + 2;
        };
        or (has_extra == 0) {
            i = i + 1;
        };
    };
    return 0;
}

open ls_bit64 ld_join_path:(ls_bit64)dir,dir_len:(ls_bit64)dir_len,base:(ls_bit64)base,base_len:(ls_bit64)base_len,out:(ls_bit64)out{
    ls_bit64 k = 0;
    loop (; k < dir_len ; k = k + 1; ;) {
        ls_bit64 dc = ls_plat_load1:(dir + k);
        ls_plat_store1:(out + k),v:dc;
    };
    ls_bit64 need_sep = 1;
    or (dir_len == 0) { need_sep = 0; };
    ls_bit64 lastc = ls_plat_load1:(dir + dir_len - 1);
    or (lastc == 47) { need_sep = 0; };
    or (need_sep == 1) {
        ls_plat_store1:(out + k),v:47;
        k = k + 1;
    };
    ls_bit64 j = 0;
    loop (; j < base_len ; j = j + 1; ;) {
        ls_bit64 bc = ls_plat_load1:(base + j);
        ls_plat_store1:(out + k),v:bc;
        k = k + 1;
    };
    ls_plat_store1:(out + k),v:0;
    return k;
}

// 拼 lib<name><sfx> 到 buf（返回长度）
//   sfx_kind: 0=".a" 1=".lslib"（连山不允许把字符串字面量当 ls_bit64 实参，
//   所以用整数选后缀）
open ls_bit64 ld_mkname:(ls_bit64)name,name_len:(ls_bit64)name_len,sfx_kind:(ls_bit64)sfx_kind,out:(ls_bit64)out{
    ls_plat_store1:out,v:108;
    ls_plat_store1:(out + 1),v:105;
    ls_plat_store1:(out + 2),v:98;
    ls_bit64 k = 3;
    ls_bit64 j = 0;
    loop (; j < name_len ; j = j + 1; ;) {
        ls_bit64 nc = ls_plat_load1:(name + j);
        ls_plat_store1:(out + k),v:nc;
        k = k + 1;
    };
    ls_plat_store1:(out + k),v:46;
    k = k + 1;
    or (sfx_kind == 1) {
        ls_plat_store1:(out + k),v:108;
        ls_plat_store1:(out + k + 1),v:115;
        ls_plat_store1:(out + k + 2),v:108;
        ls_plat_store1:(out + k + 3),v:105;
        ls_plat_store1:(out + k + 4),v:98;
        k = k + 5;
    };
    or (sfx_kind == 0) {
        ls_plat_store1:(out + k),v:97;
        k = k + 1;
    };
    ls_plat_store1:(out + k),v:0;
    return k;
}

// 该路径文件是否存在（open 成功即算）
open ls_bit64 ld_file_exists:(ls_bit64)path{
    ls_bit64 fd = ls_plat_open:path,flags:0,mode:0;
    // ls_bit64 无符号：fd < 0 恒假（铁律 #9）。ls_plat_open 失败返回 -2（高位全 1），
    // 成功返回小非负 fd。判「负」用 fd 是否大于一个大阈值。
    or (fd > 1000000) { return 0; };
    ls_plat_close:fd;
    return 1;
}

// 展开所有 -l：把命中的库文件路径写进 opt.libs；返回 1 成功 / 0 有库找不到
open ls_bit64 ld_resolve_libs:(ls_bit64)opt{
    ls_bit64 nl = ls_plat_loadu64:(opt + LD_OFF_NLIBNAMES);
    or (nl == 0) { return 1; };
    ls_bit64 nd = ls_plat_loadu64:(opt + LD_OFF_NDIRS);
    or (nd == 0) {
        mo_rd_print_cstr:"lsld: -l without -L (no library dir)\n";
        return 0;
    };
    ls_bit64 libs = ls_plat_loadu64:(opt + LD_OFF_LIBS);
    ls_bit64 kinds = ls_plat_loadu64:(opt + LD_OFF_LIBKINDS);
    ls_bit64 n_libs = ls_plat_loadu64:(opt + LD_OFF_NLIBS);
    ls_bit64 i = 0;
    loop (; i < nl ; i = i + 1; ;) {
        ls_bit64 lns = ls_plat_loadu64:(opt + LD_OFF_LIBNAMES);
        ls_bit64 nm = ls_plat_loadu64:(lns + i * 8);
        ls_bit64 nm_len = mo_rd_strlen:nm;
        ls_bit64 found = 0;
        ls_bit64 di = 0;
        loop (; di < nd && found == 0 ; di = di + 1; ;) {
            ls_bit64 dds = ls_plat_loadu64:(opt + LD_OFF_DIRS);
            ls_bit64 dir = ls_plat_loadu64:(dds + di * 8);
            ls_bit64 dir_len = mo_rd_strlen:dir;
            // 试 .a 然后 .lslib
            ls_bit64 sbuf = mo_rd_grow_one:(dir_len + nm_len + 32);
            ls_bit64 nlen = ld_mkname:nm,name_len:nm_len,sfx_kind:0,out:sbuf;
            ls_bit64 path = mo_rd_grow_one:(dir_len + nm_len + 24);
            ld_join_path:dir,dir_len:dir_len,base:sbuf,base_len:nlen,out:path;
            or (ld_file_exists:path) {
                ls_plat_storeu64:(libs + n_libs * 8),v:path;
                ls_plat_storeu64:(kinds + n_libs * 8),v:0;
                n_libs = n_libs + 1;
                found = 1;
            };
            or (found == 0) {
                nlen = ld_mkname:nm,name_len:nm_len,sfx_kind:1,out:sbuf;
                ld_join_path:dir,dir_len:dir_len,base:sbuf,base_len:nlen,out:path;
                or (ld_file_exists:path) {
                    ls_plat_storeu64:(libs + n_libs * 8),v:path;
                    ls_plat_storeu64:(kinds + n_libs * 8),v:1;
                    n_libs = n_libs + 1;
                    found = 1;
                };
            };
        };
        or (found == 0) {
            mo_rd_print_cstr:"lsld: cannot find -l";
            mo_rd_print:nm,n:nm_len;
            mo_rd_print_cstr:"\n";
            return 0;
        };
    };
    ls_plat_storeu64:(opt + LD_OFF_NLIBS),v:n_libs;
    return 1;
}


// ============================================================
// G13（2026-12-18）：-map <file> 链接映射输出
//   格式：
//     # lsld map
//     entry <name> 0x<addr>
//     <addr> T <name>
//     <addr> U <name>     (weak-undef)
//   符号按 name 排序（简单插入排序的稳定性不重要，用 n^2 选择即可）
// ============================================================

// 把 v 写成 "0x" + 小写十六进制到 out（返回长度）
open ls_bit64 ld_hex:(ls_bit64)v,out:(ls_bit64)out{
    ls_bit64 digits = 0;
    ls_bit64 t = v;
    loop (; t > 0 ; t = t >> 4; ;) { digits = digits + 1; };
    or (digits == 0) { digits = 1; };
    ls_plat_store1:out,v:48;
    ls_plat_store1:(out + 1),v:120;
    ls_bit64 i = 0;
    loop (; i < digits ; i = i + 1; ;) {
        ls_bit64 sh = (digits - 1 - i) * 4;
        ls_bit64 d = (v >> sh) & 15;
        ls_bit64 ch = 48 + d;
        or (d >= 10) { ch = 87 + d; };    // 'a' - 10 = 87
        ls_plat_store1:(out + 2 + i),v:ch;
    };
    return digits + 2;
}

// 把符号表写成 map 文本到 buf（返回总长度；不足时截断）
//   syms 里 kind: 1=global defined, 3=weak-undef
open ls_bit64 ld_map_text:(SymSoA *)syms,tv:(ls_bit64)tv,dv:(ls_bit64)dv,eo:(ls_bit64)eo,out:(ls_bit64)out,cap:(ls_bit64)cap{
    ls_bit64 n = 0;
    // header
    ls_bit64 k = 0;
    ls_bit64 p = 0;
    ls_bit64 hdr = "# lsld map\n";
    loop (; p < 11 ; p = p + 1; ;) {
        ls_bit64 hc = ls_plat_load1:(hdr + p);
        ls_plat_store1:(out + n),v:hc;
        n = n + 1;
    };
    // 段（text/data/entry）
    //   text vmaddr
    ls_bit64 s = 0;
    loop (; s < 3 ; s = s + 1; ;) {
        ls_bit64 lbl = 0;
        ls_bit64 ln = 0;
        or (s == 0) { lbl = "# text "; ln = 7; };
        or (s == 1) { lbl = "# data "; ln = 7; };
        or (s == 2) { lbl = "# entry "; ln = 8; };
        ls_bit64 j = 0;
        loop (; j < ln ; j = j + 1; ;) {
            ls_bit64 lc = ls_plat_load1:(lbl + j);
            ls_plat_store1:(out + n),v:lc;
            n = n + 1;
        };
        ls_bit64 av = 0;
        or (s == 0) { av = tv; };
        or (s == 1) { av = dv; };
        or (s == 2) { av = eo; };
        ls_bit64 hl = ld_hex:av,out:(out + n);
        n = n + hl;
        ls_plat_store1:(out + n),v:10;
        n = n + 1;
    };
    // 逐符号：<addr> <T/U> <name>
    ls_bit64 i = 0;
    loop (; i < syms.n_syms && n + 64 < cap ; ; ;) {
        ls_bit64 sk = mo_load_at:syms.kind,i:i;
        ls_bit64 snp = mo_load_at:syms.name_ptr,i:i;
        ls_bit64 snl = mo_load_at:syms.name_len,i:i;
        or (sk == 1 || sk == 3) {
            ls_bit64 oaa = mo_load_at:syms.out_addr,i:i;
            ls_bit64 ov = ld_hex:oaa,out:(out + n);
            n = n + ov;
            ls_plat_store1:(out + n),v:32;
            n = n + 1;
            ls_bit64 tc = 84;
            or (sk == 3) { tc = 85; };
            ls_plat_store1:(out + n),v:tc;
            n = n + 1;
            ls_plat_store1:(out + n),v:32;
            n = n + 1;
            ls_bit64 nj = 0;
            loop (; nj < snl && n + 1 < cap ; nj = nj + 1 ; ;) {
                ls_bit64 sc = ls_plat_load1:(snp + nj);
                ls_plat_store1:(out + n),v:sc;
                n = n + 1;
            };
            ls_plat_store1:(out + n),v:10;
            n = n + 1;
        };
        i = i + 1;
    };
    return n;
}

open ls_bit64 ld_write_map:(ls_bit64)path,path_len:(ls_bit64)path_len,syms:(SymSoA *)syms,tv:(ls_bit64)tv,dv:(ls_bit64)dv,eo:(ls_bit64)eo{
    ls_bit64 fd = mo_rd_open:path,f:0x601,m:420;
    or (fd > 1000000) { return 0; };
    ls_bit64 cap = 1024 * 1024;
    ls_bit64 buf = mo_rd_grow_one:(cap + 64);
    ls_bit64 n = ld_map_text:syms,tv:tv,dv:dv,eo:eo,out:buf,cap:cap;
    mo_rd_write:fd,buf:buf,n:n;
    mo_rd_close:fd;
    return 1;
}

open ls_bit64 lsld_main:(ls_bit64)argc,argv:(ls_bit64)argv,envp:(ls_bit64)envp{
    mo_rd_arena_init:268435456;

    LdOptions *opt = ld_opts_new:;
    // 坑：4 参包装函数会被编译器错误内联（i 初值丢失）→ 直接调 body
    ls_bit64 opt_addr = opt;
    ld_parse_body:opt_addr,argc:argc,argv:argv,i0:1;

    // 2026-12-18：先展开 -l（-L 目录+库名 → 文件路径）
    or ((ld_resolve_libs:opt_addr) == 0) {
        mo_rd_print_cstr:"lsld: library resolve failed\n";
        return 1;
    };
    or (opt.n_inputs == 0 && opt.n_libs == 0) {
        mo_rd_print_cstr:"usage: lsld <obj...> -o <out> [-v] [-L dir] [-l name] [-U sym] [-e entry]\n";
        return 1;
    };
    or (opt.out_ptr == 0) {
        mo_rd_print_cstr:"lsld: missing -o\n";
        return 1;
    };

    // 1. 读所有 .o（先 -l 解析出的库，再位置上给的输入）
    MoObjSoA *objs = mo_objs_new:8;
    ls_bit64 i = 0;
    loop (; i < opt.n_inputs ; ; ;) {
        ls_bit64 p = ls_plat_loadu64:(opt.inputs + i * 8);
            ls_bit64 pl = mo_rd_strlen:p;
        or ((mo_read_obj:objs,path_ptr:p,path_len:pl) == 0) {
            mo_rd_print_cstr:"lsld: read_obj failed\n";
            return 1;
        };
        i = i + 1;
    };
    ls_bit64 li = 0;
    loop (; li < opt.n_libs ; ; ;) {
        ls_bit64 lp = ls_plat_loadu64:(opt.libs + li * 8);
        ls_bit64 lpl = mo_rd_strlen:lp;
        ls_bit64 lk = ls_plat_loadu64:(opt.lib_kinds + li * 8);
        // G1（2026-12-18）：.lslib 不进 obj 池（不做布局），改由 mo_dylib_merge
        //   在符号阶段贡献导出符号；只有 .a 才当 obj 读
        or (lk == 0) {
            or ((mo_read_obj:objs,path_ptr:lp,path_len:lpl) == 0) {
                mo_rd_print_cstr:"lsld: read_obj(lib) failed\n";
                return 1;
            };
        };
        li = li + 1;
    };

    // 2. 符号合并
    SymSoA *syms = sym_new:;
    or ((sym_merge_all:objs,syms:syms) == 0) {
        mo_rd_print_cstr:"lsld: sym_merge failed\n";
        return 1;
    };
    // 2.5 G1：把 .lslib 的导出符号并进符号表（只收名字；地址留给 sym_assign_addrs）
    //     G1c：按 .lslib 出现顺序编号 img_ord，符号 obj_idx = (0-1) - img_ord
    ls_bit64 di2 = 0;
    ls_bit64 img_ord = 0;
    loop (; di2 < opt.n_libs ; ; ;) {
        ls_bit64 dlp = ls_plat_loadu64:(opt.libs + di2 * 8);
        ls_bit64 dlpl = mo_rd_strlen:dlp;
        ls_bit64 dlk = ls_plat_loadu64:(opt.lib_kinds + di2 * 8);
        or (dlk == 1) {
            ls_bit64 drc = mo_dylib_merge:syms,path_ptr:dlp,path_len:dlpl,img_idx:img_ord;
            or (opt.verbose == 1 && drc == 1) {
                mo_rd_print_cstr:"lsld: dylib ";
                mo_rd_print:dlp,n:dlpl;
                mo_rd_print_cstr:"\n";
            };
            img_ord = img_ord + 1;
        };
        di2 = di2 + 1;
    };
    // 3. 弱符号白名单（-U）：未定义但白名单里的放行（地址 0，调用即崩）
    WeakSoA *weak = weak_new:;
    ls_bit64 ui = 0;
    loop (; ui < opt.n_undefs ; ; ;) {
        ls_bit64 un = ls_plat_loadu64:(opt.undefs + ui * 8);
        ls_bit64 unl = mo_rd_strlen:un;
        weak_add:weak,name_ptr:un,name_len:unl;
        ui = ui + 1;
    };
    // 3.3 ctor 边界合成（2026-12-18）：C 的 __mod_init_func → __ls_ctor，
    //    但 C 的 .o 没有 __ls_ctor_begin/end → 合成一对（有真定义就不动）
    //    必须在 sym_check_undef 之前做（免得被判成 weak-undef）
    ls_bit64 _cbp = "__ls_ctor_begin";
    ls_bit64 _cbl = 15;
    ls_bit64 _cep = "__ls_ctor_end";
    ls_bit64 _cel = 13;
    sym_synth_ctor_bounds:syms,bptr:_cbp,blen:_cbl,eptr:_cep,elen:_cel;

    // 3.32（2026-12-19 重名问题·函数体指纹）：
    //   把每个 .o 的 __lsfinger 段读进 FpSoA，再对 syms 里每个全局定义做「同名+指纹」比对
    //   同指纹（连山 import 复制函数实体）= 同义 → 放行；同名不同体 → 报错拒绝。
    FpSoA *fps = fp_new:;
    ls_bit64 fpoi = 0;
    loop (; fpoi < objs.n_objs ; ; ;) {
        ls_bit64 foff = ls_plat_loadu64:(objs.ls_fp + fpoi * 8);
        ls_bit64 fsz  = ls_plat_loadu64:(objs.ls_fp_size + fpoi * 8);
        or (foff != 0 && fsz != 0) {
            ls_bit64 fbuf = ls_plat_loadu64:(objs.bytes + fpoi * 8);
            fp_load_obj:fps,buf:fbuf,foff:foff,fsize:fsz,oi:fpoi;
        };
        fpoi = fpoi + 1;
    };
    ls_bit64 fck = fp_check_syms:fps,syms:syms;
    or (fck == 0) {
        mo_rd_print_cstr:"lsld: 同名不同体（函数体指纹不一致）\n";
        return 1;
    };

    or ((sym_check_undef:syms) == 0) {
        mo_rd_print_cstr:"lsld: undefined symbols\n";
        return 1;
    };
    // G8（2026-12-18）：-v 时把 weak-undef 符号名逐个打出来
    or (opt.verbose == 1) {
        ls_bit64 wvi = 0;
        loop (; wvi < syms.n_syms ; ; ;) {
            ls_bit64 wvk = mo_load_at:syms.kind,i:wvi;
            or (wvk == 3) {
                ls_bit64 wnp = mo_load_at:syms.name_ptr,i:wvi;
                ls_bit64 wnl = mo_load_at:syms.name_len,i:wvi;
                mo_rd_print_cstr:"lsld:   weak-undef ";
                mo_rd_print:wnp,n:wnl;
                mo_rd_print_cstr:"\n";
            };
            wvi = wvi + 1;
        };
    };

    // 4. 找入口（-e 指定，默认 _start）
    ls_bit64 _sname = "_start";
    ls_bit64 _slen = 6;
    or (opt.entry_ptr != 0) {
        _sname = opt.entry_ptr;
        _slen = opt.entry_len;
    };
    ls_bit64 start_idx = sym_find_defined:syms,name_ptr:_sname,name_len:_slen;
    or (opt.verbose == 1) {
        mo_rd_print_cstr:"lsld: ignored flags=";
        mo_rd_print_int:opt.n_unknown;
        mo_rd_print_cstr:"\n";
        mo_rd_print_cstr:"lsld: start_idx=";
        mo_rd_print_int:start_idx;
        mo_rd_print_cstr:"\n";
    };
    or (start_idx == (0 - 1)) {
        mo_rd_print_cstr:"lsld: no entry symbol (";
        mo_rd_print:_sname,n:_slen;
        mo_rd_print_cstr:")\n";
        return 1;
    };

    // 3.4 common 解析（2026-12-18）：有真定义的同名 common 降级成 undef
    sym_common_resolve:syms;

    // 3.5 GOT 预扫（2026-12-18）：给 GOT_LOAD/GOT 引用的符号分槽
    ls_bit64 got_n = rel_got_scan:objs,syms:syms;

    // 4. 段布局
    LdLayout *l = ld_new:;
    or ((ld_build:l,objs:objs,syms:syms,got_n:got_n) == 0) {
        mo_rd_print_cstr:"lsld: layout failed\n";
        return 1;
    };

    // 4.5 G1c（2026-12-18）：多 .lslib 镜像
    //   每个 kind==1 的库读全文件进 buf；镜像 vmaddr 从 __DATA 末尾往后排（按页对齐）
    ImgSoA *itab = img_new:;
    ls_bit64 img_base = l.data_vmaddr + ((l.data_size + MO_PAGE_SIZE - 1) & (0 - MO_PAGE_SIZE));
    ls_bit64 img_cur = 0;
    ls_bit64 img_i = 0;
    loop (; img_i < opt.n_libs ; ; ;) {
        ls_bit64 ik = ls_plat_loadu64:(opt.lib_kinds + img_i * 8);
        or (ik == 1) {
            ls_bit64 ip = ls_plat_loadu64:(opt.libs + img_i * 8);
            ls_bit64 ipl = mo_rd_strlen:ip;
            ls_bit64 isz = mo_rd_alloc_p:8;
            ls_bit64 irc = mo_rd_dylib_image_info:ip,path_len:ipl,out_len_ptr:isz;
            or (irc == 1) {
                ls_bit64 isize = ls_plat_loadu64:isz;
                ls_bit64 ifd = mo_rd_open:ip,f:0,m:0;
                ls_bit64 ifsz = ls_plat_lseek:ifd,off:0,whence:2;
                ls_plat_lseek:ifd,off:0,whence:0;
                ls_bit64 ibuf = mo_alloc_file:ifsz;
                ls_bit64 irdn = ls_read:ifd,buf:ibuf,n:(ifsz + 64);
                mo_rd_close:ifd;
                or (irdn >= 32) {
                    ls_bit64 iadd = img_add:itab,vm:(img_base + img_cur),sz:isize,buf:ibuf,srclen:ifsz;
                    or (iadd == 0) {
                        mo_rd_print_cstr:"lsld: too many .lslib images (max 16)\n";
                        return 1;
                    };
                    img_cur = img_cur + ((isize + MO_PAGE_SIZE - 1) & (0 - MO_PAGE_SIZE));
                    or (opt.verbose == 1) {
                        mo_rd_print_cstr:"lsld: image size=";
                        mo_rd_print_int:isize;
                        mo_rd_print_cstr:" vmaddr=";
                        mo_rd_print_int:(img_base + img_cur - ((isize + MO_PAGE_SIZE - 1) & (0 - MO_PAGE_SIZE)));
                        mo_rd_print_cstr:"\n";
                    };
                };
            };
        };
        img_i = img_i + 1;
    };
    l.img_tab = itab;
    l.img_vmaddr = img_base;
    l.img_size = img_cur;            // blob 总大小（页对齐的每镜像之和）
    or (opt.verbose == 1 && itab.n > 0) {
        mo_rd_print_cstr:"lsld: images=";
        mo_rd_print_int:itab.n;
        mo_rd_print_cstr:" total=";
        mo_rd_print_int:img_cur;
        mo_rd_print_cstr:"\n";
    };

    // 5. 算符号地址
    sym_assign_addrs:syms,objs:objs,l:l;

    // 5.5 G1c：chained fixup 重写 + 拼镜像 blob
    //   每个镜像：patch_image（bind→符号绝对地址；rebase→vmaddr+target）
    //   再按页对齐拷进 blob（大小 = img_cur）；writer 从 blob 拷到输出
    or (itab.n > 0) {
        ls_bit64 blob = mo_rd_grow_one:(img_cur + 64);
        ls_bit64 bi = 0;
        ls_bit64 boff = 0;
        loop (; bi < itab.n ; ; ;) {
            ls_bit64 bvm = ls_plat_loadu64:(itab.vmaddr + bi * 8);
            ls_bit64 bsz = ls_plat_loadu64:(itab.size + bi * 8);
            ls_bit64 bbuf = ls_plat_loadu64:(itab.buf + bi * 8);
            ls_bit64 bsrclen = ls_plat_loadu64:(itab.srclen + bi * 8);
            mo_dylib_patch_image:bbuf,fsz:bsrclen,img_vmaddr:bvm,syms:syms;
            mo_rd_copy_into:bbuf,dst:blob,at_off:boff,n:bsz;
            boff = boff + ((bsz + MO_PAGE_SIZE - 1) & (0 - MO_PAGE_SIZE));
            bi = bi + 1;
        };
        l.img_src_ptr = blob;
    };

    // 6. 入口偏移
    ls_bit64 start_addr = mo_load_at:syms.out_addr,i:start_idx;
    l.entry_off = start_addr - MO_TEXT_VMADDR;
    or (opt.verbose == 1) {
        mo_rd_print_cstr:"lsld: start_addr=";
        mo_rd_print_int:start_addr;
        mo_rd_print_cstr:" entry_off=";
        mo_rd_print_int:l.entry_off;
        mo_rd_print_cstr:"\n";
    };

    // 6.5 重定位规划
    RelPatch *rl = rel_new:65536;
    or ((rel_plan_all:objs,syms:syms,l:l,rl:rl) == 0) {
        mo_rd_print_cstr:"lsld: reloc plan failed\n";
        return 1;
    };

    // 7. 写文件
    ls_bit64 fd = mo_rd_open:opt.out_ptr,f:0x601,m:493;   // O_CREAT|O_TRUNC|O_WRONLY, 0755
    or (fd < 0) {
        mo_rd_print_cstr:"lsld: cannot create output\n";
        return 1;
    };
    ls_bit64 ok = mo_write_exec:objs,syms:syms,l:l,rl:rl,fd64:fd;
    mo_rd_close:fd;

    or (ok == 1) {
        or (opt.verbose == 1) {
            mo_rd_print_cstr:"lsld: wrote ";
            mo_rd_print:opt.out_ptr,n:opt.out_len;
            mo_rd_print_cstr:"\n";
        };
        // G13：-map <file>
        or (opt.map_ptr != 0) {
            ls_bit64 mok = ld_write_map:opt.map_ptr,path_len:opt.map_len,syms:syms,tv:l.text_vmaddr,dv:l.data_vmaddr,eo:l.entry_off;
            or (mok == 0) {
                mo_rd_print_cstr:"lsld: cannot write map\n";
                return 1;
            };
        };
        return 0;
    };
    return 1;
}

// ============================================================
// 连山编译器 main 的约定：入口符号 _ls_main
// ============================================================
open ls_bit64 ld_entry:(ls_bit64)argc,argv:(ls_bit64)argv,envp:(ls_bit64)envp{
    return lsld_main:argc,argv:argv,envp:envp;
}
