#!/usr/bin/env python3
"""哐当哐当 · 创建 App Store 分发 profile（App Store Connect API）

用 App Store Connect API 创建 **App Store 类型的 provisioning profile**。

## 为什么必须走到这一步

⚠️ **Xcode 的 Automatic 签名只自动管理 development profile**，
App Store / Distribution profile **不会自动创建**——必须显式建。
没有它，archive 会一直退化成 development 证书，导出时报：

    error: No profiles for 'com.kuangdang.kuangdang' were found

## 需要的三件套

| 项 | 从哪来 |
|---|---|
| Key ID | .p8 文件名那串，如 526WXPH5SP |
| Issuer ID | App Store Connect → 用户与访问 → 访问数据 → App Store Connect API |
| 私钥 .p8 | 已在本机 ~/Downloads/ |

**角色要求**：Admin 或 App Manager（Developer 不能创建 profile）。

## 流程

1. `GET /v1/bundleIds?filter[identifier]=<bundleId>` —— 确认 App ID 已注册
   （没有就 `POST /v1/bundleIds` 建一个）
2. `GET /v1/certificates` —— 找 Apple Distribution 证书的 ID
3. `POST /v1/profiles` —— 建 App Store profile
4. 下载 profile 并安装到
   `~/Library/Developer/Xcode/UserData/Provisioning Profiles/`
5. 输出 profile 名字与 UUID，供 xcodebuild 手动签名使用

## 用法

    python3 脚本/create_appstore_profile.py <issuer_id> [key_id]
"""

import base64
import json
import os
import subprocess
import sys
import time

import urllib.request

RV = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KEY_DIR = os.path.expanduser("~/Downloads")
PROFILE_DIR = os.path.expanduser(
    "~/Library/Developer/Xcode/UserData/Provisioning Profiles")

BUNDLE_ID = "com.TrainView"
TEAM_ID = "M33U5CZPHL"
PROFILE_NAME = "RailView App Store"
BASE = "https://api.appstoreconnect.apple.com/v1"


def der_to_raw(der, size=32):
    """ECDSA DER 签名 → JWT ES256 要的 R||S 原始格式。

    ⚠️ **这是之前 401 的真正原因**：
    App Store Connect 的 .p8 是 **ECDSA P-256** 密钥（不是 RSA），
    JWT 用 **ES256**（不是 RS256）。
    `openssl dgst -sign` 对 EC 密钥输出的是 **DER** 编码的签名，
    而 JWT 要求固定 64 字节的 R||S 拼接——格式不对，Apple 直接 401。

    DER 结构：SEQUENCE { INTEGER r, INTEGER s }
    """
    assert der[0] == 0x30, "不是合法的 DER SEQUENCE"
    i = 1
    if der[i] & 0x80:                      # 长格式长度
        i += 1 + (der[i] & 0x7F)
    else:
        i += 1

    def read_int(i):
        assert der[i] == 0x02, "不是 INTEGER"
        ln = der[i + 1]
        return int.from_bytes(der[i + 2:i + 2 + ln], "big"), i + 2 + ln

    r, i = read_int(i)
    ss, i = read_int(i)
    return r.to_bytes(size, "big") + ss.to_bytes(size, "big")


def der_to_raw(der, size=32):
    """ECDSA DER 签名 → JWT ES256 要的 R||S 原始格式。

    ⚠️ **这是之前 401 的真正原因**：
    App Store Connect 的 .p8 是 **ECDSA P-256** 密钥（不是 RSA），
    JWT 用 **ES256**（不是 RS256）。
    `openssl dgst -sign` 对 EC 密钥输出的是 **DER** 编码的签名，
    而 JWT 要求固定 64 字节的 R||S 拼接——格式不对，Apple 直接 401。

    DER 结构：SEQUENCE { INTEGER r, INTEGER s }
    """
    assert der[0] == 0x30, "不是合法的 DER SEQUENCE"
    i = 1
    if der[i] & 0x80:                      # 长格式长度
        i += 1 + (der[i] & 0x7F)
    else:
        i += 1

    def read_int(i):
        assert der[i] == 0x02, "不是 INTEGER"
        ln = der[i + 1]
        return int.from_bytes(der[i + 2:i + 2 + ln], "big"), i + 2 + ln

    r, i = read_int(i)
    ss, i = read_int(i)
    return r.to_bytes(size, "big") + ss.to_bytes(size, "big")


def make_jwt(key_id, issuer_id, p8_path):
    """生成 App Store Connect API 的 JWT（ES256）。

    ⚠️ 三个关键点：
      1. 算法是 **ES256**（ECDSA P-256），不是 RS256
      2. .p8 是 PKCS#8 的 **EC 私钥**，用 `openssl dgst -sha256 -sign` 签
      3. 签名要转成 **R||S 原始格式**（64 字节），不是 DER
    """
    import base64 as _b64
    import json as _json
    import shutil
    import subprocess
    import tempfile
    import time

    def b64u(data):
        return _b64.urlsafe_b64encode(data).rstrip(b"=").decode()

    header = b64u(_json.dumps(
        {"alg": "ES256", "kid": key_id, "typ": "JWT"},
        separators=(",", ":")).encode())
    now = int(time.time())
    payload = b64u(_json.dumps(
        {"iss": issuer_id, "exp": now + 1200, "aud": "appstoreconnect-v1"},
        separators=(",", ":")).encode())
    signing_input = f"{header}.{payload}".encode()

    tmp = tempfile.mkdtemp(prefix="asc_jwt_")
    try:
        key_pem = os.path.join(tmp, "key.pem")
        shutil.copyfile(p8_path, key_pem)
        msg = os.path.join(tmp, "msg.bin")
        sig_der = os.path.join(tmp, "sig.der")
        with open(msg, "wb") as f:
            f.write(signing_input)
        r = subprocess.run(
            ["openssl", "dgst", "-sha256", "-sign", key_pem, "-out", sig_der, msg],
            capture_output=True, text=True)
        if r.returncode != 0:
            raise RuntimeError(f"openssl 签名失败: {r.stderr.strip()[:300]}")
        with open(sig_der, "rb") as f:
            der = f.read()
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    return f"{header}.{payload}.{b64u(der_to_raw(der))}"


