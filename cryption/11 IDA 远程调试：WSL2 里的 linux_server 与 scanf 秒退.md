---
title: 11 IDA 远程调试：WSL2 里的 linux_server 与 scanf 秒退
date: 2026-11-20T22:59:57+08:00
lastmod: 2026-11-20T22:59:57+08:00
---

# 11 IDA 远程调试：WSL2 里的 linux_server 与 scanf 秒退

# 11 IDA 远程调试：WSL2 里的 linux_server 与 scanf 秒退

# IDA 远程调试：三层链路、远程路径与 stdin 的真相

IDA 在 Windows 上分析 ELF，真正执行 ptrace 的是目标 Linux 里的 ​`linux_server`。中间隔着 WSL2 的 NAT 转发，隔着远程路径与本地路径的换算，还隔着一条最容易忽略的事实：被调试程序的标准输入输出继承自 stub，而不是来自 IDA。

> 看雪式复盘原则：先确认谁在真正执行，再确认路径属于哪一端；先确认 fd 指向什么，再讨论程序为什么不停。

## 0x00 先给结论

- 远程调试不是"IDA 在调试"，而是"​`linux_server` 在调试，IDA 通过 TCP 遥控它"。stub 死，调试必然断。
- `Application`​ / ​`Directory`​ / ​`Input file`​ 三栏全部按**远程 Linux 路径**解析，右边那个 ​`...` 是历史下拉，不是文件浏览器。填 Windows 路径必然 exec 失败。
- 被调试进程的 stdin/stdout **继承 stub 的 fd**。stub 的 fd0 是 ​`/dev/null`​ 时，​`scanf` 第一次读就拿到 EOF，程序一路跑到底 —— 这就是"按 F9 程序直接结束"的全部原因。
- 程序的 ​`printf` 不会出现在 IDA 的 Output window。Output window 是调试器消息窗口；程序输出打在 stub 的终端里。
- 端口被占、Ctrl+Z 挂起、stub 版本不匹配，是这套链路上最高频的三个非代码故障。

## 0x01 三层链路与各自职责

```
┌────────────────────┐   TCP 127.0.0.1:23946   ┌──────────┐  ptrace  ┌────────────┐
│ IDA Pro (Windows)  │ ──────────────────────► │ wslrelay │ ───────► │linux_server│──► 目标进程
│ UI + 符号库 IDB     │ ◄────────────────────── │ 端口转发  │ ◄─────── │  (WSL)     │◄── 目标进程
└────────────────────┘   内存/寄存器/事件 RPC    └──────────┘          └────────────┘
```

|层|位置|职责|坏了的表现|
| --------------| ---------------------------| ---------------------------------------| ------------------------|
|IDA Pro|Windows，本例 ​`E:\tool\idaa`（9.1）|界面、符号库、下发 RPC|断点画不出、连接报错|
|wslrelay|Windows 进程|把 ​`localhost:23946` 转发进 WSL2|积极拒绝 / 超时|
|linux_server|WSL，​`~/ida/linux_server`|fork 目标、ptrace、读写内存、维护会话|日志里 ​`PID: -1`、exec 失败|
|目标进程|WSL，​`~/ctf/current/`|被 ptrace 咬住的对象|行为不符预期|

关键推论：**stub 的 stdin/stdout/环境/工作目录，就是被调试进程的**。所有"输入输出诡异"的问题都从这一条派出来。

## 0x02 环境搭建：stub 必须前台跑在终端里

### 取对 stub

