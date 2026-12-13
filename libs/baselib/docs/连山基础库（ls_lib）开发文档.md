连山基础库（ls_lib）开发文档

版本：v0.1（规划稿）
目标平台：x86_64-apple-darwin
所属阶段：下层支撑建设 —— 基础库部分
前置依赖：指令集（ls_platform）+ 内存（src/memory_ls/）完成

一、定位与目标

1.1 本层是什么

基础库是「指令集 → 内存 → 基础库 → 链接器」链条的第三环。它把内存层和平台层的能力封装成编译器、链接器、未来工具链可直接调用的稳定 API。

关键认知：本层不是 C 标准库的连山翻译，而是「面向 AI 的确定性执行环境」的最小基础库。所有设计以《LianShan Design philosophy V 1.2》的 10 条硬约束为准。

1.2 设计约束（继承自设计文档）

编号	约束	对基础库的要求
C1	完全放弃 malloc/free，只有 Arena	无 ls_malloc/ls_free；所有分配走 ar_alloc_*
C2	三层分代：PERSISTENT / TRANSIENT / SCRATCH	每个分配点显式指定 layer
C3	所有权标记 OWNED/BORROWED/CONSUMED	分配时传 ownership
C4	realloc 必须原子	无 realloc，只有 ls_realloc_atomic
C5	分配默认不清零	基础库的「清零」是显式动作
C6	单进程单线程，无锁	无 mutex / atomic
C7	零依赖：只调 ls_plat_* + ar_*	不调 libc
C8	确定性：相同输入 → 相同输出	所有哈希 / 格式化 / 时钟确定性
C9	地址用 ls_bit64，解引用走 *p[]	所有 API 用 ls_bit64，不用 void*
C10	分配序列可 dump / 可重放	哈希 / 时钟 / RNG 状态可序列化
1.3 本层不做什么（明确边界）

❌ 不做 LS_Env 巨型 struct（C 版最大失败）
❌ 不做能力系统（cap*.c，连山 2.0 的事）
❌ 不做张量网络（tensor_*.c，归藏层的事）
❌ 不做文件 / 标准 IO 的能力化封装（归 ls_platform）
❌ 不做调度器 / 执行追踪 / 回退（env.c / mark.c / determ.c 的调度部分，归藏层）
❌ 不做全局状态（一次性锁、全局计数器，C 版有 2 处，全部删除）
1.4 与 C 版旧库的关系

C 版文件	处理	说明
ls_libc_error_desc.c	✅ 重写为 error_desc.ls	P0，纯数据表，最值得先迁
ls_libc_hash_l1/l2/l3.c	✅ 重写为 hash_l1/l2/l3.ls	P1，纯算术
ls_libc_memory.c（算术部分）	✅ 重写为 mem_util.ls	P0，align/checksum/is_zero
ls_libc_string.c（纯逻辑）	✅ 增强现有 runtime_ls/string.ls	P0
ls_libc_format.c（itoa/utoa）	✅ 增强现有 runtime_ls/print.ls	P1
ls_libc_determ.c（RNG/Clock）	✅ 重写为 determ_rng.ls / determ_clock.ls	P1
ls_libc_arena.c	✅ 已重写为 src/memory_ls/arena.ls	已完成，架构升级
ls_libc_env.c	❌ 不迁	拆成独立模块，无 LS_Env
ls_libc_cap*.c（6 个）	❌ 不迁	连山 2.0
ls_libc_tensor_*.c（12 个）	❌ 不迁	归藏层
ls_libc_fs.c / stdio.c	❌ 不迁	归 ls_platform
ls_libc_region.c / label.c / mark.c	❌ 不迁	能力 + 全局状态
ls_libc_platform.c	❌ 不迁	归 ls_probe
C 版原样保留在 src/c_ref/ls_libc/，只读，作为设计蓝本 + 对拍基准。

二、整体架构

2.1 分层图

text
┌──────────────────────────────────────────────────────────────┐
│  L4 消费者：编译器 / 链接器 / 未来工具链                       │
│    import ls_lib;                                            │
└──────────────────────────┬───────────────────────────────────┘
                           │
