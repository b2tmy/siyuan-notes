# RE05 · 诊断证据与对照实验

先写可复核的观察，再写对它的解释。源码结论、单次截图、原始报告和受控实验各自回答不同问题。

| 材料 | 能回答的问题 |
| --- | --- |
| 固定版本源码 | 探针从哪里取数，何时记为告警或覆盖不足 |
| 模块管理器或摘要截图 | 在某个时点，UI 报告了哪些状态或配置 |
| 完整检测报告 | 哪种方法成功、失败或不可用，原始观察是什么 |
| 可重复的对照结果 | 现象是否稳定，以及某一变量与变化是否相关 |

建议用同一张记录表保留时间、检测器提交、Android API、内核分支、进程身份和采样方式。各项方法需区别 `observed`、`absent`、`not collected`、`permission limited`、`unsupported` 和 `error`。对于时序类观察，还需记录对照是否有效、样本分布及环境变化。两条观察如果共用数据源或采样进程，就可能同时偏移。

例如，包清单没有出现某个包，存储里发现同名目录，安装变更历史出现同名记录。三条证据分别描述当前查询的可见性、磁盘对象、这个启动周期内的历史。它们值得并列记录，只有能够支持当前安装状态的独立证据才能给出进一步结论。 [Dangerous Apps 证据记录](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/dangerousapps/EVIDENCE.md)

Build 1173 的总览分别计算 `ready`、DANGER、WARNING 与 INFO/ERROR。就绪表示卡片生成了报告，报告中仍可能有未覆盖的方法。还应保留总览提示与实际发现的区别，因为提示可能列出多个可能项。 [仪表盘统计源码](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/dashboard/presentation/src/main/kotlin/com/eltavine/duckdetector/features/dashboard/presentation/model/DashboardUiState.kt#L94) · [RE06 案例](RE06-duck-detector.md)
