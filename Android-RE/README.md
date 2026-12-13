# Android 逆向与设备完整性笔记

从 Linux 文件对象、ELF 装载和 Android 系统服务出发，读懂设备完整性诊断中的原始观察、覆盖状态和卡片结论。案例使用 [Duck Detector Build 1173](https://github.com/eltavine/Duck-Detector-Refactoring/releases/tag/nightly-2026-12-07-5fce0b26) 的源码，提交为 `5fce0b26e916dc72eaa9f3f4586df92e6ca0635b`。文中对该构建的描述不自动外推到后续版本。

| 章节 | 阅读重点 |
| --- | --- |
| [RE00 Linux 基础](RE00-linux.md) | 路径、inode、文件描述符、VFS、挂载命名空间 |
| [RE01 ELF 与内存](RE01-elf-memory.md) | VMA、ELF 段、GOT、RELRO 与内容比较 |
| [RE02 Android 架构](RE02-android-architecture.md) | Binder、PackageManager、FUSE 与属性系统 |
| [RE03 Android 安全模型](RE03-android-security.md) | UID、SELinux、AVB 与密钥证明 |
| [RE04 ART 与注入](RE04-art-zygote.md) | Zygote 派生、ART、加载器与观察进程 |
| [RE05 诊断与对照实验](RE05-evidence-method.md) | 采样、对照、误报与归因边界 |
| [RE06 Duck Detector 案例](RE06-duck-detector.md) | 模块出处、源码对应和总览结果的局限 |

先从 [RE06](RE06-duck-detector.md) 看完整案例，遇到挂载、包可见性或证书链问题时，再回到对应基础章。