┌──────────────────────────▼───────────────────────────────────┐
│  L3 基础库门面：Lian Shan Base Library/src/ls_lib.ls                        │
│    统一 re-export 所有子模块，消费者只需 import 一次           │
└──────────────────────────┬───────────────────────────────────┘
                           │
        ┌──────────────────┼──────────────────┬─────────────────┐
        ▼                  ▼                  ▼                 ▼
┌──────────────┐  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐
│ 错误         │  │ 哈希         │  │ 字符串/格式  │  │ 确定性        │
│ error_desc   │  │ hash_l1/l2/l3│  │ string/format│  │ determ_rng   │
│              │  │              │  │              │  │ determ_clock │
└──────┬───────┘  └──────┬───────┘  └──────┬───────┘  └──────┬───────┘
       │                 │                 │                 │
       └─────────────────┴────────┬────────┴─────────────────┘
                                  ▼
                    ┌──────────────────────────┐
                    │ 内存工具                 │
                    │ mem_util（align/checksum）│
                    └────────────┬─────────────┘
                                 ▼
                    ┌──────────────────────────┐
                    │ L2 内存层                │
                    │ src/memory_ls/arena.ls   │
                    └────────────┬─────────────┘
                                 ▼
                    ┌──────────────────────────┐
                    │ L1 平台层                │
                    │ src/platout/ls_platform  │
                    └──────────────────────────┘
关键设计：没有 LS_Env。消费者自己持有「用哪一层 Arena」的决策，显式传 MP_LAYER_P/T/S。基础库函数全部无状态（纯函数），不依赖任何「环境对象」。

2.2 模块划分

text
Lian Shan Base Library/src/                          ← 2026-11-06 由 src/ls_libc/ 改名（已脱离 C）
├── ls_lib.ls            ← 门面，`import ls_lib;` 即可看到全部子模块
│
├── ls_error_codes.ls    ← P0：错误码常量（从 C 版 ls_libc_error.h 生成）
├── ls_error_table.ls    ← P0：错误描述数据表（生成物，别手改）
├── ls_error_desc.ls     ← P0：错误码 → 描述 / 级别 / 查询 API
├── ls_mem_util.ls       ← P0：align / checksum / is_zero / page_*
├── ls_string.ls         ← P0：字符串操作（ls_str_len / ls_str_chr / ...）
├── ls_format.ls         ← P1：itoa / utoa / ftoa（任意进制 2~36）
├── ls_hash_l1.ls        ← P1：Murmur3-32
├── ls_hash_l2.ls        ← P1：FNV-1a 32/64
├── ls_hash_l3.ls        ← P1：SipHash-2-4
├── ls_determ_rng.ls     ← P1：XorShift128+
├── ls_determ_clock.ls   ← P1：确定性时钟
├── ls_time.ls           ← P2：时间 decompose / compose / format / strftime / parse
├── ls_result.ls         ← P2：Result 类型（LS_OK / LS_ERR_*）
└── ls_path.ls           ← P2：路径操作（join / normalize / dirname / basename）

命名规则：文件与模块名统一 `ls_` 前缀；门面是 `ls_lib`，
子模块用自己的名字（`ls_time`、`ls_path`…）。
11 个模块（9 个已验收 + result / str_builder 待补）已全部测试通过。

三、核心模块详细设计

3.1 error_desc.ls（P0，最先做）

职责：错误码 → 描述 / 严重级别 / 是否触发回退 / 是否攻击检测。

数据结构（连山 struct，纯数据）：

c

//只做以下几项，其他项连山实现时再补充。
open struct LS_ErrorDesc {
    ls_bit64        code,   // 错误码
    ls_bit64        name_zh,   // 中文名 ptr，
    ls_bit64        zh_len,
    ls_bit64        from_function,//哪个函数报出的错。记录函数名。
    ls_bit64        severity,   // INFO/WARNING/ERROR/CRITICAL/FATAL
    ls_bit64        requires_rollback,  // 0/1
    ls_bit64        is_attack,   // 0/1
    ls_bit64        is_contract,   // 0/1
}
数据表：120+ 项，按 C 版 g_error_descs[] 分组（成功 / 通用 / Arena / 能力 / 张量 / 幽灵 / 环境 / 形式化 / 文件 / 确定性 / 周天 / 归藏 / 契约 / 攻击 / 回退 / 完整性 / 未知）。

连山实现要点：

