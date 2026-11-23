---
title: 12 Debugger 脱壳：查壳、等 OEP、dump 与 IAT 重建
date: 2026-11-20T23:10:55+08:00
lastmod: 2026-11-20T23:10:55+08:00
---

# 12 Debugger 脱壳：查壳、等 OEP、dump 与 IAT 重建

# 12 Debugger 脱壳

壳（packer）做的事只有两件：**把原始代码压起来或加密起来**，**在运行前把自己解回去**。所以脱壳的本质是：等它把自己解开、跳回原入口的那一刻，把内存里的干净镜像落地，再把被壳改坏的导入表修回去。

> 看雪式复盘原则：先判断有没有壳、是什么壳，再决定「脱」还是「带壳调」；先确认 OEP 是真入口，再谈 dump；dump 完先修 IAT，再谈能不能跑。

## 0x00 先给结论

- 壳的运行顺序：壳入口（EP）→ 解压/解密 → 修复原始代码的 IAT → ​`jmp OEP`​。**OEP 是原程序的第一条指令**，不是 ​`main`。
- 脱壳三件事：**等 OEP、dump 内存、重建 IAT**。三件缺一件，产物就是废的。
- 90% 的失败死在 IAT 没修：能 dump 出来、双击闪退、显示「不是有效的 Win32 应用程序」。
- 判断优先看：区段名、入口点位置、导入表数量、熵值。UPX 这类压缩壳 ​`upx -d` 一把梭，不用动调试器。
- 加密壳 / 虚拟化壳（VMProtect、Themida、Enigma）不要追求「完整脱」：脱出来也跑不了，改用「带壳调试 + 内存断点 + 取解密后数据」。
- 反调试要在**调试器启动之前**过掉（ScyllaHide 先注入），进了壳再想补，基本是重开。

## 0x01 壳的分类与对策

|类型|代表|特征|对策|
| --------------| ------------------------------------| --------------------------------------| ---------------------------------|
|压缩壳|UPX、FSG、MPRESS、nPack、PECompact|区段少、导入表极小、熵高|`upx -d` 或手脱，简单|
|加密壳|ASPack、Enigma、Obsidium|EP 乱、花指令、反调试|ESP 定律 + dump + 修 IAT|
|虚拟化壳|VMProtect、Themida、SafeEngine|`.vmp0/.vmp1`、代码被翻译成 VM 指令|不脱，带壳调 + 定位关键比较|
|资源/安装壳|InnoSetup、NSIS|不是壳，是安装包|用 innoextract / 7z 直接解|
|托管代码|.NET、Java|IL/字节码，不是机器码|de4dot / dnSpy / jadx|
|Android 加固|360 加固、梆梆、腾讯乐固|APK 里 dex 很小、带 libjiagu 之类 so|frida-dexdump / FART（见 0x09）|

选择顺序：**先** ​**​`upx -d`​**​ **试 → 不行再上调试器 → 虚拟化壳直接换思路**。

## 0x02 查壳：四看一算

### 四看

```text
1. 看区段：UPX0/UPX1、.aspack、.nsp0、.vmp0、.enigma1   → 直接点名
2. 看入口：EP 不在 .text 里，或 EP 处是 pushad/pushfd + call
3. 看导入：IAT 只有 LoadLibraryA + GetProcAddress 两项，剩下靠壳自己填
4. 看大小：Raw 很小而 Virtual 很大（UPX0 常见 VirtualSize 远大于 SizeOfRawData）
```

### 一算（熵）

```python
import math, pefile

pe = pefile.PE("target.exe")
for s in pe.sections:
    data = s.get_data()
    if not data:
        continue
    freq = [0] * 256
    for b in data:
        freq[b] += 1
    ent = -sum((c / len(data)) * math.log2(c / len(data)) for c in freq if c)
    print(s.Name.decode(errors="ignore").strip("\x00"),
          hex(s.VirtualAddress), "entropy=%.2f" % ent)
```

判读：

