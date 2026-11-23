---
title: 07 加固与混淆：壳、OLLVM、VMP、完整性校验
date: 2026-11-23T08:36:12+08:00
lastmod: 2026-11-23T08:36:12+08:00
---

# 07 加固与混淆：壳、OLLVM、VMP、完整性校验

# 07 加固与混淆：壳、OLLVM、VMP、完整性校验

风控 SDK 通常比业务代码保护更重：它要防止被 hook、被 dump、被改返回值。这一篇按「你被什么挡住」来组织。

## 0x00 先判断挡你的是什么

|现象|大概率|下一步|
| -------------------------------------| -------------------| ---------------------------------|
|jadx 打开一堆 ​`a.a.a`、空方法体|DEX 抽取/整体加固|脱壳（fart、youpk、黑盒 dump）|
|关键类 ​`ClassNotFoundException`|动态加载|遍历 ClassLoader，用实际 loader|
|so 函数体是 ​`BR` 跳转、控制流像面条|OLLVM 平坦化|见 0x03|
|so 里找不到字符串|字符串加密|hook 解密函数或用内存搜索|
|关键函数是解释器循环 + 一堆 handler|VMP|一般只能 hook 调用点，不还原|
|跑起来就退，无异常|反调试/环境检测|见 05 篇|

完整壳类型分类与脱壳流程在 Resever_learning 的「脱壳与壳分析」里，本篇只补风控特有的部分。

## 0x01 DEX 加固：先拿到运行时 DEX

1. **定位加载时机**：hook ​`DexClassLoader`​、​`InMemoryDexClassLoader`​、​`OpenDexFile`​，或者直接 hook ​`ClassLoader.loadClass`。
2. **抓解密后的 DEX**：在 ​`OpenMemory`​/​`OpenCommon`​ 返回处 dump，或者等 ART 加载完成后扫描内存里的 ​`dex\n035` magic。
3. **核对完整性**：dump 出来的 DEX 常缺方法体（抽取型加固），需要修复；用 ​`fart`​/​`youpk` 这类主动调用方案更稳。
4. **验证**：能反编译出目标类的方法体，且方法数与运行时 ​`Class.getDeclaredMethods()` 数量一致。

风控细节：加固常与「类名动态生成」配合（运行时解密类名）。遇到找不到类，先 ​`Java.enumerateClassLoadersSync()` 换 loader，再考虑脱壳。

## 0x02 OLLVM 的三种变换

|变换|表现|还原难度|
| --------------| -------------------------------------| ------------------|
|控制流平坦化|一个分发器 + 状态变量 + switch 跳表|中（可自动化）|
|虚假控制流|不透明谓词 ​`(x*2)==(x+x)`、永不执行的块|低（可化简）|
|指令替换|`a+b`​ 变成 ​`a-(-b)`、异或链|低（表达式化简）|

平坦化的结构可以直接背下来：

```text
原始:   A -> B -> C
平坦化: dispatcher: mov state, imm; jmp [table + state*8]
        real_block_i: <原始逻辑>; mov state, next; jmp dispatcher
```

## 0x03 平坦化还原：动静结合的工程路线