用 ls_bit64 数组存 ptr + len，不用 char*
字符串字面量直接存 "OK" / "成功"，连山支持字符串字面量
查找用线性扫描（表 120 项，O(n) 足够）
无全局变量：表是 open const 数组，查找是纯函数
API：

c
open ls_bit64 ls_error_desc_get(ls_bit64 code);          // 返回索引，未找到返回 -1
open ls_bit64 ls_error_name_zh(ls_bit64 code);            // 返回 ptr，配合 ls_error_name_zh_len
open ls_bit64 ls_error_name_en(ls_bit64 code);
open ls_bit64 ls_error_severity(ls_bit64 code);
open ls_bit64 ls_error_requires_rollback(ls_bit64 code);
open ls_bit64 ls_error_is_attack(ls_bit64 code);
open ls_bit64 ls_error_is_contract(ls_bit64 code);
open ls_bit64 ls_error_format(ls_bit64 buf, ls_bit64 cap, ls_bit64 code);  // 格式化到 buf，返回长度
验收：

tests/test_error_desc.ls：遍历所有错误码，验证 get 返回非 -1，severity 在 0~4
与 C 版对拍：C 版跑一次输出「code → 描述」全表，连山版跑一次输出全表，逐字节一致
估算：1 天。

✅ 已实现（2026-11-05）：make libc-test-error-desc → 125 项对拍 PASS

实现时与上面设想不一致的地方（受语言限制，已定案）：

1. **无全局变量 → 改成显式 Ctx**
   原设想「表是 open const 数组」做不到：连山 v1.0 **不支持模块级数组**
   （`ls_bit64 a[8];` 在模块级报 "expected '('"，那是函数声明的位置），
   也**不支持模块级可变变量**。
   → 表放在调用方给的缓冲里：`ls_data ctx[1200]`（9600 字节），
     所有接口第一个参数是 ctx。布局见 ls_error_desc.ls 文件头。
2. **所有 API 多一个 ctx 参数**
   `ls_error_severity(ctx, code)` / `ls_error_format(ctx, buf, cap, code)` …
3. **数据表用生成 + 运行时填充**
   连山没有数组初始化列表 → `scripts/gen_ls_error_codes.py` 从 C 版
   `g_error_descs[]` 生成 `ls_error_table.ls` 的 `ed_fill()`，初始化时写表。
   错误码常量同样生成 → `ls_error_codes.ls`（130 个）。
4. **name_en / description_zh 不做**（按本轮定稿：英文名、英文描述都不做），
   `ls_error_format` 输出改为：
   `0x00000E00 [严重] 完整性：校验和失败 @g_error_descs`
5. **from_function 存函数名 ptr + len**，默认 "g_error_descs"，
   运行时可被 `ls_error_set_origin(ctx, code, ptr, len)` 覆盖（环形 64 条）。
6. **表项数 125（不是 120+）**，与 C 版 `g_error_descs[]` 实际条目数一致。

⚠️ 连山写法注意（本次踩到，写后续模块必读）：

- `&arr[0]` 这种「取址表达式」不支持 → 用 `ls_alloc()` 拿指针
- 函数参数传实体只能读，要改就传指针（`ls_bit64 *x`）
- 模块级只有 `const` 可以带初始化器
- `for` 循环体收尾写 `}`，**绝对不要 `};`**
- `or (…) { }` 链必须以 `;` 结尾；链内相邻分支是独立求值，
  互斥判断不能用「先 return 再 or」
- 在 `if { return }` 之后的同类 `or` 依然会生成，注意控制流

3.2 mem_util.ls（P0）

职责：内存工具函数，纯算术，不涉及分配。

API：

c
// 对齐（2 的幂）
open ls_bit64 ls_align_up(ls_bit64 v, ls_bit64 a);
open ls_bit64 ls_align_down(ls_bit64 v, ls_bit64 a);
open ls_bit64 ls_is_aligned(ls_bit64 p, ls_bit64 a);

// 校验和
open ls_bit64 ls_checksum_adler32(ls_bit64 ptr, ls_bit64 n);

// 判零 / 判模式
open ls_bit64 ls_is_zero(ls_bit64 ptr, ls_bit64 n);
open ls_bit64 ls_is_pattern(ls_bit64 ptr, ls_bit64 byte, ls_bit64 n);