- 熵 > 7.0 且区段名可疑 → 压缩/加密
- 全部区段熵都很低 → 没壳，可能是花指令或纯算法题
- 只有一个区段熵高（​`.text`）→ 局部加密（SMC），不是壳

工具：​`DIE`​（Detect It Easy，首选）、​`exeinfoPE`​、​`PEiD`（老，特征库旧）。

## 0x03 环境准备（x64dbg）

|组件|作用|设置|
| -------------| ------------------| -------------------------------|
|`Scylla`|dump + IAT 重建|放进 ​`x64dbg/plugins`，位数对应|
|`ScyllaHide`|过反调试|Options 里勾好 profile，**启动前注入**|
|`OllyDumpEx`|另一套 dump 方案|IAT 页选 Scylla 方法|
|`xAnalyzer`|反汇编增强|识别 API 参数、库函数|
|`TitanHide`​ / ​`SharpOD`|驱动级隐藏调试器|需要管理员 + 关签名校验，慎用|

调试器设置：

```text
选项 → 首选项 → 事件：勾 System Breakpoint、Entry Breakpoint，其余 DLL 加载/卸载全部取消
选项 → 异常：默认全部「忽略」（除个别壳故意用异常做流程，见 0x03 方法 4）
视图：CPU + 内存布局 + 堆栈 + 断点 四个窗口常开
```

关 ASLR（方便地址复现，可选）：

```text
CFF Explorer → Optional Header → DllCharacteristics → 去掉 DYNAMIC_BASE
```

## 0x04 找 OEP 的六种方法

### 方法 1：ESP 定律（首选，适合 pushad/pushfd 型壳）

原理：壳入口用 ​`pushad`​/​`pushfd`​ 保存现场，跳到 OEP 前必然 ​`popad`​/​`popfd` 恢复。所以在栈上「保存现场的位置」下硬件访问断点，恢复现场那一刻就会断下。

```text
1. 停壳 EP，看是不是 pushad（x64 常见 pushfq + 一堆 push）
2. 单步 F8 走过 pushad/pushfd，此时 ESP 已减
3. 内存窗口跟随 ESP（右键 → 在内存窗口跟随 → ESP）
4. 在该地址下硬件断点：断点 → 硬件访问 → 字（Word）
5. F9 运行，断下时看 ESP 附近的 4/8 字节 —— 这就是 OEP（或 OEP 附近）
6. 在内存窗口对那个值「反汇编跟随」，右键 → 跟随目标 → 确认是原始入口
```

残影法（当壳不使用 pushad 时）：壳跳到 OEP 处，EP 区段是被写过的新页，在壳代码里对 ​`.text` 区段下「内存访问断点（写入）」→ F9，命中点就在解压循环之后。

```text
调试 → 内存断点 → 在 .text 起始地址下「写入」断点
```

### 方法 2：区段执行断点（跨段跳转法）

壳代码通常在独立区段（​`UPX1`​、​`.aspack`​）。原代码在 ​`.text`​，第一次执行 ​`.text` 的时刻就是 OEP（或极接近）。

```text
1. 内存布局里找到原程序 .text 的起始地址
2. 对该地址下硬件执行断点（bph addr, x）
3. F9，命中即为 OEP 附近
```

缺点：如果是「先解密、后写入、再跳转」的壳，​`.text` 可能被反复写，得配合方法 1。

### 方法 3：API 断点（按壳类型挑）

壳在跳 OEP 前一般会调用几个固定 API：

|API|断下来的时机|
| ---------------------| ------------------------------|
|`GetCommandLineA/W`|接近 OEP（C 运行时初始化前）|
|`GetVersion`​ / ​`GetVersionExA`|同上|
|`GetModuleHandleA`|获得自身模块基址，常在解压中|
|`VirtualAlloc`​ / ​`VirtualProtect`|分配/改保护后，解密完成|
|`LoadLibraryA`​ / ​`GetProcAddress`|壳自己修 IAT 时|
|`GetProcAddress` 之后返回到壳里|IAT 修完，快跳 OEP 了|

