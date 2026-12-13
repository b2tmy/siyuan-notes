# RE06 · Duck Detector 1173 源码案例

本例观察的是 Android 16 / API 36、ARM64 主 ABI、5.15 系列内核的设备。扫描摘要显示 **0 危险、1 警告、20 就绪、0 待完成**。可见警告属于 Dangerous Apps；摘要没有给出实际触发的子项。实验性 UID 权限观察不在本文范围内。Build 1173 分别统计就绪与风险等级，20 就绪不能换算为 20 项 `ALL_CLEAR`。 [对应 Nightly](https://github.com/eltavine/Duck-Detector-Refactoring/releases/tag/nightly-2026-12-07-5fce0b26) · [仪表盘统计源码](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/dashboard/presentation/src/main/kotlin/com/eltavine/duckdetector/features/dashboard/presentation/model/DashboardUiState.kt#L94)

## 系统组件与源码资源

| 组件 | 职责与对应观察 | 可核对的项目资源 |
| --- | --- | --- |
| KernelSU（LKM） | 内核授权和模块生命周期。SU、Native Root 与 SELinux 分别观察权限、运行时线索和策略 | [项目与源码](https://github.com/tiann/KernelSU) · [架构文档](https://kernelsu.org/guide/what-is-kernelsu.html) |
| NoMount v2.3.1 | KernelSU 元模块，提供 VFS 文件呈现方案。Mount 卡读取挂载树与文件系统观察 | [源码](https://github.com/maxsteeel/nomount) · [对应发布](https://github.com/maxsteeel/nomount/releases/tag/v2.3.1) |
| SUSFS LKM、ReSuSFS | SUSFS LKM 提供内核侧实现。ReSuSFS 是截图里无名称模块对应的配置、脚本和 WebUI。规则数量反映配置规模 | [SUSFS 上游](https://gitlab.com/simonpunk/susfs4ksu) · [LKM 移植](https://github.com/inforcqb/susfs4ksu-for-lkm) · [ReSuSFS](https://github.com/ahmed-alnassif/ReSuSFS) |
| HMA-OSS Zygisk oss-177 | 负责包查询可见性；相关观察包括 Dangerous Apps、Root Managers 和模块元数据 | [源码](https://github.com/frknkrc44/HMA-OSS) · [对应发布](https://github.com/frknkrc44/HMA-OSS/releases/tag/oss-177) |
| FuseHide 1.239 | 围绕 MediaProvider 的 FUSE 实现；Dangerous Apps 的共享存储探针覆盖这类观察 | [源码](https://github.com/XiaoTong6666/FuseHide) · [对应发布](https://github.com/XiaoTong6666/FuseHide/releases/tag/v239) |
| Zygisk Next 1.5.3、LSPosed 2.0.1 | Zygisk 加载环境与 Xposed/ART 框架。加载器状态和每个进程的采样结果应分别阅读 | [Zygisk Next 对应发布](https://github.com/Dr-TSNG/ZygiskNext/releases/tag/v1.5.3) · [LSPosed 源码](https://github.com/LSPosed/LSPosed) · [7639 发布记录](https://t.me/s/lsposed?before=324) |
| CustomMyKeymint、TEESimulator | 自定义密钥后端与软件 KeyMint 模拟。对应 TEE 类观察，其证明也可被 Bootloader 卡读取 | [CustomMyKeymint](https://github.com/ITxiao6666/CustomMyKeymint) · [TEESimulator](https://github.com/JingMatrix/TEESimulator) |
| RKP Manufacturer Auto-Match、Duck ToolBox | 相关厂商属性协调、密钥后端和其他工具的配置管理 | [Auto-Match](https://github.com/Najip/RKP-Mfr-Auto-Match) · [Duck ToolBox](https://github.com/eltavine/Duck-ToolBox) |
| HyperCeiler、fgetpriority、PathMask、DuckClean | HyperCeiler 提供 HyperOS 功能扩展。fgetpriority 和 PathMask 截图开关关闭，DuckClean 条目呈灰色，本次没有逐项证据表明其影响了结果 | [HyperCeiler](https://github.com/ReChronoRain/HyperCeiler) · [fgetpriority](https://github.com/aerath-stuff/fgetpriority) · [PathMask](https://github.com/Andrea-lyz/LKM-PathMask) |

SUSFS LKM 截图中的第三方封装版本缺少可独立确认的公开发布地址。CustomMyKeymint 的具体构建、RKP Auto-Match 的 canary 构建和 TEESimulator 的启用状态也未得到独立验证。DuckClean 暂无可确认的公开源码出处。

## 从代码读到报告

- **Mount 与 Native Root。** Mount 将挂载记录、路径解析和跨进程采样分别保存。明确的 Root 管理挂载与单纯挂载 ID 间断有不同含义，后者在此版归为 INFO。Native Root 另有权限、路径或时序等探针。发生权限或采集错误时，应保留对应覆盖状态。 [Mount](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/mount/EVIDENCE.md) · [Native Root](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/nativeroot/EVIDENCE.md)
- **Dangerous Apps。** `DangerousAppsRepository` 汇总包清单、变化记录和其他发现渠道。共享存储方法在 `SharedStorageProbes.kt`，路径查询交由文件系统，包查询走 Android 包管理服务。两处结果各自受调用身份、平台规则及历史状态影响。 [DangerousAppsRepository](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/dangerousapps/data/src/main/kotlin/com/eltavine/duckdetector/features/dangerousapps/data/repository/DangerousAppsRepository.kt#L44) · [证据记录](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/dangerousapps/EVIDENCE.md)
- **Memory、Zygisk、LSPosed。** 它们分别检查内存和链接器、进程派生相关痕迹及 ART/系统服务相关观察。理解覆盖前先确认每条结果来自普通应用、App Zygote 还是隔离辅助进程。 [Memory](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/memory/EVIDENCE.md) · [Zygisk](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/zygisk/EVIDENCE.md) · [LSPosed](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/lsposed/EVIDENCE.md)
- **TEE、Bootloader、System Properties。** APP/GRANT 检查的是同一把密钥的证书链一致性。RKP 厂商对照涉及签发链、叶子证书、Build 和系统属性。Bootloader 消费 RootOfTrust，System Properties 另行比较可读的属性视图和 Build 结果。报告要分别记录可信来源、字段一致性和无法完成的检查。 [TEE](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/tee/EVIDENCE.md) · [RKP 厂商探针](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/tee/data/src/main/kotlin/com/eltavine/duckdetector/features/tee/data/verification/rkp/RkpProvisionedManufacturerProbe.kt#L40) · [Bootloader](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/bootloader/EVIDENCE.md) · [System Properties](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/systemproperties/EVIDENCE.md)

本例能把组件职责与对应观察分类，也能确认构建和总览。逐项归因需要同一次完整报告、实际采样范围和受控复测，不能从多个模块同时存在推出任何一个模块是必要条件。 [RE05 对照与归因](RE05-evidence-method.md) · [系列索引](README.md)