// 页操作
open ls_bit64 ls_page_size();                        // 从 ls_plat_probe 取
open ls_bit64 ls_page_align_up(ls_bit64 addr);
open ls_bit64 ls_page_align_down(ls_bit64 addr);
open ls_bit64 ls_page_align_size(ls_bit64 size);

// 区间判断
open ls_bit64 ls_in_range(ls_bit64 addr, ls_bit64 lo, ls_bit64 hi);
open ls_bit64 ls_range_overlap(ls_bit64 a1, ls_bit64 a2, ls_bit64 b1, ls_bit64 b2);
连山实现要点：

align_up：(v + a - 1) & (~(a - 1))，纯算术
is_zero：循环 ls_plat_load1(ptr + i)，8 字节字优化（先按字读，非零立即返回 0）
checksum_adler32：同 C 版逻辑，sum1/sum2 % 255
所有函数纯函数，无状态
验收：tests/test_mem_util.ls，40+ 断言；与 C 版对拍（ls_mem_checksum 同输入同输出）。

估算：1 天。

3.3 string.ls（P0，增强现有）

现状：src/runtime_ls/string.ls 已有 rt_strlen/strcmp/strncmp/strcpy/strncpy/char_at/strcat。

增强点（从 C 版 ls_libc_string.c 迁）：

c
// 搜索
open ls_bit64 ls_strchr(ls_bit64 s, ls_bit64 c);         // 已有 ls_plat_strchr
open ls_bit64 ls_strstr(ls_bit64 hay, ls_bit64 needle);  // 新增
open ls_bit64 ls_strrchr(ls_bit64 s, ls_bit64 c);        // 新增

// 比较
open ls_bit64 ls_strcasecmp(ls_bit64 a, ls_bit64 b);     // 新增

// 解析
open ls_bit64 ls_str_to_int(ls_bit64 s, ls_bit64 base, ls_bit64 endptr_slot);  // 新增

// 信息
open ls_bit64 ls_str_info_len(ls_bit64 s);               // = strlen
open ls_bit64 ls_str_info_hash(ls_bit64 s);              // FNV-1a
连山实现要点：

所有函数签名「地址 + 长度」二元组，不假设 \0 结尾（虽然内部按 \0 实现）
str_to_int 要返回 endptr 位置，用 ls_bit64 存（指向 s 内偏移）
不加 strcpy_safe 之类（不需要）
验收：与 C 版对拍（ls_str_compare / ls_str_find_*）。

估算：1 天（在现有基础上补 6 个函数）。

3.4 format.ls（P1，增强现有）

现状：src/runtime_ls/print.ls 有 rt_int_to_buf / rt_uint_to_buf / rt_hex_to_buf。

增强点（从 C 版 ls_libc_format.c 迁）：

c
// 数字格式化（已有，保留）
open ls_bit64 ls_itoa(ls_bit64 buf, ls_bit64 x, ls_bit64 base);       // = rt_int_to_buf
open ls_bit64 ls_utoa(ls_bit64 buf, ls_bit64 x, ls_bit64 base);       // = rt_uint_to_buf

// 浮点格式化（新增，C 版简化版）
open ls_bit64 ls_ftoa(ls_bit64 buf, ls_bit64 value_bits, ls_bit64 precision);  // value_bits 是 IEEE754 位模式

// 格式化解析（新增）
open ls_bit64 ls_format_parse(ls_bit64 fmt, ls_bit64 fmt_len, ls_bit64 descs_buf, ls_bit64 descs_cap);
    // 返回描述符数量；descs_buf 是调用方提供的 buffer（避免静态数组）
连山实现要点：

不用可变参数，ls_printf 保持「编译期展开」的 build_ls_printf（codegen_x86_64.ls 已实现）
ls_format_parse 的 descs_buf 由调用方提供（C 版用 static LS_FormatDesc descs[32]，连山不允许静态局部）
ftoa 是简化版（精度有限），满足 ls_print_float 即可
验收：ls_itoa/utoa 与 C 版对拍；ftoa 与 C 版 ls_ftoa_determ 对拍（覆盖 0.0 / 1.5 / 3.14 / 负数 / NaN）。

估算：2 天（ftoa 边界多）。

3.5 hash_l1.ls / hash_l2.ls / hash_l3.ls（P1）