IDA 安装目录 ​`dbgsrv\`​ 下：​`linux_server`​（64 位）、​`linux_server32`​（32 位）、​`android_server*`​。**必须与 IDA 同版本**，混版本握手会报 ​`incompatible version`。

```bash
mkdir -p ~/ida
cp /mnt/e/tool/idaa/dbgsrv/linux_server ~/ida/linux_server
chmod +x ~/ida/linux_server
```

### 前台执行（原始方法）

```bash
cd /home/lenovo/ida
./linux_server -p23946 -K -v
```

看到 ​`Listening on :::23946 (my ip 172.22.24.215)...` 即上线。

这个终端从此是双重身份：

- 被调试程序的**屏幕**：​`printf` 内容打在这里；
- 被调试程序的**键盘**：​`scanf` 的输入也在这里敲。

`Ctrl+C` 退出 stub。

### 选项表

|选项|全名|作用|不加的后果|
| -------------| ---------------| ------------------------| --------------------------------------------|
|`-p 23946`|`--port-number`|监听端口|端口写错则连不上|
|`-i 0.0.0.0`|`--ip-address`|绑定网卡|**绑 127.0.0.1 会让 wslrelay 连不进来**，WSL2 是 NAT|
|`-v`|`--verbose`|打印全部调试 RPC|日志干净，只剩 Listening/Accepting/Closing|
|`-t`|`--no-tls`|强制明文 TCP|默认按是否给证书决定|
|`-P xxx`|`--password`|连接密码|设了必须与 IDA 的 Password 一致|
|`-K`|`--on-stop-kill-process`|会话结束即杀被调试进程|残留僵尸 debuggee|
|`-c`​ / ​`-k`|证书链 / 私钥|TLS 加密调试通道|仅加密场景需要|

注意 stub 的 help 里 ​`-k`​ 被占了两次（​`--privkey-file`​ 与 ​`--on-broken-connection-keep-session`​），断线保持会话要写全名。​`-p23946`​、​`-p 23946`​、​`--port-number=23946` 三种写法等价。

### 反例：后台跑

```bash
nohup ./linux_server -p23946 &      # ✗ stdin 变 /dev/null 之类
```

或 systemd ​`Type=simple`​ 直接 ​`ExecStart=.../linux_server`​。systemd 给服务的 stdin 是 ​`/dev/null`，直接触发下一节的问题。真需要常驻，用 tmux 托管拿一个 pty：

```bash
tmux new-session -d -s ida-stub '/home/lenovo/ida/linux_server -p23946 -K -v'
tmux attach -t ida-stub      # 要输入/看输出时进去，Ctrl+B 再按 D 退出
```

## 0x03 IDA 侧字段：全部是远程路径

|字段|真实含义|该填|
| -----------------| -------------------------| -------------|
|Application|远程要 ​`execve()` 的文件|`/home/lenovo/ctf/target`|
|Input file|远程文件，作为目标 **stdin**|留空，**别填二进制本身**|
|Directory|远程 cwd|`/home/lenovo/ctf/current`|
|Parameters|传给目标的 argv[1..]|按需|
|Environment|环境变量，每行一条 ​`NAME=VALUE`|通常空|
|Hostname / Port|stub 地址|`127.0.0.1`​ / ​`23946`|
|Password|stub 用 ​`-P` 时才有|空|

两个容易误解的点：

1. IDA 本地打开的那个 ELF（生成 ​`.idb/.i64`​）是**静态数据库**，与远程执行的那份是两个文件。md5 一致则地址一一对应，不一致则断点全歪。
2. 勾上 ​`Save network settings as default` 后，"Start process"永远只需要按 OK。

### 路径固定策略

每次换样本都改两栏太蠢，用软链轮换：

```
~/ctf/
├── target   -> current/<当前样本>       # Application 永远填这个
├── current/                             # Directory 永远填这个
└── run.sh                               # 无缓冲启动器
```

换样本只改软链。​`target` 是软链不影响 exec 与 ptrace：exec 会解到真身，pid 不变。

## 0x04 核心坑：无 tty 时 scanf 立刻 EOF

### 症状

程序里有 ​`scanf`​/​`read`​/​`fgets`​，但按 F9 后**程序直接跑完退出**，断点根本停不住，也谈不上去输入。

### 诊断

```bash
readlink /proc/$(pgrep -x linux_server)/fd/0
# /dev/pts/4  → 好，scanf 会阻塞等输入
# /dev/null   → 病，scanf 立刻 EOF
```

本次实测的坏状态（systemd ​`Type=simple` 托管）：

```
fd0 -> /dev/null
fd1 -> socket:[18171]
fd2 -> socket:[18171]
```

而 journal 里躺着目标程序自己的输出，证明它确实跑过、只是读到 EOF 直接算完了：

```
linux_server[2031]: please input your flag:Wrong
```

### 修法

|方案|做法|输入在哪|
| ---------------------| ------------------------| --------------------------|
|前台跑 stub（推荐）|`./linux_server -p23946 -K -v`|那个终端|
|tmux 托管|`tmux new-session -d ...`|`tmux attach` 后|
|Input file|IDA 里填远程文本文件|不用交互，启动即读到 EOF|
|patch 内存|断在 read 之后改缓冲区|不用输入|

`Input file` 是最省事的绕开方式：stdin 被显式重定向到文件，与 stub 有没有 tty 无关，每按一次 F9 喂一次完整输入，反复试值最快。

```bash
echo "flag{test}" > /home/lenovo/ctf/current/in.txt
# IDA: Input file = /home/lenovo/ctf/current/in.txt
```

## 0x05 输出为什么看不见：libc 三档缓冲

|stdout 连接对象|缓冲模式|何时刷出|
| ----------------------| ----------| -----------------------|
|tty|行缓冲|遇 ​`\n` 或缓冲满|
|管道 / socket / 文件|**全缓冲**|攒满 4096 字节或 ​`exit()`|
|显式 ​`setvbuf`|按设置|按设置|

`printf("please input your flag:")`​ 不带换行，进缓冲区；紧接着 ​`read` 阻塞，缓冲区就一直躺着。终端里直接跑能看到，因为它接的是 tty。

实测（同一份文件）：

```bash
timeout 2 bash -c 'sleep 5 | ./target'                                              # 一个字都没有，rc=124
timeout 2 bash -c 'sleep 5 | LD_PRELOAD=/usr/libexec/coreutils/libstdbuf.so _STDBUF_O=0 ./target'
# please input your flag:                                                            # 立刻可见
```

### 无缓冲启动器

```sh
#!/bin/sh
# ~/ctf/run.sh
echo "[idadbg] wrapper active -> $(readlink -f /home/lenovo/ctf/target)"
exec /usr/bin/stdbuf -o0 /home/lenovo/ctf/target "$@"
```

`Application`​ 填 ​`run.sh`​。​`stdbuf`​ 靠 ​`LD_PRELOAD=libstdbuf.so`​ + ​`_STDBUF_O=0`​ 在 main 之前 ​`setvbuf(_IONBF)`​；全程 ​`exec`，pid 不变，ptrace 不掉。

第一行 ​`echo` 是自检：Output 里出现它 = 远程 exec 成功 + I/O 通道通 + 无缓冲生效，三件事同时成立。

注意 ​`script`​、​`unbuffer`​ **不能当 Application**：它们 fork 子进程，IDA 咬住的是父进程，断点全部落空。它们只能用于"先起好再 attach"。

## 0x06 完整实战：GUET2019_encrypt_rc4

样本为 x86-64 动态链接 ELF（GCC 5.4 / Ubuntu 16.04 编译，10536 字节），运行时 ​`please input your flag:` 后阻塞读输入。

### 一次性配置

```bash
# WSL 侧
mkdir -p ~/ctf/current ~/ida
cp /mnt/e/tool/idaa/dbgsrv/linux_server ~/ida/ && chmod +x ~/ida/linux_server
cp "/mnt/c/Users/Lenovo/ctf-drills/challenges/GUET2019_encrypt_rc4/attachment" ~/ctf/current/
chmod +x ~/ctf/current/attachment
ln -sfn ~/ctf/current/attachment ~/ctf/target
```

### 会话

1. WSL 终端跑 ​`./linux_server -p23946 -K -v`​，确认 ​`Listening on :::23946`
2. IDA：​`Application=/home/lenovo/ctf/run.sh`​、​`Directory=/home/lenovo/ctf/current`​、​`127.0.0.1:23946`
3. `Debugger → Start process`，回到 WSL 终端

### 成功时的终端输出

```
[idadbg] wrapper active -> /home/lenovo/ctf/current/attachment
please input your flag:            ← 程序停在 scanf，等输入
please input your flag:1           ← 你在终端敲了 1
Wrong                              ← 程序读到并输出
[exit=0]
```

### stub 的 verbose 日志怎么读

|日志|含义|
| ------| -------------------------------------------------|
|`RPC: append_start_or_attach_idaregs.nregs 76`|会话初始化，IDA 下发 x86-64 的 76 个寄存器布局|
|`got event: LIB_LOADED ea=.. base=.. size=.. rebase=..`|动态库映射；​`[vdso]`​、​`ld-linux-x86-64.so.2`|
|`got event: PROCESS_STARTED base=400000 size=203000`|主模块映射，​`base=400000`​ 是非 PIE 典型值，​`ea` 为入口点|
|`get_memory_info() => 1 (qty=10)`|拿到 10 个内存段|
|`read_memory(ea=400800 size=1024) => 1024`|同步远端内存到本地视图，​`.plt`​/​`.text`​/​`.data`|
|`read_regs(tid=2372, mask=3) => 1`|读寄存器组成功|
|`read_regs(...) => -1`|**失败：进程已 exit**，不是错误，是"跑完了"|
|`rebase=FFFFFFFFFFFFFFFF`|`-1`，无重定位（按原地址加载）|

`-v`​ 会把 RPC 和程序输出混在一起；日常去掉 ​`-v`​ 只留 ​`Listening`​/​`Accepting`​/​`Closing`。

## 0x07 故障对照表

|现象|真因|处理|
| --------------------------| --------------------------------------| ----------------------------------------------|
|`由于目标计算机积极拒绝`|端口无监听（RST）|stub 没跑；​`ss -lntp \| grep 23946`|
|连接超时|包被吞|换 ​`wsl hostname -I` 的地址当 Hostname|
|`bind: Address already in use`|旧实例还占着端口（常因 Ctrl+Z 挂起）|`ida-kill`，见 0x08|
|journal 里 ​`PID: -1`|exec 失败|Application 路径错 / 无执行位 / 缺动态链接器|
|程序不停 ​`scanf`，F9 后秒退|stub 的 fd0 是 ​`/dev/null`|前台跑 stub；​`readlink /proc/<pid>/fd/0` 验证|
|程序输出看不见|输出走 stub 的 stdout，不进 IDA|看 stub 终端；或用 ​`run.sh` 去缓冲|
|断点不命中|本地 IDB 与远程文件不是同一份|`md5sum` 比对|
|`incompatible version`|stub 与 IDA 版本不一致|换同版本 stub|
|32 位缺库|无 i386 运行库|`dpkg --add-architecture i386 && apt install libc6:i386`|
|attach 不上|Yama 限制|`sysctl -w kernel.yama.ptrace_scope=0`|

## 0x08 命令与脚本

### 一键清理（含挂起进程）

```bash
# /usr/local/bin/ida-kill
pkill -9 -x linux_server 2>/dev/null
pkill -9 -x linux_server32 2>/dev/null
for pid in $(ss -lntpH 'sport = :23946' | grep -oP 'pid=\K[0-9]+' | sort -u); do kill -9 "$pid"; done
ss -lntp | grep -q ':23946' && echo "仍被占用" || echo "23946 已释放"
```

### 带端口预检查的启动器

```bash
# /usr/local/bin/ida-srv —— 顺带禁用 Ctrl+Z，杜绝挂起占端口
ss -lntp | grep -q ':23946' && { echo "端口被占，先 ida-kill"; exit 1; }
trap '' TSTP
exec /home/lenovo/ida/linux_server -p23946 -K "$@"
```

`trap '' TSTP` 之后 Ctrl+Z 无效，只能用 Ctrl+C 退出。这是从机制上消除"挂起占端口"。

### 速查

```bash
# stub 生命周期
ida-srv                     # 或 ./linux_server -p23946 -K -v
ida-kill                    # 强杀 + 释放端口
pgrep -a -x linux_server
readlink /proc/$(pgrep -x linux_server)/fd/0