命令：

```text
bp GetCommandLineA
bp GetVersion
bp VirtualProtect
```

在 ​`GetCommandLineA`​ 断下后，看调用栈返回到哪；栈上常有 OEP 值，或在返回后 ​`F8`​ 一路跟到 ​`jmp`。

### 方法 4：最后一次异常法

原理：壳大量使用异常（​`int3`​、​`0xC0000005`）做流程控制，它自己带 SEH 处理。把调试器对异常的「忽略」全开，让壳自己跑完异常流程，最后一次异常处理结束后，壳就跳 OEP 了。

```text
选项 → 异常 → 全部勾选「忽略」（忽略所有异常）
F9 一直跑，直到停在某个 jmp/ret 附近
此时单步 F7/F8 跟几步，通常会落到 OEP
```

注意：这只对「用异常保护壳代码」的壳有效；对普通压缩壳反而会跳过断点。

### 方法 5：栈回溯法（壳用 call/ret 混淆时）

壳用 ​`call`​ 把返回地址压栈，再 ​`ret` 跳到 OEP。此时栈顶就是 OEP。

```text
1. 在 ep 附近找到 call 后紧跟 ret / add esp 的模式
2. F7 进入 call，看要 ret 到的地址
3. 或者在壳的退出口下断，看栈顶
```

### 方法 6：特征定位（编译语言特征）

|特征|说明|
| ----------------------------| -----------------------------|
|`push ebp; mov ebp, esp; ...`|MSVC 的 mainCRTStartup 入口|
|Delphi：​`push ebp; mov ebp,esp; add esp,-0x...`​ 后跟一堆 ​`xor eax,eax`|Delphi 程序 OEP 很规律|
|`GetModuleHandleA`​ 后跟 ​`cmp eax, ...`|常见 MSVC 启动代码|
|OEP 处 ​`jmp`​ 到 ​`__security_init_cookie`|VS 编译特征|

工具：​`PEiD`​ 的 OEP Finder 插件、​`OllyDumpEx` 的 "Find OEP by Section Hop"。

## 0x05 dump：三种工具

### OllyDumpEx（推荐，能顺手修 IAT）

```text
1. 确认停在 OEP
2. Plugins → OllyDumpEx → Dump
3. Dump 页：Base 保持原 ImageBase，勾 Rebuild Import
4. IAT 页：Method = Scylla，勾 "Fix IAT"，Autosearch 后确认 RVA/Size
5. Dump 保存为 unpacked.exe
```

### Scylla（独立，dump + 修 IAT 一条龙）

```text
1. x64dbg 停在 OEP
2. Plugins → Scylla
3. OEP 填当前 EIP/RIP（点 "IAT Autosearch" 前的 OEP 框能从调试器取）
4. IAT Autosearch → Get Imports
5. Dump → 保存；再 Fix Dump 选刚保存的文件
```

### 内存 dump（当壳把内存改了但文件不变）

```text
1. x64dbg 命令：dump 00400000, 200000, "C:\out\mem.bin"       （起始地址、大小、输出）
2. 或用 Process Hacker → 进程 → 内存 → 右键 dump
3. 或用 pe-sieve / HollowsHunter 扫内存里被解包的镜像
```

x64dbg 常用命令：

```text
dump 00400000, 100000, "C:\out\dumped.bin"   # 导出内存
savedata "C:\out\patch.bin", 00401000, 100  # 导出片段
bph 00401000, x                              # 硬件执行断点
bpm 00401000, w                              # 内存写入断点
run                                          # F9
rtu                                          # 运行到返回
```

## 0x06 IAT 重建（Scylla 详细流程）

IAT（导入地址表）在壳里会被加密/打乱，dump 出来的是壳重填过的地址，必须重建。