职责：分层哈希体系，对应设计文档的 L1 / L2 / L3 三层。

hash_l1.ls（Murmur3-32，L1 快速哈希）

c
open ls_bit64 ls_hash_fast32_seed(ls_bit64 data, ls_bit64 n, ls_bit64 seed);
open ls_bit64 ls_hash_fast32(ls_bit64 data, ls_bit64 n);
open ls_bit64 ls_hash_fast_u64(ls_bit64 v);
open ls_bit64 ls_hash_fast_u32(ls_bit64 v);
open ls_bit64 ls_hash_fast_ptr(ls_bit64 p);
open ls_bit64 ls_hash_fast_combine32(ls_bit64 a, ls_bit64 b);
open ls_bit64 ls_hash_fast_op(ls_bit64 op_type, ls_bit64 ptr, ls_bit64 size);
连山实现要点：

4 路展开读 ls_plat_loadu32(p + i)（已有）
所有算术是 ls_uint32（用 & 0xFFFFFFFF 保证截断）
无依赖
hash_l2.ls（FNV-1a 64，L2 通用哈希）

c
open ls_bit64 ls_hash_fnv1a64_seed(ls_bit64 data, ls_bit64 n, ls_bit64 seed);
open ls_bit64 ls_hash_fnv1a64(ls_bit64 data, ls_bit64 n);
open ls_bit64 ls_hash_fnv1a32(ls_bit64 data, ls_bit64 n);
open ls_bit64 ls_hash_u64(ls_bit64 v);
open ls_bit64 ls_hash_str(ls_bit64 s);       // s 以 \0 结尾
open ls_bit64 ls_hash_gen_id(ls_bit64 env_id, ls_bit64 counter, ls_bit64 salt);
连山实现要点：

这是 main.ls 的 fnv1a_64() 的规范化版本 —— 迁移后 main.ls 里的 fnv1a_64 改为调 ls_hash_fnv1a64
契约 .proof 段的 cond_hash / contract_hash 全部走这个
纯算术，零依赖
hash_l3.ls（SipHash-2-4，L3 安全哈希）

c
open struct LS_HashKey {
    k0: ls_bit64,
    k1: ls_bit64,
}

open ls_bit64 ls_hash_key_from_env(ls_bit64 env_id, ls_bit64 generation);
open ls_bit64 ls_hash_secure128(ls_bit64 data, ls_bit64 n, ls_bit64 key_ptr, ls_bit64 out_ptr);
open ls_bit64 ls_hash_secure64(ls_bit64 data, ls_bit64 n, ls_bit64 key_ptr);
连山实现要点：

4 个状态 v0/v1/v2/v3 用 4 个局部 ls_bit64（连山无数组下标乱用）
轮函数 LS_SIPROUND 展开成顺序语句
64 位左移 / 右移 / 异或，纯算术
验收：三层各一个测试文件，与 C 版对拍（NIST 测试向量 + C 版实际输出）。

估算：hash_l1 1 天 / hash_l2 0.5 天 / hash_l3 1.5 天 = 3 天。

3.6 determ_rng.ls / determ_clock.ls（P1）

determ_rng.ls（XorShift128+）

c
open struct LS_RngState {
    state: ls_bit64,
    seed:  ls_bit64,
    calls: ls_bit64,
}

open ls_bit64 ls_rng_init(ls_bit64 state_ptr, ls_bit64 seed);       // state_ptr 是 LS_RngState 地址
open ls_bit64 ls_rng_next(ls_bit64 state_ptr);                       // 返回 64 位随机数
open ls_bit64 ls_rng_range(ls_bit64 state_ptr, ls_bit64 max);        // 拒绝采样
连山实现要点：

无全局状态：状态在调用方分配的 LS_RngState 里（C 版也是这么设计的，只是 C 版有 g_* 全局变量的隐患，连山版不允许）
state_ptr 用 mp_load / mp_store 读写字段
XorShift128+ 算法：x ^= x << 13; x ^= x >> 7; x ^= x << 17;
determ_clock.ls（确定性时钟）

c
open struct LS_ClockState {
    ticks:     ls_bit64,
    rate_ns:   ls_bit64,
    epoch:     ls_bit64,
}

