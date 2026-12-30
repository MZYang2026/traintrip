# App Store 上架准备清单（2026-10-22）

> 目标：把「哐当哐当」提交到 App Store。
> 本轮已补齐**技术侧**的两个硬阻塞项；剩余为**真机验证**与**后台材料**。

---

## 一、技术侧：已就绪 ✅

| 项 | 状态 | 说明 |
|---|---|---|
| Bundle ID | ✅ | `com.kuangdang.kuangdang` |
| 签名团队 | ✅ | `M33U5CZPHL`（Automatic 签名）|
| 部署目标 | ✅ | iOS 13.0 |
| 应用图标 | ✅ | 15 个尺寸齐全 |
| Release 构建 | ✅ | 71.3 MB，验证通过 |
| **隐私清单** | ✅ | **本轮新增** `PrivacyInfo.xcprivacy` |
| **出口合规声明** | ✅ | **本轮新增** `ITSAppUsesNonExemptEncryption=false` |
| 调试代码 | ✅ | `kDebugMode` 是 Flutter SDK 提供的，**Release 不显示调试面板** |
| 隐私权限 | ✅ | 不请求任何系统权限 |

### 本轮补的两个硬阻塞项

**1. 隐私清单（`ios/Runner/PrivacyInfo.xcprivacy`）**

iOS 17 起，使用「需要理由的 API」却未声明会导致
**App Store Connect 拒绝上传**（ITMS-91053）。

依赖里只有 Flutter 引擎、RevenueCat、shared_preferences 自带清单，
**App 自身必须有一份**。已声明：

| 受保护 API | 理由码 | 来源 |
|---|---|---|
| `NSPrivacyAccessedAPICategoryUserDefaults` | `CA92.1` | 偏好存储（画质/进度/解锁缓存）|
| `NSPrivacyAccessedAPICategoryFileTimestamp` | `C617.1` | 偏好文件读写 |

不收集任何数据、不追踪 → `NSPrivacyCollectedDataTypes` 为空、
`NSPrivacyTracking` 为 false。

> ⚠️ 加进 Xcode 工程必须用 `xcodeproj` 工具（手改 pbxproj 极易失败，
> 本轮第一次尝试 4 处替换全失败）。脚本见下。

**2. 出口合规（`Info.plist`）**

App 只通过 HTTPS 与 RevenueCat 通信，属 Apple 认可的「标准加密」豁免，
故 `ITSAppUsesNonExemptEncryption = false`。

> 日后若引入自研加密（端到端加密、DRM），必须改为 `true`
> 并在 App Store Connect 提交出口合规文档。

---

## 二、必须你做的事

### A. 真机测试（我做不了，且必做）

模拟器测不出这些问题：

- [ ] **至少 2 台设备**（不同尺寸，如 iPhone SE + iPhone 16 Pro Max）
- [ ] **横屏**显示正常，文字不被刘海/灵动岛裁切
- [ ] **连续播放 10 分钟**：观察发热、耗电、内存
- [ ] **杀进程重进**：进度是否正确恢复
- [ ] **首次启动**：是否卡在启动页
- [ ] 切换后台再回来，画面是否正常恢复
- [ ] 开启「减弱动态效果」「省电模式」后的表现

### B. App Store Connect 资料

- [ ] **App 名称**：`哐当哐当`
- [ ] **副标题**（≤30 字）：建议「在行驶的列车上，看变换的风景」
- [ ] **描述**
- [ ] **关键词**（≤100 字符）
- [ ] **分类**：旅游 / 休闲
- [ ] **年龄分级**：4+（无用户生成内容、无广告、无联网）
- [ ] **支持网址**：至少一个可访问页面
- [ ] **营销网址**（可选）
- [ ] **版权信息**：年份 + 权利人
- [ ] **隐私政策 URL** ← **必填**，用 `文档/隐私政策.md` 托管
- [ ] **App 隐私问卷**：选「**不收集数据**」

### C. 截屏（门面值，值得花时间）

- [ ] iPhone 6.7"/6.9" 至少 1 张（**必需**）
- [ ] iPhone 6.5" 至少 1 张（**必需**）
- [ ] 建议共 5~8 张，覆盖：列表页、播放中、隧道黑场、段落过渡、设置页
- [ ] 尺寸：6.7" 为 1290×2796，6.5" 为 1242×2688

> 💡 我可以帮你做：用模拟器截图 + 加上文案排版，产出符合尺寸要求的成品。
> 说一声就动手。

### D. 导出与上传

- [ ] Xcode → Product → Archive（**用 Release 模式**）
- [ ] 签名选你的 Apple ID / 团队
- [ ] 在 App Store Connect 创建 App 记录（Bundle ID + SKU）
- [ ] 上传构建版本
- [ ] 填写所有元数据
- [ ] 提交审核

---

## 三、付费：暂时不启用，但代码保留

### 判断依据

当前**只有一条线路且是免费的**——没有第二条线路可卖，
付费功能**无处可用**。现在接 RevenueCat 属于过早优化。

### 现状是自洽的

| 情况 | 行为 |
|---|---|
| 不传 `REVENUECAT_API_KEY` | 自动降级为 `NoopPurchaseService`，付费入口显示"当前版本未启用内购" |
| 当前唯一线路 `free: true` | 段卡不显示锁，paywall 不可达 |

### 保留的资产（不删）

- `lib/core/purchase/` —— 抽象 + 解析 + 控制器，**纯 Dart 可单测**
- `lib/platform/purchase/revenuecat_service.dart` —— RevenueCat 适配
- `lib/features/paywall/` —— 购买页
- 设置页的「恢复购买」入口 + 付费状态卡
- 段卡锁标记

**等有第二条线路时**，只需三步：
1. 取 `appl_` 开头的 Public SDK Key
2. 后台建 Product + Entitlement + Offering
3. 构建时加 `--dart-define=REVENUECAT_API_KEY=appl_xxx`

> 包体影响可忽略（71.3MB 远低于 200MB 限制）。

### 建议的小改动

上架前把版本号从 `0.1.0+1` 改成 `1.0.0+1`。

---

## 四、可以推迟的

| 项 | 说明 |
|---|---|
| **Android 版** | README 提到需 target API 36（Google Play 要求），另开一轮 |
| 付费 | 等第二条线路 |
| 试用期 / 家庭共享 | 后台可配，产品上暂不需要 |
| 段落过渡标签时机 | 当前略早于画面淡入，视觉上可接受 |

---

## 五、附：重新加入隐私清单的正确做法

手改 `project.pbxproj` 极易失败（UUID、四个段落都要改）。
用 Xcode 自带的 `xcodeproj` 工具：

```bash
cd ios && ruby -e "
require 'xcodeproj'
project = Xcodeproj::Project.open('Runner.xcodeproj')
target = project.targets.find { |t| t.name == 'Runner' }
file = project.new_file('Runner/PrivacyInfo.xcprivacy')
target.resources_build_phase.add_file_reference(file)
project.save
"
```

验证是否进包：

```bash
flutter build ios --release --no-codesign
find build/ios/iphoneos/Runner.app -name "*.xcprivacy"
```

应看到 `Runner.app/PrivacyInfo.xcprivacy`（在**根目录**，不在 Frameworks 里）。