# 端口
ss -lntp | grep 23946

# 验证远端文件
md5sum ~/ctf/current/attachment
```

### 换样本

```powershell
idadbg .\chall.elf                          # 拷进 WSL、chmod、刷新 target 软链、校验 md5
idadbg .\chall.elf -Extra .\libfoo.so,.\in.txt
idadbg .\chall.elf -InfoOnly                # 只报架构
idadbg -Kill                                # 清端口
```

## 0x09 踩坑清单

- **Ctrl+Z 不是退出**：它发 ​`SIGTSTP`​，进程进 ​`T`​ 状态，socket 仍 LISTEN，下一次启动 ​`bind`​ 失败。要用 ​`Ctrl+C`​（SIGINT）或 ​`kill -9`​。​`kill -9`​ 对 ​`T` 状态同样有效。
- **​`nohup`​**​  **/ systemd 直跑**会让 fd0 变 ​`/dev/null`​，​`scanf`​ EOF。要么前台，要么 tmux 拿 pty，要么 ​`Input file`。
- **Application 里的** ​ **​`...`​** ​ **是历史下拉**，不是浏览按钮；别指望它弹出文件选择框替你找远程文件。
- **IDA 的 Output window 不等于程序的终端**。程序 ​`printf` 在 stub 那一侧。
- **stub 与 IDA 必须同版本**；​`linux_server32` 只能调 32 位目标，且需要 i386 运行库。
- **静态链接程序** ​**​`LD_PRELOAD`​**​ **失效**，​`stdbuf`​ 与 ​`Environment`​ 两种去缓冲手段都不可用，只能靠 ​`Input file` 或 attach pty。
- 一个 stub 只能被一个 IDA 会话占用；要并行调试多个样本，起多个实例绑定不同端口（​`-p23947` 等），IDA 侧同步改 Port。

## 0x0A 关联

- `02 RC4：KSA + PRGA，重点盯状态数组和丢弃字节`​ —— 本题 ​`encrypt_rc4` 的核心算法，调试目标是拿住明文与密文两份缓冲区。
- `06 SMC：不是一种固定密码，而是自修改代码场景` —— 自解密样本必须在运行时 dump，远程调试的时序更真实。
- `07 Python CTF 逆向常用数据转换与 Flag 输出` —— 断到比较点时把内存读出来做候选过滤。