open ls_bit64 ls_clock_create(ls_bit64 state_ptr, ls_bit64 rate_ns);
open ls_bit64 ls_clock_ticks(ls_bit64 state_ptr);
open ls_bit64 ls_clock_advance(ls_bit64 state_ptr, ls_bit64 ticks);
open ls_bit64 ls_clock_nanos(ls_bit64 state_ptr);
连山实现要点：

状态在调用方分配的 LS_ClockState 里
纯算术
验收：与 C 版对拍（相同 seed，前 100 个随机数逐字节一致；相同 tick 序列，nanos 一致）。

估算：2 天。

3.7 time.ls（P2）

职责：时间算术（decompose / compose / format / parse），不依赖系统时钟。

c
open struct LS_TimeComponents {
    year:  ls_bit64,
    month: ls_bit64,
    day:   ls_bit64,
    hour:  ls_bit64,
    minute:ls_bit64,
    second:ls_bit64,
    day_of_week: ls_bit64,
    day_of_year: ls_bit64,
}

open ls_bit64 ls_time_decompose(ls_bit64 timestamp, ls_bit64 comp_ptr);
open ls_bit64 ls_time_compose(ls_bit64 comp_ptr);
open ls_bit64 ls_time_format(ls_bit64 buf, ls_bit64 cap, ls_bit64 timestamp, ls_bit64 fmt);
open ls_bit64 ls_time_diff(ls_bit64 a, ls_bit64 b);
连山实现要点：

纯算术（闰年 / 月天数 / 天数计算），从 C 版 ls_time_decompose/compose 迁
不迁 ls_time_now / sleep_determ / perf_timer（依赖能力系统）
估算：2 天。

3.8 result.ls（P2）

现状：Lian Shan Base Library/src/ls_result.ls 已有骨架。

增强：

补齐错误码常量（从 error_desc.ls 引用）
提供 ls_result_ok(value) / ls_result_err(code) 构造器（连山无复合字面量，用函数构造）
提供 ls_result_is_ok / is_err / value / code 访问器
连山实现要点：

LS_Result 是 struct，用地址传递
构造器分配一个 LS_Result 返回地址
估算：0.5 天。

3.9 path.ls（P2）

职责：路径操作（编译器 / 链接器要用）。

c
open ls_bit64 ls_path_join(ls_bit64 dst, ls_bit64 cap, ls_bit64 a, ls_bit64 b);
open ls_bit64 ls_path_dirname(ls_bit64 dst, ls_bit64 cap, ls_bit64 path);
open ls_bit64 ls_path_basename(ls_bit64 dst, ls_bit64 cap, ls_bit64 path);
open ls_bit64 ls_path_normalize(ls_bit64 dst, ls_bit64 cap, ls_bit64 path);
open ls_bit64 ls_path_extension(ls_bit64 path);
连山实现要点：

纯字符串处理，无 syscall
从 main.ls 的 make_import_path / dir_len_of 提炼 + 增强
估算：1.5 天。

四、门面 ls_lib.ls

职责：把所有子模块 re-export，消费者只需 import ls_lib;。

c
// Lian Shan Base Library/src/ls_lib.ls
module ls_lib;

// 错误
import error_desc;
// 内存工具
import mem_util;
// 字符串 / 格式化
import string;
import str_builder;
import format;
// 哈希
import hash_l1;
import hash_l2;
import hash_l3;
// 确定性
import determ_rng;
import determ_clock;
// 时间 / 路径 / Result
import time;
import path;
import result;
注意：连山 import 只找同目录，所以 Lian Shan Base Library/src/ 下所有文件平铺，ls_lib.ls 和它们同目录。

约定：消费者只 import ls_lib;，不直接 import 子模块。这样未来重构子模块时，消费者不受影响。

五、测试与对拍

5.1 测试文件布局

text
tests/
├── test_error_desc.ls      ← P0
├── test_mem_util.ls        ← P0
├── test_string.ls          ← P0
├── test_format.ls          ← P1
├── test_hash_l1.ls         ← P1
├── test_hash_l2.ls         ← P1
├── test_hash_l3.ls         ← P1
├── test_determ_rng.ls      ← P1
├── test_determ_clock.ls    ← P1
├── test_time.ls            ← P2
└── test_path.ls            ← P2
5.2 对拍脚本