```text
1. Scylla → OEP 填正确（错一个字节，IAT 全错）
2. IAT Autosearch
   - 搜索范围：默认按 OEP 向前/向后，或手动指定（看壳修复 IAT 的循环在哪）
   - 报 "No IAT found!" → 手动把范围填在「壳填 IAT 的地方」
3. Get Imports
   - 有效的显示函数名，无效的标红（Invalid / 空）
4. 处理无效项
   - 右键 → "Show Invalid" → 看地址 → 去反汇编找 call [xxx] 猜函数
   - 右键 → "Follow in Disassembler"，看调用后的参数特征（谁 push 了字符串）
   - 右键 → "Fix Selected"，手填函数名 / 序号
5. 无效项清零后，先 Dump（保存文件），再 Fix Dump（选刚存的文件）
6. 验证：x64dbg 载入新文件，F9 能否跑到主界面；导入表用 CFF Explorer 检查
```

判断「IAT 修好没」：导入表里每个 DLL 都有函数、地址落在 ​`KERNEL32`​/​`USER32` 等模块范围内、没有 0x00000000 或 0xFFFFFFFF 的项。

### 常见报错对照

|现象|原因|处理|
| ---------------------| -----------------------------------------| ----------------------------------------------|
|`IAT Autosearch` 找不到|OEP 错 / IAT 被壳放在非标准位置|手填范围，或从壳的 IAT 填充循环处取地址|
|`Get Imports` 大量 Invalid|dump 时刻早于「壳完成 IAT 修复」|回到更晚的时机再 dump（在 OEP 处必须已修好）|
|修完启动 0xC0000005|ImageBase 变了但重定位表没修|保持原 ImageBase dump|
|启动闪退无报错|IAT 有条目指向 shellcode 区（壳的残留）|找对应项改成正确的 API|
|`找不到入口点`|OEP 填成了 ​`main` 而不是 CRT 入口|回到 ​`push ebp; mov ebp,esp` 那一条|

## 0x07 修 PE 头与区段（dump 完跑不起来时）

壳把内存里的节展开成「虚拟大小」，dump 出来的文件头部仍写着旧的 ​`SizeOfRawData`，所以要按对齐重新打包。

|字段|含义|修法|
| ------| -------------------------------| --------------------|
|`FileAlignment`|文件对齐（常见 0x200/0x1000）|保持原值|
|`SectionAlignment`|内存对齐（常见 0x1000）|保持原值|
|`SizeOfRawData`|该节在文件里占多少|改成 ​`align(VirtualSize, FileAlignment)`|
|`VirtualSize`|该节在内存里多大|保持|
|`SizeOfImage`|整个镜像大小|`align(最后一节 VA+VirtualSize, SectionAlignment)`|
|`AddressOfEntryPoint`|入口 RVA|填 OEP - ImageBase|
|`CheckSum`|可选|无所谓，驱动才校验|

先看现状：

```python
import pefile

pe = pefile.PE("dump.exe", fast_load=True)
oh = pe.OPTIONAL_HEADER
print("ImageBase  ", hex(oh.ImageBase))
print("EP RVA     ", hex(oh.AddressOfEntryPoint))
print("SizeOfImage", hex(oh.SizeOfImage))
print("FileAlign  ", hex(oh.FileAlignment), "SectionAlign", hex(oh.SectionAlignment))
for s in pe.sections:
    print(s.Name.decode(errors="ignore").strip("\x00"),
          "VA=%#x" % s.VirtualAddress,
          "VSize=%#x" % s.Misc_VirtualSize,
          "Raw=%#x" % s.SizeOfRawData,
          "PtrRaw=%#x" % s.PointerToRawData)
```

改字段用 **PE-bear / CFF Explorer**（GUI 改完立刻生效，比脚本安全）；重新按对齐搬数据用 **LordPE → Rebuild PE**：

```text
LordPE → 选中进程或文件 → 区域表右键 → Rebuild PE
（会按 VirtualSize 重新生成文件，自动改 SizeOfRawData / SizeOfImage）
```

手工步骤（无工具时）：

