# RE01 · ELF 与内存证据

ELF 程序头给出装载视图。`PT_LOAD` 说明文件区间如何映射到内存，`PT_GNU_RELRO` 描述重定位完成后应受只读保护的区域。读某个地址前，应先定位它所属的映射、装载段和文件偏移。落在段的纯内存区域时可能没有对应磁盘字节。 [ELF 规范](https://refspecs.linuxfoundation.org/elf/gabi4+/ch5.pheader.html)

| 观察渠道 | 能说明什么 | 边界 |
| --- | --- | --- |
| `maps` / `smaps` | VMA 地址、权限、文件身份及各类页统计 | VMA 只描述该进程在采样时的地址空间 |
| 装载器公开或内部记录 | 装载器登记的 ELF 对象与程序头 | 应和 VMA 分别理解，运行时也会产生匿名映射 |
| 指令入口或 GOT 目标 | 入口的控制流、已解析的间接调用地址 | 指令变化和目标地址变化属于不同检查 |
| 内存与同一 backing ELF | 已映射指令是否与对应的文件内容一致 | 文件身份、偏移、实际字节范围和二次采样都影响结论 |

`Private_Dirty` 是按映射统计的页状态。重定位和运行时写入也可能产生私有脏页，指令内容变化应通过可执行字节对照判断。路径字符串、设备号和 inode 应一起检查，避免把同名的两个文件误作同一 backing ELF。 [Linux procfs](https://docs.kernel.org/filesystems/proc.html)

Build 1173 的 Memory 分开检查符号解析、函数入口、VMA 与链接器记录、ELF 内容及信号处理器。看到某个地址或可执行匿名页，先判断是代码、JIT 缓存还是数据区，再看是否存在其他观察能够佐证。 [Memory 证据记录](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/memory/EVIDENCE.md) · [RE04 采样进程](RE04-art-zygote.md)
