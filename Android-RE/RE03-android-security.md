# RE03 · Android 安全模型与密钥证明

Android 应用沙箱以 Linux UID 隔离进程和私有数据，Linux capabilities 将传统超级用户能力拆开，SELinux 在其上施加强制访问控制。SELinux 根据源域、对象类型、对象类别与权限决定是否放行。UID 0 进程也受策略约束。Enforcing 说明内核执行拒绝判断，策略是否修改应由其他证据评价。 [AOSP 应用沙箱](https://source.android.com/docs/security/app-sandbox) · [AOSP SELinux](https://source.android.com/docs/security/features/selinux)

Duck 的 SELinux 卡分别观察执行状态、上下文有效性与受控策略查询。两条探针如果依赖同一采样进程或同一内核检查点，可能同时失败，归因时不要视作两条互相独立的证据。 [SELinux 证据记录](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/selinux/EVIDENCE.md)

### 沿着信任链读证明

1. AndroidKeyStore 将密钥操作交给 keystore2，后者经 KeyMint 接口请求对应的安全级别。
2. 验证端检查信任锚、签名链、有效期及适用的吊销信息，再核对 challenge、目标公钥与证书扩展。
3. `RootOfTrust` 记录证明中的锁定状态、Verified Boot 状态及 hash 等字段。Bootloader 卡可以将经过验证的字段与当前软件可读的引导信息对照，记录相符、冲突或无法比较。 [AOSP 密钥证明](https://source.android.com/docs/security/features/keystore/attestation) · [Android 验证指南](https://developer.android.com/privacy-and-security/security-key-attestation) · [Bootloader 证据记录](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/bootloader/EVIDENCE.md)

TEE 卡还看**同一把密钥**经 APP owner 与隔离进程 GRANT 访问时返回的完整证书链。`compareChains()` 会区分叶子、后续证书和链长的差异。RKP 厂商对照则比较已认证链携带的厂商信息、叶子证书、证明侧 Build 字段和系统产品属性。两项都是一致性观察，各自的可用来源和失败应单独记录。 [TEE 证据记录](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/tee/EVIDENCE.md) · [APP/GRANT 比较源码](https://github.com/eltavine/Duck-Detector-Refactoring/blob/5fce0b26e916dc72eaa9f3f4586df92e6ca0635b/feature/tee/data/src/main/kotlin/com/eltavine/duckdetector/features/tee/data/verification/keystore/GrantDomainFullChainSplitProbe.kt#L241)

软件 KeyMint、硬件 TEE 和 StrongBox 分别描述实现与安全边界。证书链可以提供关于请求和密钥的证据；读取模块管理器中的后端名称则只能描述配置视图。 [RE06 模块出处](RE06-duck-detector.md)