def api(method, path, token, body=None):
    url = path if path.startswith("http") else BASE + path
    data = json.dumps(body).encode() if body else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Authorization", f"Bearer {token}")
    req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        detail = e.read().decode()[:600]
        raise SystemExit(f"  ❌ {method} {path} → HTTP {e.code}\n     {detail}")


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 1
    issuer_id = sys.argv[1].strip()
    key_id = sys.argv[2] if len(sys.argv) > 2 else "6HG8XXV7S8"

    p8 = os.path.join(KEY_DIR, f"AuthKey_{key_id}.p8")
    if not os.path.exists(p8):
        print(f"✗ 找不到私钥 {p8}")
        return 1

    print("═" * 62)
    print("  创建 App Store 分发 profile")
    print("═" * 62)
    print(f"  Bundle ID : {BUNDLE_ID}")
    print(f"  Key ID    : {key_id}")
    print(f"  Issuer ID : {issuer_id}")

    token = make_jwt(key_id, issuer_id, p8)

    # ── 1. 确认 App ID 已注册 ──
    print("\n  ▶ 查询 App ID…")
    r = api("GET", f"/bundleIds?filter[identifier]={BUNDLE_ID}", token)
    items = r.get("data", [])
    if not items:
        print("     App ID 未注册，创建中…")
        r = api("POST", "/bundleIds", token, {
            "data": {
                "type": "bundleIds",
                "attributes": {
                    "name": "TrainView",
                    "identifier": BUNDLE_ID,
                    "platform": "IOS",
                    "seedId": "8db3b1a2-4c5d-4e6f-9a0b-1c2d3e4f5a6b",
                },
            }
        })
        bid = r["data"]["id"]
    else:
        bid = items[0]["id"]
        print(f"     ✅ 已存在：{items[0]['attributes']['name']} ({bid})")

    # ── 2. 找 Apple Distribution 证书 ──
    print("  ▶ 查询证书…")
    r = api("GET", "/certificates", token)
    dist = [c for c in r.get("data", [])
            if c["attributes"].get("certificateType") == "DISTRIBUTION"]
    if not dist:
        print("     ❌ 没有 Apple Distribution 证书")
        return 1
    cert_id = dist[0]["id"]
    print(f"     ✅ {dist[0]['attributes']['name']}  到期 "
          f"{dist[0]['attributes'].get('expirationDate','')[:10]}")

    # ── 3. 创建 profile ──
    print("  ▶ 创建 profile…")
    # ⚠️ ASC API v1 用 **relationships** 关联资源，
    #    不是把 id 平铺进 attributes（那样会报
    #    "'bundleIdId' is not an attribute on the resource 'profiles'"）。
    #    ⚠️ platform **不能**在 CREATE 时传（会报 ATTRIBUTE.NOT_ALLOWED），
    #    只在 responses 里返回。
    r = api("POST", "/profiles", token, {
        "data": {
            "type": "profiles",
            "attributes": {
                "name": PROFILE_NAME,
                "profileType": "IOS_APP_STORE",
            },
            "relationships": {
                "bundleId": {
                    "data": {"type": "bundleIds", "id": bid},
                },
                "certificates": {
                    "data": [{"type": "certificates", "id": cert_id}],
                },
            },
        }
    })
    prof = r["data"]
    pid = prof["id"]
    profile_data = prof["attributes"]["profileContent"]
    uuid = prof["attributes"]["uuid"]
    print(f"     ✅ 已创建：{PROFILE_NAME}")
    print(f"        UUID : {uuid}")

    # ── 4. 下载安装 ──
    os.makedirs(PROFILE_DIR, exist_ok=True)
    dst = os.path.join(PROFILE_DIR, f"{uuid}.mobileprovision")
    with open(dst, "wb") as f:
        f.write(base64.b64decode(profile_data))
    print(f"     ✅ 已安装到 {dst}")

    # ── 5. 验证 ──
    out = subprocess.run(["security", "cms", "-D", "-i", dst],
                         capture_output=True, text=True).stdout
    print("\n  验证：")
    for line in out.splitlines():
        if any(k in line for k in ("<key>Name</key>", "application-identifier",
                                   "<key>TeamIdentifier", "ExpirationDate")):
            print(f"     {line.strip()[:80]}")

    print()
    print(f"  在 xcodebuild 里指定它：")
    print(f"    PROVISIONING_PROFILE_SPECIFIER='{PROFILE_NAME}'")
    print(f"    PROVISIONING_PROFILE='{uuid}'")
    return 0


if __name__ == "__main__":
    sys.exit(main())
