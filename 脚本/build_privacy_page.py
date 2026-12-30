#!/usr/bin/env python3
"""哐当哐当 · 隐私政策页面构建

把「可编辑源文件」编译成「单文件发布版」。

## 为什么需要这一步

发布版要求**零外部依赖**（图标内联为 base64）——
部署时只传一个 HTML，不会因为漏传图片而裂图。

但内联的 base64 有 30KB，会让编辑器卡住，不利于改文字。
所以拆成两个文件：

| 文件 | 用途 | 图标 |
|---|---|---|
| `文档/隐私政策-源文件.html` | 编辑用 | 相对路径 `privacy-icon.jpg` |
| `文档/隐私政策.html` | 部署用 | base64 内联 |

改内容只改源文件，然后跑这个脚本重新生成。

## 用法

    python3 脚本/build_privacy_page.py
"""

import base64
import io
import os
import re

RV = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DOC = os.path.join(RV, "文档")

SRC = os.path.join(DOC, "隐私政策-源文件.html")
ICON = os.path.join(DOC, "privacy-icon.jpg")
OUT = os.path.join(DOC, "隐私政策.html")


def main():
    if not os.path.exists(SRC):
        print(f"✗ 找不到源文件：{os.path.relpath(SRC, RV)}")
        return 1
    if not os.path.exists(ICON):
        print(f"✗ 找不到图标：{os.path.relpath(ICON, RV)}")
        return 1

    s = io.open(SRC, encoding="utf-8").read()
    b64 = base64.b64encode(open(ICON, "rb").read()).decode()

    # 图标内联
    s = s.replace('src="privacy-icon.jpg"',
                  f'src="data:image/jpeg;base64,{b64}"')
    s = re.sub(r'<link rel="icon" href="privacy-icon\.(?:png|jpg)">',
               f'<link rel="icon" href="data:image/jpeg;base64,{b64}">', s)

    # 去掉源文件顶部的说明注释（发布版不需要）
    s = re.sub(r"^<!--.*?-->\n", "", s, count=1, flags=re.S)

    io.open(OUT, "w", encoding="utf-8").write(s)

    size = os.path.getsize(OUT) // 1024
    print(f"✓ {os.path.relpath(OUT, RV)}  {size} KB（单文件，零外部依赖）")

    # 自检
    checks = [
        ("无本地文件引用", not re.search(r'(?:src|href)="(?!data:|https?:)[^"]+\.(?:png|jpg|css|js)"', s)),
        ("图标已内联", "data:image/jpeg;base64" in s),
        ("邮箱已填", "请在此处填写" not in s and "trainview@163.com" in s),
        ("含关键章节", all(k in s for k in
                          ["不收集", "RevenueCat", "权限", "儿童隐私", "联系我们"])),
    ]
    for name, ok in checks:
        print(f"  {'✅' if ok else '❌'} {name}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