scripts/libc_diff.sh：

bash
#!/bin/bash
# 对拍：C 版 vs 连山版，同一输入逐字节比较输出

for test in tests/test_*.ls; do
    name=$(basename "$test" .ls)
    echo "=== $name ==="

    # 1. 连山版
    ./lsc "$test" -o /tmp/out_ls
    /tmp/out_ls > /tmp/out_ls.txt
    ls_exit=$?

    # 2. C 版（对应的 c_ref 测试，如果存在）
    c_test="src/c_ref/tests/${name}.c"
    if [ -f "$c_test" ]; then
        clang -o /tmp/out_c "$c_test" src/c_ref/ls_libc/*.c -I src/c_ref/
        /tmp/out_c > /tmp/out_c.txt
        c_exit=$?

        # 3. 对拍
        diff /tmp/out_ls.txt /tmp/out_c.txt
        if [ $? -ne 0 ]; then
            echo "❌ $name FAILED"
            exit 1
        fi
        echo "✅ $name OK"
    else
        echo "⚠️  $name 无 C 版对照，仅跑连山版"
    fi
done
5.3 Makefile 目标

makefile
libc-test: lsc
	@./scripts/libc_diff.sh

libc-build: lsc
	@./lsc tests/test_all.ls -o /tmp/libc_test
	@/tmp/libc_test
5.4 回归判据

每完成一个子模块，必跑：

make libc-test（该模块对拍）
make main-ls-self（自举不动点不破）
make check（全量 e2e）
任何一项红 → 回滚该模块改动。

六、实施路线图

6.1 总体顺序

text
Phase 0（1 周，P0，阻塞项）
├── error_desc.ls      （1 天）
├── mem_util.ls        （1 天）
├── string.ls 增强     （1 天）
├── format.ls 增强     （2 天）
└── ls_lib.ls 门面    （0.5 天）

Phase 1（1 周，P1，与 Phase 0 可并行）
├── hash_l2.ls         （0.5 天）
├── hash_l1.ls         （1 天）
├── hash_l3.ls         （1.5 天）
├── determ_rng.ls      （1 天）
└── determ_clock.ls    （1 天）

Phase 2（1 周，P2，可选）
├── time.ls            （2 天）
├── path.ls            （1.5 天）
└── result.ls          （0.5 天）
总计约 3 周（P0+P1 是核心，约 2 周；P2 可选）。

6.2 优先级判据

优先级	判据	模块
P0	编译器现在就要用	error_desc / mem_util / string / format
P1	编译器稳定后马上要用	hash_* / determ_*
P2	未来工具链可能会用	time / path / result
永不迁	与设计冲突	env / cap* / tensor* / fs / stdio
6.3 每完成一个模块的验收清单

□ 连山版 .ls 文件写完
□ tests/test_<module>.ls 写完
□ 与 C 版对拍通过（diff 无输出）
□ make main-ls-self 仍绿
□ make check 仍绿
□ 文档更新（CHANGELOG.md / AGENTS.md 索引）
□ 不 commit，等人工审查后提交
七、关键设计决策（对齐设计文档）

决策	选择	依据
有没有 LS_Env	无	拆成独立模块，无巨型 struct
有没有 malloc/free	无	只有 ar_alloc_*
哈希分几层	3 层（L1/L2/L3）	设计文档 §6.1
有没有能力系统	无	连山 2.0 的事
有没有张量	无	归藏层的事
有没有全局状态	无	设计文档「零全局状态」
有没有内联汇编	无	归 ls_platform
有没有函数指针	无	连山语法不支持
有没有可变参数	无	ls_printf 编译期展开
字符串表示	「地址 + 长度」二元组	连山无 char*
分配 ownership	每个分配点显式传	设计文档 C3
是否有静态局部变量	无	连山不支持（C 版 ls_format_parse 用了，连山改为调用方传 buffer）
是否有一次性锁	无	C 版 ls_env_sys_new 有，连山版不需要（无 LS_Env）
是否有全局计数器	无	C 版 mark.c 的 g_mark_counter，连山版不迁
八、与 C 版旧库的映射表

C 版文件	连山版	处理
ls_libc_error_desc.c	error_desc.ls	✅ 重写
ls_libc_memory.c（算术部分）	mem_util.ls	✅ 重写
ls_libc_memory.c（分发部分）	—	⚫ 归 ls_platform
ls_libc_memory.c（trace 部分）	—	🔴 不迁
ls_libc_arena.c	—	✅ 已重写为 src/memory_ls/arena.ls
ls_libc_arena_space.c	—	🔴 不迁（linear == arena）
ls_libc_string.c（纯逻辑）	string.ls	✅ 增强现有
ls_libc_string.c（StrBuilder）	str_builder.ls	✅ 重写（无静态数组）
ls_libc_string.c（tensor 部分）	—	🔴 不迁
ls_libc_format.c（itoa/utoa/ftoa）	format.ls	✅ 增强现有
ls_libc_format.c（parse/builder）	format.ls	✅ 重写（无静态数组）
ls_libc_format.c（printf 部分）	—	🔴 不迁（归藏层）
ls_libc_hash_l1/l2/l3.c	hash_l1/l2/l3.ls	✅ 重写
ls_libc_determ.c（RNG/Clock）	determ_rng.ls / determ_clock.ls	✅ 重写（无全局状态）
ls_libc_determ.c（Scheduler/Trace/Replay）	—	🔴 不迁
ls_libc_time.c（算术部分）	time.ls	✅ 重写
ls_libc_time.c（now/sleep/timer）	—	🔴 不迁
ls_libc_env.c	—	🔴 不迁
ls_libc_cap*.c（6 个）	—	🔴 不迁
ls_libc_tensor_*.c（12 个）	—	🔴 不迁
ls_libc_fs.c	—	⚫ 归 ls_platform
ls_libc_stdio.c	—	⚫ 归 ls_platform
ls_libc_region.c	—	🔴 不迁
ls_libc_label.c	—	🔴 不迁
ls_libc_mark.c	—	🔴 不迁（全局计数器）
ls_libc_platform.c	—	⚫ 归 ls_probe
九、风险与缓解

风险	缓解
error_desc.ls 表 120 项手工搬运易错	写脚本从 C 版 g_error_descs[] 自动生成连山 open const 数组，人工审核
hash_l3.ls 的 SipHash 轮函数展开易错	先写「逐行对照 C 版」版本，对拍 NIST 测试向量后再优化
format.ls 的 ftoa 精度问题	只做到「ls_print_float 够用」，精度问题不深究（未来换完整 IEEE 754 编码器）
string.ls 增强破坏现有 runtime_ls	改动前先跑 make runtime-ls-diff，确保基线绿；改动后对拍
ls_lib.ls 门面 re-export 顺序错	门面只 import 不 open，顺序无关
C 版对拍环境搭建复杂	先做「无 C 版对照」的单元测试，Phase 0 完成后再搭对拍环境
十、验收清单（Phase 0 + 1 全部完成后）

□ Lian Shan Base Library/src/ 下 12 个 .ls 文件齐全
□ make libc-test 全绿（对拍 C 版无差异）
□ make main-ls-self 仍绿（自举不动点不破）
□ make check 仍绿（154 e2e）
□ main.ls 的 fnv1a_64 改为调 ls_hash_fnv1a64
□ runtime_ls/string.ls 的 rt_strlen/strcmp/... 改为调 ls_lib/string.ls
□ runtime_ls/print.ls 的 rt_int_to_buf/... 改为调 ls_lib/format.ls
□ CHANGELOG.md 更新
□ AGENTS.md 文档索引更新（加 docs/libc.md）
十一、一句话总结

连山基础库 = 12 个无状态纯函数模块 + 1 个门面，没有 LS_Env、没有能力系统、没有张量、没有全局状态、没有内联汇编、没有 malloc/free。

从 C 版旧库「重写」而不是「修改」，C 版保留作设计蓝本 + 对拍基准。

P0（1 周）：error_desc / mem_util / string / format，编译器现在就要用。
P1（1 周）：hash_l1/l2/l3 / determ_rng / determ_clock，编译器稳定后马上用。
P2（1 周）：time / path / result，按需补。

每个模块必配 tests/test_*.ls，与 C 版逐字节对拍；每完成一个模块跑 make main-ls-self + make check，红则回滚。

从 error_desc.ls 开始 —— 120 项纯数据表，零依赖，1 天写完 + 对拍通过，是最稳的第一步。