纯静态死在路径爆炸，纯动态死在覆盖率。行之有效的做法是「动态拿块、静态求边、二进制落刀」。参考 [腾讯云那篇工程化实践](https://cloud.tencent.com.cn/developer/article/2721228)的路线，步骤可以抽象成四层：

### 1) 动态 Trace（Frida Stalker）

按**基本块粒度**记录，不要记录每条指令（1 秒能产生数 GB）。

```javascript
const base = Module.getBaseAddress("libtarget.so");
const end = base.add(Module.getSize("libtarget.so"));

Interceptor.attach(Module.findExportByName("libtarget.so", "JNI_OnLoad"), {
  onEnter: function () {
    Stalker.follow(Process.getCurrentThreadId(), {
      events: { block: true, call: false, ret: false },
      onReceive: function (events) {
        var items = Stalker.parse(events, { annotate: true, stringify: false });
        var out = [];
        for (var i = 0; i < items.length; i++) {
          var it = items[i];
          if (it[0] !== "block") continue;
          var s = it[1];
          if (s.compare(base) < 0 || s.compare(end) >= 0) continue;
          out.push(s.toString());
        }
        send({ t: "blocks", d: out });
      }
    });
  }
});
```

### 2) 频次聚类

分发器的执行次数通常是真实块的 5~10 倍（每跳一次真实块就要回分发器）。按命中次数排序，头部那批地址就是分发器候选。这一步把几百 MB 日志压到几十 KB。

### 3) 符号执行求真实边

用 angr 只模拟「分发器入口 → 间接跳转」这一小段，把状态变量符号化，求解跳转索引：

```javascript
var proj = angr.Project("libtarget.so", auto_load_libs = false);
var st = proj.factory.blank_state(addr = disp_addr);
st.regs.x0 = claripy.BVS("state", 32);      // 状态变量按实际寄存器
// 约束：索引不得越出跳表范围，否则剪枝
var sm = proj.factory.simulation_manager(st);
sm.explore(find = lambda s: is_jump_slot(s), avoid = lambda s: out_of_range(s));
```

陷阱：混淆会插入 ​`add reg, 0xFFFFFFFF` 这类无效路径，必须加边界约束剪掉，否则求解爆炸。

### 4) 二进制修补

用 LIEF 把 ​`mov reg, imm; jmp [table]` 直接换成无条件跳转，NOP 填充保持节区大小：

```text
FF 25 00 00 00 00 <8 字节绝对地址>     # x64: jmp qword ptr [rip+0]
```

修完必须处理两件事：重定位项（被改范围内的条目置为 ABSOLUTE 跳过）、节区写权限（​`.text` 通常不可写，改 PE/ELF 头或内存 patch）。

### 5) 验证

- 反编译可读性对比（伪代码行数下降、嵌套层级变浅）
- 原逻辑等价性（用同一输入跑修补前后的输出）
- 不透明谓词残留比例

这套流程的成本主要在符号执行（几十个分发器可能要十几分钟）。先用高频过滤把分发器数量压下来，再并行求解。

## 0x04 完整性校验与反调试（风控相关）

壳和风控 SDK 都会校验自身，这是断点失效、patch 无效的根源。Resever_learning「脱壳与壳分析」0x17 节给的四段式很准，照抄：

```text
取值范围（哪些字节） -> 计算算法 -> 期望值 -> 失败分支
```

定位顺序：

1. 先找失败分支（通常是退出、清空、跳走），反推比较点。
2. 找到 ​`memcmp`/自定义校验函数，记录它的输入范围。
3. 判断时机：启动时、定时（每 N 秒）、关键函数调用前。
4. 选择不被检测的观测方式：硬件断点、内存访问断点、或在副本上做实验。
5. 记住：软件断点会改字节，直接命中校验；这是最常见的"一挂断点就崩"。

## 0x05 SO 层反调试与反 hook 常见清单

```text
反调试: ptrace(TRACEME)、/proc/self/status 的 TracerPid、sysctl KERN_PROC、clone 检测
反 hook: 函数头字节比对、GOT 项区间校验、PLT 完整性、CRC 自检、inline hook 扫描
反 dump: 内存节加密、按需解密、mmap 权限动态切换（先 RX 后 RW）
反注入: 校验 /proc/self/maps 模块列表、校验 dlopen 调用栈、检测匿名可执行段
```

应对顺序：先定位（用硬件断点或内核视角观测，不改目标字节），再决定是 patch、hook 检测函数、还是连检测逻辑一起绕过（把校验函数的输入参数改成"合法"的）。

## 0x06 分析流水线建议

版本一更新就重来，是没建立流水线。固定五步，每次只重跑：

1. 记录版本指纹（包名、versionCode、签名哈希、so 的 md5）
2. 静态初筛（加固类型、so 导出表、字符串特征）
3. 环境过检测（用固定 profile）
4. 采集点探针 + 抓包对齐
5. 结论落表（新增了哪些检测项、哪些字段变了）

第 5 步的表格是资产。三个月后它比任何单次分析结论都值钱。
