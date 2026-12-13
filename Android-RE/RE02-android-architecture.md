# RE02 · Android 服务与观察路径

应用可以通过框架 API、Binder、文件系统调用和属性 API 收集设备信息。相似的输出可能由不同子系统负责。

| 问题 | 正常调用路径 | 如何解读 |
| --- | --- | --- |
| 某个包对我可见吗 | App → PackageManager → Binder → system_server | Android 包可见性、调用身份和用户范围影响查询结果 |
| 某个共享目录存在或可读吗 | File API 或 native → VFS / FUSE → MediaProvider | 存储访问策略与包查询分开判断，残留目录也可能在卸载后存在 |
| 某个系统属性是什么 | Build 字段、Bionic 属性 API、应用有权读取的映射区 | 比较时要考虑字段转换、缓存和采样时间，多个接口也可能共享数据来源 |
| 密钥能否生成或取得证明 | AndroidKeyStore → Binder → keystore2 → KeyMint | 服务可用性、密钥授权与证书信任验证分开判断 |

Dangerous Apps 将包清单、包变更、文件系统等线索分别采集。按 Android 的公开接口，`getChangedPackages(0)` 返回当前启动周期内对调用者可见的包变更，不能据此判断每个包究竟做了新增、更新还是卸载。报告出现同名存储目录时，还须区分当前安装与历史残留。 [Android 包可见性](https://developer.android.com/training/package-visibility) · [AOSP 分区存储与 FUSE](https://source.android.com/docs/core/storage/scoped) · [Dangerous Apps 证据记录](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/dangerousapps/EVIDENCE.md)

HMA-OSS 与包查询有关。FuseHide 围绕 MediaProvider 的用户空间 FUSE 实现。两者的对应关系首先是数据来源的差别；具体应用从哪个接口观察到了什么，要读报告的逐项来源。System Properties 也以多视图检查属性，Java `Build` 的初始化时间和属性值可见性要分别记录。 [System Properties 证据记录](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/systemproperties/EVIDENCE.md)

Android API 级别、内核分支、KMI 和进程 ABI 是独立信息。例如 Android 16 用户空间可以运行在源于 Android 13 分支的 5.15 内核上。 [AOSP GKI](https://source.android.com/docs/core/architecture/kernel/generic-kernel-image)