```text
1. 每节：把 VirtualSize 按 FileAlignment 向上取整，作为 SizeOfRawData
2. 重新计算 PointerToRawData：从 PE 头结束处按 FileAlignment 依次排
3. 把每节数据从 dump 里按 VA 拷到新偏移
4. SizeOfImage = align(末节 VA + VirtualSize, SectionAlignment)
5. AddressOfEntryPoint = OEP - ImageBase
```

## 0x08 反调试与对策

### 常见检测点

|检测|位置/API|对策|
| ---------------| ----------------------------------------------------| ---------------------------------------|
|`PEB.BeingDebugged`|`fs:[0x30]+2`|ScyllaHide 自动改|
|`PEB.NtGlobalFlag`|`fs:[0x30]+0x68`(x86) / +0xBC(x64)|同上|
|`IsDebuggerPresent`|kernel32|hook 返回 0|
|`CheckRemoteDebuggerPresent`|kernel32|hook|
|`NtQueryInformationProcess`|ProcessDebugPort(7)/Flags(0x1F)/ObjectHandle(0x1E)|ScyllaHide 拦|
|`NtSetInformationThread`|`ThreadHideFromDebugger`(0x11)|hook 后忽略|
|时间差|`rdtsc`​、​`GetTickCount`​、​`QueryPerformanceCounter`|ScyllaHide 时间防护 / 手动 patch 比较|
|硬件断点检测|`GetThreadContext` 读 Dr0-Dr3|少用硬件断点，或 hook|
|`int3` 扫描|读自己代码找 0xCC|用硬件断点代替软件断点|
|父进程检测|`CreateToolhelp32Snapshot` 查父进程名|x64dbg 改名 / hook|
|窗口/进程枚举|`EnumWindows` 找 OllyDbg 窗口|ScyllaHide 隐藏|
|异常反调试|壳用 SEH 吃掉异常|开「忽略异常」并按壳的流程走|

### ScyllaHide 正确用法

```text
1. x64dbg → 插件 → ScyllaHide → Options
2. Profile 选对应壳：VMProtect / Themida / Normal
3. 勾选：BeingDebugged、NtGlobalFlag、HeapFlags、NtQueryInformationProcess、
        NtSetInformationThread、时间防护、隐藏调试器窗口
4. 关键：先在 Options 里保存，再「启动进程」——注入必须发生在目标进程启动前
5. 已经附加（Attach）的情况下，用 ScyllaHide 的 "Inject" 按钮补注入
```

### 手动 patch（理解原理用）

```text
IsDebuggerPresent:
  8B FF 55 8B EC 64 A1 30 00 00 00  ...
  改成: 33 C0 C3                     （xor eax,eax; ret）

PEB.BeingDebugged:
  mov eax, fs:[0x30]
  movzx eax, byte [eax+2]     → xor eax,eax 或直接 nop 掉

NtQueryInformationProcess:
  在 x64dbg 里 bp ntdll.NtQueryInformationProcess，在函数里把
  ProcessDebugPort(7) / ProcessDebugFlags(1F) 的返回改成 STATUS_SUCCESS + 0
```

x64dbg 打补丁：

```text
右键指令 → 汇编（Space）→ 改指令 → 右键 → 复制到可执行 → 保存文件
```

## 0x09 Android 加固脱壳（同一类问题的移动端形态）

PC 上要 OEP，Android 上要的是**解密后加载到内存的 dex**。

```bash
# 判断是否加固：dex 数量少、lib 里有加固 so
unzip -l app.apk | grep -E "\.dex|\.so"
# libjiagu.so(360) libshell.so(腾讯乐固) libDexHelper.so(梆梆) libnesec.so(网易易盾)

# frida-dexdump（最常用）
pip install frida-dexdump
frida-dexdump -U -f com.target.app
# 产物在 ./dexdump 或当前目录，直接 jadx 打开

# 通用 frida 脚本（FRIDA-DEXDump）
frida -U -f com.target.app -l frida_dexdump.js --no-pause
```

其他路线：

```text
FART      改 ART 的 dump 点（适合抽取壳）
youpk     定制 ART，主动调用所有方法后 dump
BlackDex  手机端一键脱壳 App
```

