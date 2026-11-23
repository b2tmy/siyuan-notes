---
title: 02 RC4：KSA + PRGA，重点盯状态数组和丢弃字节
date: 2026-10-09T23:05:58+08:00
lastmod: 2026-11-20T23:56:48+08:00
---

# 02 RC4：KSA + PRGA，重点盯状态数组和丢弃字节

# RC4：识别 S 盒状态机

`def KSA(key):
   """密钥调度算法（KSA）"""
   S = list(range(256))
   j = 0
   for i in range(256):
       j = (j + S[i] + key[i % len(key)]) % 256
       S[i], S[j] = S[j], S[i]
   return S
def PRGA(S):
   """伪随机生成算法（PRGA）"""
   i, j = 0, 0
   while True:
       i = (i + 1) % 256
       j = (j + S[i]) % 256
       S[i], S[j] = S[j], S[i]
       K = S[(S[i] + S[j]) % 256]
       yield K
def RC4(key, text):
   """RC4加密/解密"""
   S = KSA(key)
   keystream = PRGA(S)
   res = []
   for char in text:
       res.append(char ^ next(keystream))
   return bytes(res)`

# 加密示例

key = b'example_key'  
plaintext = b'hello world'  
ciphertext = RC4(key, plaintext)  
print(ciphertext)

# 解密示例

decrypted_text = RC4(key, ciphertext)  
print(decrypted_text)

RC4 是典型流密码：KSA 用密钥打乱 S[0..255]，PRGA 每次更新 i/j、交换 S[i]/S[j] 并取 keystream 字节与明文 XOR。解密和加密完全相同。

> 看雪式复盘原则：先确认数据边界，再确认算法轮廓；先做可逆最小实验，再对照汇编逐项核对。

## 0x00 先给结论

CTF 中看到算法名，不要直接套库。先记录输入长度、字节序、分组边界、密钥来源、常量、轮数、模式和比较点；然后用 Python 写出一个可逆参考实现，最后再把魔改点逐个 diff。

## 0x01 算法逻辑

先执行 KSA，再执行 PRGA。题目可能改 key 编码、S 盒初值、循环次数、丢弃前 N 个 keystream，或把输出字节换成 S[(S[i]+S[j]+bias)&255]。

## 0x02 逆向识别指纹

- 固定长度 256 的数组、两层 0..255 循环、i/j 自增与 swap 是核心指纹。
- 常见汇编表现为 movzx、and 0xff、数组索引和两个字节交换。
- 如果只看到一个 256 字节表，先检查是否是 RC4 S 盒而不是静态查表混淆。

## 0x03 CTF 遇到时怎么处理

1. 定位 KSA 入口，记录 key 的真实字节序列和长度。
2. 在 PRGA 第一个输出点断下，记录 i、j、S[i]、S[j] 和 keystream。
3. 用 Python 对比前 16/32 个 keystream；第一处不同通常就是魔改位置。
4. 检查是否丢弃 keystream、是否对明文做了额外 XOR/加减/旋转。

## 0x04 魔改增强：不要猜，直接做差分

- KSA 的 j 更新可能少了 key、加了常量或换成 key[i % n] ^ i。
- PRGA 可能不交换、交换后再做一次 swap，或者把 S 的索引改为加权索引。
- 题目常把 key 先 MD5/SHA1，再取 digest 的前若干字节；必须把 KDF 单独记录。

## 0x05 Python 参考脚本

```python
#!/usr/bin/env python3
"""Minimal RC4 implementation for CTF verification and differential testing."""

def rc4(data: bytes, key: bytes) -> bytes:
    if not key:
        raise ValueError("key must not be empty")
    s = list(range(256))
    j = 0
    for i in range(256):
        j = (j + s[i] + key[i % len(key)]) & 0xff
        s[i], s[j] = s[j], s[i]
    i = j = 0
    out = bytearray()
    for byte in data:
        i = (i + 1) & 0xff
        j = (j + s[i]) & 0xff
        s[i], s[j] = s[j], s[i]
        out.append(byte ^ s[(s[i] + s[j]) & 0xff])
    return bytes(out)

if __name__ == "__main__":
    ct = rc4(b"flag{rc4}", b"key")
    print(ct.hex(), rc4(ct, b"key"))
```

## 0x06 常见坑点

- 不要只比最终明文，优先比中间 keystream。
- Python 实现的 key 必须是 bytes，不能把十六进制字符串直接当 key。
- 短数据容易被错误实现“碰巧对上”，至少用多个长度和已知样本回归。

## 0x07 复盘模板

```text
样本：sample
算法假设：RC4
输入长度：...
密钥来源：...
字节序：...
常量/轮数：...
已确认：...
未确认：...
最终校验点：...
FLAG：...
```

