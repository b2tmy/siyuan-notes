# RE00 · Linux 文件对象与挂载视图

同一个文件路径可以在不同进程里解析到不同的对象。读跨进程报告时，先记录**哪个进程、何时、从哪个入口看到了什么**。

| 对象 | 内核语义 | 读报告时怎么用 |
| --- | --- | --- |
| dentry | 表示目录项及名称查找结果 | 同一个 inode 可以经多个名字到达，例如硬链接 |
| inode | 表示文件系统中的文件对象 | 比较文件身份通常同时看设备号和 inode |
| fd 与打开文件描述 | fd 表中的整数指向打开状态，内核通常以 `struct file` 表示 | `fstat(fd)` 观察已打开对象，重新调用 `statx(path)` 会再做路径解析 |
| mount namespace | 界定进程可见的挂载树 | `/proc/self/mountinfo` 描述调用进程看到的挂载记录 |

`mountinfo` 含挂载 ID、父 ID、文件系统内根、挂载目标、设备号和文件系统类型等字段。父 ID 表达的是树关系。记录之间出现号码间断，也可能来自全局分配、释放和复用，或来自另一个命名空间里的挂载。Bind mount 可以复用已有 superblock。匿名设备号间断也有与隐藏无关的解释。 [Linux VFS](https://docs.kernel.org/filesystems/vfs.html) · [Linux procfs](https://docs.kernel.org/filesystems/proc.html)

Build 1173 的 Mount 同时看挂载表、`statx`、预加载和辅助进程记录。挂载表可保留被覆盖的记录，`statx` 返回这次查找最终落到的挂载，两次采集也不是原子的。因此单纯的 ID 间断归为 INFO，明确的 Root 管理挂载记录另有判据。记录访问失败时保留 errno 和采集位置。 [Mount 证据记录](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/mount/EVIDENCE.md)

KernelSU 的 LKM 工作模式描述 Root 组件如何进入内核。NoMount 是提供 VFS 文件呈现方案的元模块，SUSFS LKM 是内核侧实现，ReSuSFS 描述配置和脚本管理。文件呈现、内核状态和界面显示是不同的事实。 [KernelSU](https://kernelsu.org/guide/what-is-kernelsu.html) · [RE06 模块出处](RE06-duck-detector.md)
