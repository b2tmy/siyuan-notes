---
title: 06 Frida 与抓包：检测面与隐藏
date: 2026-11-23T08:36:12+08:00
lastmod: 2026-11-23T08:36:12+08:00
---

# 06 Frida 与抓包：检测面与隐藏

# 06 Frida 与抓包：检测面与隐藏

工具本身会留痕。风控 SDK 反 frida 的手法比大多数 CTF 题更体系化，因为它有真实对抗压力。

## 0x00 Frida 的六个暴露面

|暴露面|具体特征|隐藏难度|
| ------------| -------------------------------| -------------------|
|进程与端口|`frida-server` 进程名、27042 默认端口|低（改名换端口）|
|内存映射|`frida-agent-64.so`​、​`gum-js-loop`​、​`linjector`|中（gadget 改善）|
|线程名|`gmain`​、​`gdbus`​、​`gum-js-loop`|中|
|文件残留|`/data/local/tmp/frida-server`​、​`re.frida.server`|低（换个路径）|
|注入痕迹|`dlopen` 调用栈、匿名可执行内存段|高|
|时序异常|函数耗时、JIT 编译抖动|高（难完全消除）|

frida_hook 笔记本 05 篇 0x06 节已经把这份清单列过一遍，可以直接对照执行。

## 0x01 抓包的三道墙

### 1. 系统证书信任

Android 7+ 默认不信任用户证书。三条路：

- 有 root：把 CA 装进 ​`/system/etc/security/cacerts`（需匹配 hash 文件名），或 Magisk 模块（AlwaysTrustUserCerts）。
- 无 root：改 App 的 ​`network_security_config`（要重打包签名），或用 VirtualXposed 类容器。
- 更彻底：直接 hook 网络库的证书校验回调，绕过信任链判断。

### 2. 证书绑定（pinning）

|类型|特征|处理|
| ------------------| ------------------------------------| -----------------------------------------------|
|证书 pinning|比对整张证书或公钥|替换目标证书即可|
|公钥哈希 pinning|比对 SPKI hash|需要 hook 比较函数|
|双向认证|客户端证书|需同时提供客户端证书（frida_hook 04 篇 0x0?）|
|自定义 TLS 实现|不用系统 SSL 库（如 Cronet、自研）|只能 hook 其内部校验点|

### 3. 非 HTTP 通道

- HTTP/2 与 QUIC：抓包工具要显式支持；QUIC 建议在 socket 层 hook。
- 私有 TCP 协议：​`send`​/​`recv` 直接 hook，按帧长解析。
- 独立上报通道：常见于风控心跳，走长连接或 DNS。

工具选择：​`r0capture`​（Frida 侧抓全流量，绕过 pinning 最省事）、​`mitmproxy`​（可写脚本改包）、​`ecapture`（eBPF 侧，用户态无痕）。

## 0x02 先摸清再做：采集点探针

完整脚本在 02 篇 0x04 节引用过，这里给出「只观察不篡改」的写法要点：

```javascript
// probe_fp.js 骨架：只 log，返回原值
var seen = {};
function log(tag, v) {
  if (v === null || v === undefined) return;
  var k = tag + "=" + v;
  if (seen[k]) return;      // 去重，否则循环采集会刷爆日志
  seen[k] = 1;
  console.log("[fp] " + k);
}

Java.perform(function () {
  // Build 字段（静态字段直接读）
  var Build = Java.use("android.os.Build");
  ["MANUFACTURER","BRAND","MODEL","DEVICE","PRODUCT","FINGERPRINT",
   "SERIAL","HARDWARE","BOARD","DISPLAY","TAGS","HOST"].forEach(function (f) {
    try { log("Build." + f, Build[f].value); } catch (e) {}
  });

  // Settings（返回原值的代理写法）
  var Secure = Java.use("android.provider.Settings$Secure");
  Secure.getString.overload("android.content.ContentResolver", "java.lang.String")
    .implementation = function (cr, name) {
      var r = this.getString(cr, name);
      log("Settings." + name, r);
      return r;             // 关键：必须返回原值，否则后续逻辑会崩
    };
});
```

运行：​`frida -U -f 包名 -l probe_fp.js --no-pause`​。用 ​`-f`​ 而不是 attach，因为采集常在 ​`attachBaseContext` 之前完成。

## 0x03 隐藏手段分级

|方案|做法|残留|
| ------------------------| -----------------------------------------------| -------------------------------------|
|改名换端口|`frida-server -l 0.0.0.0:6666`、重命名二进制|端口扫描仍可能命中；maps 特征不变|
|gadget 注入|把 ​`libfrida-gadget.so` 打进 APK，随 App 启动|无独立进程与端口，但 so 出现在 maps|
|改名 + gadget + 栈处理|上面两条 + hook 字符串检测 + 栈回溯过滤|时序仍可能异常|
|内核层隐藏|模块改 maps/任务列表/目录项|成本最高，效果最好|
|换工具|用 unidbg 在 PC 侧模拟执行 so，不在真机上留痕|不适用于纯 Java 逻辑与网络交互|

实战顺序：先做低成本（改名/端口/gadget），确认还差哪一项再动高成本方案。不要在没定位检测点之前就上内核模块。

## 0x04 检测点定位方法（这一步别猜）

1. 挂 ​`File.exists`​、​`Runtime.exec`​、​`open`​、​`access`​、​`strstr`​、​`read`​（​`/proc/*`）打日志。
2. 看 App 在退出前最后调用了什么，按调用顺序倒推。
3. 对可疑判断做二分：hook 返回真/假各跑一次，看行为是否改变 → 确认因果。
4. 保时序：检测常比你的 hook 早。用 ​`-f`​ spawn 或 Zygisk ​`preAppSpecialize` 抢在前面。
5. 记录：包名、版本、机型、ROM、frida 版本、命中的检测函数。这份记录是后续复现的全部依据。

## 0x05 抓包与分析的分工

|数据|从抓包拿|从 hook 拿|
| ----------------------| ---------------| --------------------|
|上行字段全集|能（含 sign）|能（含未上行字段）|
|字段生成顺序|不能|能|
|签名入参|只能反推|直接拿|
|加密前明文|不能|能|
|服务端响应与挑战触发|能|不能|

两者必须对齐使用。只抓包你会不知道 sign 怎么来；只 hook 你会不知道哪些字段真的上行。