## 配套题一：BUUCTF crackMe

**文件**：crackMe.exe（PE32），main 0x401C60。

### main（IDA 9.1 F5，补 printf/scanf 原型后）

```c
int wmain()
{
  char s_1[256];   // user
  char s_3[256];   // password
  char Format[256], Format_1[256];

  printf("Come one! Crack Me~~~\n");
  while ( 1 )
  {
    do {
      printf("user(6-16 letters or numbers):");
      scanf("%s", s_1);
      fflush(sub_4024BE());
    } while ( !sub_401000(s_1) );

    do {
      printf("password(6-16 letters or numbers):");
      scanf("%s", s_3);
      fflush(sub_4024BE());
    } while ( !sub_401000(s_3) );

    sub_401090(s_1);                        // RC4 KSA，S 盒 0x416050
    v3 = ((int (__cdecl *)(char *, char *))loc_4011A0)(Format, Format_1);
    if ( (unsigned __int8)sub_401830(s_1, s_3) && v3 ) break;
    printf(Format_1);
  }
  printf(Format);
}
```

### RC4 KSA（0x401090）

```c
for ( i = 0; i < 256; ++i ) byte_416050[i] = i;
while ( n256 < 256 )
{
  v8 = byte_416050[n256];
  v9 += v8 + s[s_3];                 // j = j + S[i] + key
  v7 = byte_416050[v9];
  byte_416050[v9] = v8;
  byte_416050[n256] = v7;            // swap
  if ( ++s_3 >= keylen ) s_3 = 0;
  ++n256;
}
```

### 反调试 0x4024A0

```c
if ( NtCurrentPeb()->BeingDebugged || NtCurrentPeb()->NtGlobalFlag == 112 )
  exit(-5);
```

### 校验

box ​`2A D7 92 E9 53 E2 C4 CD`​ 与 ​`"dbappsec"`​ 异或 → ​`4eb5f3992391a1ae`，再取 MD5。

```python
import hashlib
box = [0x2A,0xD7,0x92,0xE9,0x53,0xE2,0xC4,0xCD]
s = "dbappsec"
h = ''.join(f"{ord(c) ^ box[i]:02x}" for i, c in enumerate(s))
print("flag{%s}" % hashlib.md5(h.encode()).hexdigest())
```

**FLAG**：​`flag{d2be2981b84f2a905669995873d6a36c}`

## 配套题二：[GUET-CTF2019]encrypt

**文件**：ELF64，main 0x400AB9。

### main（IDA 9.1 F5）

```c
printf("please input your flag:");
scanf("%s", s);

sub_4006B6(s_1, v10, 8LL);         // RC4 KSA，key = v10
sub_4007DB(s_1, s, strlen(s));     // PRGA，原地异或
sub_4008FA(s, strlen(s), buf, v6); // 自定义 base64 编码

for ( i = 0; i <= 50; ++i )
  if ( buf[i] != byte_602080[i] ) { puts("Wrong"); return 0; }
puts("Good");
```

### 三段

- KSA ​`0x4006B6`​：key = ​`{0x10,0x20,0x30,0x30,0x20,0x20,0x10,0x40}`。
- PRGA ​`0x4007DB`​：​`input[i] ^= S[(S[i]+S[j]) & 0xFF]`。
- 编码 ​`0x4008FA`​：3 字节 → 4 字符，每字符 ​`+61`。

### EXP

```python
miwen = 'Z`TzzTrD|fQP[_VVL|yneURyUmFklVJgLasJroZpHRxIUlH\\vZE='
data = bytearray()
for i in range(0, len(miwen), 4):
    c = [ord(ch) - 61 for ch in miwen[i:i+4]]
    data += bytes([((c[0] << 2) | (c[1] >> 4)) & 0xFF,
                   (((c[1] & 0xF) << 4) | (c[2] >> 2)) & 0xFF,
                   (((c[2] & 3) << 6) | c[3]) & 0xFF])

key = [0x10,0x20,0x30,0x30,0x20,0x20,0x10,0x40]
S = list(range(256)); j = 0
for i in range(256):
    j = (j + S[i] + key[i % 8]) & 0xFF
    S[i], S[j] = S[j], S[i]

i = j = 0
for k in range(len(data)):
    i = (i + 1) & 0xFF
    j = (j + S[i]) & 0xFF
    S[i], S[j] = S[j], S[i]
    data[k] ^= S[(S[i] + S[j]) & 0xFF]

print(bytes(b for b in data if 32 <= b < 127).decode())
```

**FLAG**：​`flag{e10adc3949ba59abbe56e057f20f883e}`

‍

‍
