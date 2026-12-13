# RE04 · ART、Zygote 与采样进程

Zygote 预加载常用框架资源，派生的子进程继承部分初始状态，再设置自己的 UID、SELinux 域及运行环境。App Zygote 是应用可用于隔离服务的专属派生进程。主应用、App Zygote、隔离服务及 system_server 的身份与可见范围各异。 [Android ZygotePreload API](https://developer.android.com/reference/android/app/ZygotePreload) · [Android ART](https://source.android.com/docs/core/runtime)

Zygisk Next 提供 Zygote 阶段的模块加载环境。LSPosed 提供 Xposed/ART 方法 Hook 框架。某个 Zygote 已加载模块框架，只能说明该父进程的状态。判断子进程的观察，应以它自己的类、调用栈、描述符、线程、内存映射或服务查询为准。64 位与 32 位 Zygote 的状态要分开记录。 [Zygisk Next](https://github.com/Dr-TSNG/ZygiskNext) · [LSPosed](https://github.com/LSPosed/LSPosed)

在 Build 1173，`DuckDetectorZygotePreload.doPreload()` 记录采样身份和构建，运行目录内各探针的预加载，并保留后续探针需要的结果。例如 Mount 可以比较预加载和运行时视图，SELinux 还会使用 App Zygote 采到的上下文有效性证据。采集启动失败时，相应证据归为不可用。 [预加载源码](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/sdk/runtime/src/main/kotlin/com/eltavine/duckdetector/sdk/DuckDetectorZygotePreload.kt#L36) · [Zygisk 证据记录](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/zygisk/EVIDENCE.md) · [LSPosed 证据记录](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/lsposed/EVIDENCE.md)
