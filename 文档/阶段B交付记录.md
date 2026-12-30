# 阶段 B 交付记录：UI 与渲染管线验证

> 2026-10-15 · 播放页 UI + 四层视差渲染管线

---

## 一、交付内容

| 文件 | 行数 | 职责 |
|---|---|---|
| `lib/ui/theme/app_theme.dart` | 52 | 暗色主题、无障碍相关配色 |
| `lib/ui/widgets/common.dart` | 176 | SeamMask 羽化、WindowFrame 车窗框、RoundButton、SegmentLabel |
| `lib/features/player/parallax_layer_view.dart` | 137 | 视差图层视图（不含运动学计算） |
| `lib/features/player/player_controls.dart` | 250 | 控制栏、速度指示、调试面板 |
| `lib/features/player/player_screen.dart` | 190 | 播放页，渲染管线组装 |
| `lib/features/journey_list/journey_list_screen.dart` | 200 | 线路列表页 |
| `lib/main.dart` | 39 | 应用入口（强制横屏） |

**验证结果**：
- `flutter analyze lib test` → **No issues found**
- `flutter build ios --simulator` → **✓ Built Runner.app**

---

## 二、⚠️ 关键发现：素材规格有致命缺陷

### 2.1 问题：四层素材不能各自含完整场景

**现象**：首次叠加模拟时，A/B/C 三层几乎不可见，只有 D 层（电线杆）主导画面。

**根因**：即梦生成的每层素材都是**独立的完整场景**（各含天空+地面）。直接叠加时，后画的层完全不透明，把先画的层全部遮住——最终只剩最上层的 D 层。

各层平均亮度实测：

| 层 | 平均亮度 | 天空区(上33%) | 地面区(下33%) |
|---|---|---|---|
| A | 147 | 177 | 115 |
| B | 85 | 151 | 40 |
| C | 121 | 194 | 61 |
| D | 125 | 142 | 60 |

每层都含完整的天地，没有任何层是"透明带"。

### 2.2 解决方案：按地平线切成带状

产出 `脚本/分层处理.py`，把每层裁成自己那一条带：

| 层 | 保留区间 | 内容 |
|---|---|---|
| A | 0%–62% | 天空 + 远山 |
| B | 30%–78% | 过渡带（丘陵/河谷） |
| C | 44%–100% | 主体地面 |
| D | 55%–100% | 近景剪影 |

相邻层有重叠区避免空隙，带边缘加 40px 垂直羽化。

**处理后验证**：四层纵深成立——A 层雪山在上部、C 层地面在下、D 层电线杆在前景。

---

## 三、⚠️ 图带长度要求（此前遗漏的硬性约束）

### 3.1 现象

首次叠加验证时画面两侧出现**大片灰带**。

### 3.2 根因

```
偏移量范围 0 ~ LOOP（LOOP = 屏宽 × 2.5 = 3200px）
取景窗口 1280px
→ 最远需取到 3200 + 1280 = 4480px 处
```

**图带必须拼足 `LOOP + 屏宽`**，否则取景窗口越界，超出部分被填充为灰色。

| 素材数 | 每张占宽 | 需拼几张才够 |
|---|---|---|
| 3 张 | 1067px | **5 张** |
| 4 张 | 800px | 6 张 |
| 5 张 | 640px | 8 张 |

**素材手册说"4~6 张"是不够的**——实际需要 **8 张以上**，或循环复用同一批（当前采用）。

### 3.3 已在代码中处理

`脚本/verify_stack.py` 与 `ParallaxLayerView` 均按"拼足 LOOP + 屏宽，素材循环复用"实现。

> ⚠️ **待补**：`check_assets.py` 应新增此项检测——图带总宽须 ≥ 屏宽 × 3.5（即 LOOP + 屏宽）。当前 `MIN_STRIP_WIDTH = 2400` 偏小。

---

## 四、环境问题与处置

### 4.1 CocoaPods CDN SSL 失败（阻塞构建）

```
Error: CDN: trunk URL couldn't be downloaded:
  https://cdn.jsdelivr.net/cocoa/Specs/.../PurchasesHybridCommon.podspec.json
  Response: SSL connect error
```

**根因**：`purchases_flutter` 的 iOS 依赖需从 CDN 下载，当前网络环境 SSL 连接失败。

**处置**：暂时注释 `pubspec.yaml` 中的 `purchases_flutter`，先让 UI 层可构建验证。

**恢复步骤**（网络可通时）：
```bash
# 1. 取消 pubspec.yaml 中 purchases_flutter 的注释
# 2. cd ios && pod install
```

### 4.2 Podfile 缺平台声明

```
Error: Automatically assigning platform `iOS` with version `13.0`
```

**修复**：`ios/Podfile` 取消 `# platform :ios, '13.0'` 的注释。

### 4.3 沙箱阻止 Xcode 缓存清理

```
Error (Xcode): unable to attach DB: unable to unlink existing database
```

**处置**：清理 `~/Library/Developer/Xcode/DerivedData/Runner-*` 后沙箱外重建。

---

## 五、代码缺陷修正记录

编译验证共发现 8 处缺陷，全部已修正：

| # | 缺陷 | 修正 |
|---|---|---|
| 1 | `player_controls` 缺 `LayerRole` import | 补 import |
| 2 | `_DebugRow` 内 `viewportWidth` 未定义 | 改为构造参数传入 |
| 3 | `kDebugMode` 未导入 foundation | 补 import |
| 4 | `_missingLayers` 字段未使用 | 移除 |
| 5 | `errorBuilder: (_, __, ___)` 多余下划线 | 改为具名参数 |
| 6 | `builder: (context, _, __)` 多余下划线 | 改为具名参数 |
| 7 | `layer_role.dart` 重复导入 | 去重 |
| 8 | `player_screen` 未使用 app_theme | 移除 |

---

## 六、当前视觉状态评估

### 已成立 ✅

- 四层空间纵深正确（雪山远景 → 地面主体 → 电线杆前景）
- 图带循环无灰带
- 上下层过渡自然（垂直羽化生效）
- D 层逆光剪影质感好

### 待改善 ⚠️

| 问题 | 原因 | 处置 |
|---|---|---|
| A 层天空大面积平涂 | 试构图素材的固有局限 | **明日重生成高清素材时，Prompt 需强调云层/天空细节** |
| B/C 层细节被 A 层天空盖住 | A 层带太高（62%） | 收窄 A 层至 50%，或增强 B/C 层内容 |
| 色温跨度 38 | 各层独立生成 | 统一调色至 R-B ≈ +25 |
| 接缝差 38~65 | 试构图非连续序列 | 高清阶段生成连续序列 |
| 素材仅 3 张 | 试构图每层生成 15 张但只选 3 张 | 明日筛选时每层多留几张 |

---

## 七、下一步

### 明日优先（素材侧）

1. 用剩余额度（140 张）生成**高清成品**（`--size 2048x1152` 精确像素值）
2. **Prompt 修正**：A 层强调天空云层细节，避免大面积平涂
3. 统一调色（R-B → ≈ +25）
4. 生成连续序列（解决接缝）
5. 跑 `分层处理.py` → `verify_stack.py` 验证

### 代码侧（可并行）

- `check_assets.py` 新增图带总宽检测（≥ 屏宽 × 3.5）
- 恢复 RevenueCat 依赖（网络可通时）
- 阶段 C：设置页、状态持久化

---

*配套：`脚本/分层处理.py` · `脚本/verify_stack.py` · `文档/技术规格说明书.md`*