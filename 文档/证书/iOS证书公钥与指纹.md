# iOS 签名证书 · 公钥与指纹

> 用途：把下面的信息填进需要 iOS 证书公钥 / SHA-1 指纹的后台。
> 导出时间：2026-12-18　　来源：本机钥匙串

---

## 一、App Store 上架用的证书（Apple Distribution）

这是**唯一用于上架/发布**的证书，之前上传构建 2 与 3 用的就是它。

| 项 | 值 |
|---|---|
| 名称 | `Apple Distribution: mingzhe yang (M33U5CZPHL)` |
| Team ID | `M33U5CZPHL` |
| 序列号 | `47F332267C0F18E895DF0B3AE3F5ADF6` |
| 有效期至 | **2027-02-02** |
| 文件 | `文档/证书/Apple-Distribution-M33U5CZPHL.pem` |

### SHA-1 指纹（填这一行）

```
F9:75:0C:80:24:FC:BC:CD:D7:D2:52:75:EF:74:EB:D8:28:35:41:40
```

不带冒号的写法（部分后台要求）：

```
F9750C8024FCBCCDD7D25275EF74EBD828354140
```

### SHA-256 指纹（备用）

```
F9:D8:28:93:C2:68:F7:D9:F3:0B:EC:EC:22:0C:F9:24:6B:2C:26:51:27:BF:AC:02:34:15:C8:34:AA:75:F9:C1
```

### 公钥

**PEM 格式**（`文档/证书/public-key.pem`）：

```
-----BEGIN PUBLIC KEY-----
MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAsyzLcTW4n28rNl+e2cGl
yKtpStkBvXRZXBxt+V2zfFt0QdyenQxBwROQOUYfmu8IF0L56PwYn2Qov9ZRfzMF
pxmMLa0SGuJo17rnZBlrtxgmA+Z0n5Usje+rrx017agQLkDGKJrU3o+dkguzV5pt
MQCxNx0+Xd7torzJk7FD3tZSanef3VKW0V4ffuQ8HDWxsbt/QPKnRyAsx/kEUwdU
BQuMCPkRzakR37ZWS4ybKi80lG1eNH94dOiMSmwFPidq+ZaS5Ut8FitQRKQo9UR/
yxyr6GhFbyqNIXMOY0La/KSARvzUNoacserTBhT5YVvUfuwqoclIFx5d0oP2xlZ6
GQIDAQAB
-----END PUBLIC KEY-----
```

**纯 Base64**（无头尾，`文档/证书/public-key-b64.txt`）：

```
MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAsyzLcTW4n28rNl+e2cGlyKtpStkBvXRZXBxt+V2zfFt0QdyenQxBwROQOUYfmu8IF0L56PwYn2Qov9ZRfzMFpxmMLa0SGuJo17rnZBlrtxgmA+Z0n5Usje+rrx017agQLkDGKJrU3o+dkguzV5ptMQCxNx0+Xd7torzJk7FD3tZSanef3VKW0V4ffuQ8HDWxsbt/QPKnRyAsx/kEUwdUBQuMCPkRzakR37ZWS4ybKi80lG1eNH94dOiMSmwFPidq+ZaS5Ut8FitQRKQo9UR/yxyr6GhFbyqNIXMOY0La/KSARvzUNoacserTBhT5YVvUfuwqoclIFx5d0oP2xlZ6GQIDAQAB
```

---

## 二、本机其他证书（一般用不到，仅备查）

### Apple Development ×2（团队 NL7HL3HUF7，用于真机调试）

| SHA-1 | 有效期至 |
|---|---|
| `6A:42:F1:67:E5:0E:57:FD:F5:11:84:5A:CE:7A:1D:AC:24:46:02:59` | 2027-01-21 |
| `83:E3:B1:E3:0C:03:E0:AC:EC:D8:E3:D5:62:DA:F8:FC:DF:53:12:9B` | 2027-01-27 |

### Developer ID Application（macOS 应用分发，与 iOS 无关）

```
89:12:C4:02:FA:8C:C6:9E:DD:46:08:37:6E:FF:F8:EB:D5:97:0F
```

---

## 三、怎么自己再取一次

```bash
# 列出所有签名身份与 SHA-1
security find-identity -v -p codesigning

# 导出指定证书的 PEM
security find-certificate -c "Apple Distribution: mingzhe yang" -p > cert.pem

# 从 PEM 取公钥
openssl x509 -in cert.pem -pubkey -noout

# 指纹
openssl x509 -in cert.pem -noout -fingerprint -sha1
openssl x509 -in cert.pem -noout -fingerprint -sha256
```

---

## 四、提醒

- **Apple Distribution 证书 2027-02-02 到期**。到期前需要重新创建并更新 App Store Connect 的描述文件。
  （Xcode 自动签名会自动处理，但手动签名的流程要记得。）
- 开发者门户添加新证书时，需要粘贴的就是上面那个 **SHA-1 指纹**。
- 公钥一般用于**第三方推送/IM 平台**（如 APNs provider、IM SDK），
  那种后台通常要的是 Base64 格式的公钥，不是 PEM。