和 PC 的对应关系：​`libxxx.so`​ 相当于壳代码，​`ClassLoader`​ 的 DexFile 相当于 OEP 后的原始模块，dump 点是 ​`OpenDexFile`​ / ​`DefineClass` 之后。

## 0x10 CTF 里的四类壳题

|题型|特征|打法|
| --------------| ------------------------------------| --------------------------------------|
|标准壳|UPX/ASPack 特征明显|`upx -d`，或 ESP 定律 + Scylla|
|自定义简单壳|区段名自定义、解密循环短|在解密循环后的写入处下内存断点，dump|
|花指令 + 壳|大量 ​`jmp`/垃圾字节，IDA 反编译失败|先过花（脚本去花/nop），再脱|
|VM 壳|`.vmp0`、指令解释器|不脱，带壳跑，定位输入校验的 compare|
|反调试壳|启动即退出|先过反调试，再谈 OEP|

自定义壳的通用打法（最常考）：

```text
1. 跟踪到解密循环：常见 xor/rol/add 逐字节处理 .text
2. 循环退出条件：指针走完 SizeOfCode
3. 在循环后的第一条「跳到新代码」的地方下断
4. 或对 .text 下内存写入断点，命中后看 EIP 是否已进入 .text
5. dump → Scylla 修 IAT → 用 IDA 静态分析
```

异或壳的 Python 还原（当解密算法和密钥已知时，比动态更快）：

```python
data = bytearray(open("target.exe", "rb").read())
start, size, key = 0x400, 0x2000, 0x5A     # 从调试器里读出来的参数
for i in range(size):
    data[start + i] ^= key
open("unpacked.exe", "wb").write(data)
```

## 0x11 实战 checklist

```text
[ ] DIE 查壳，看区段名与熵
[ ] upx -d 试一次（是 UPX 就直接结束）
[ ] x64dbg 载入，ScyllaHide 先配好再启动
[ ] 停在 EP，判断壳类型（pushad / 花指令 / VM）
[ ] ESP 定律或区段执行断点找到 OEP（确认是 push ebp;mov ebp,esp 那种入口）
[ ] 在 OEP 处 dump（OllyDumpEx 或 Scylla）
[ ] Scylla 修 IAT，无效项清零
[ ] 载入 dump，能跑到主界面/命令行
[ ] 修不动的用 PE-bear 改 SizeOfImage / SizeOfRawData
[ ] IDA 静态分析 dump 后的代码，回到题目本身
```

## 0x12 常见坑

- **在壳代码里 dump**：dump 出来的是壳的镜像，IDA 里看到的全是解压循环。确认 EIP 已经在原 ​`.text` 里。
- **OEP 选成** ​**​`main`​**​：CTF 里 main 之前的 CRT 初始化也会调用 API，别把它当入口。特征是 ​`push ebp; mov ebp, esp`​ 之后跟 ​`call __security_init_cookie`。
- **IAT 没修完就跑**：双击闪退，别怀疑壳没脱干净，先看导入表有没有 0 项。
- **换了 ImageBase**：ASLR 打开时每次基址不同，dump 时保持原值，或 dump 后手动改回并修重定位。
- **软件断点被壳扫到**：壳会扫 0xCC，一断就反调试退出。改用硬件断点（​`bph`）。
- **ScyllaHide 附加后才开**：反调试已经触发过了，改设置无用，重开并先注入。
- **内存断点范围太大**：在整段 ​`.text` 上下写入断点，命中几百次。缩小到刚解密的区域，或用条件断点。
- **64 位程序用 32 位工具**：Scylla、x64dbg、dump 工具必须位数一致，混用直接报错。
- **dump 里带着断点字节**：dump 前把所有软件断点清掉（​`bc`），否则 0xCC 会留在文件里。
- **Android 只 dump 到一个 dex**：加固常多 dex + 动态加载，多 dump 几次，或者等 App 跑起来再 dump。
