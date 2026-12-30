#!/usr/bin/env python3
"""哐当哐当 · 纯 Dart 验证工程同步脚本

为什么需要它
------------
`flutter test` 在本机不可用（`flutter_tester` 需要图形上下文），
故维护一个纯 Dart 工程 `.verify/`，用 `package:test` + Flutter 替身
运行核心层单测。

⚠️ 本脚本存在的意义：**不要手工拼接验证工程文件**。
   手工 replace 曾多次把文件弄乱（类嵌套、花括号不匹配、
   import 相对路径错误），每次排查耗时远超脚本本身。

用法
----
    python3 脚本/sync_verify.py

依赖缓存：PUB_CACHE 指向工作区内的 .pubcache（/tmp 会被系统清理）
"""

import io
import os
import re
import shutil
import subprocess
import sys

RV = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VD = os.path.join(RV, ".verify")
PUB_CACHE = os.path.join(os.path.dirname(RV), ".pubcache")
DART = "/Users/Zhuanz/flutter/bin/cache/dart-sdk/bin/dart"

# Flutter 替身（纯 Dart 版本的核心层需要）
FAKES = '''typedef TickerCallback = void Function(Duration);

class Ticker {
  Ticker(this.onTick);
  final TickerCallback onTick;
  void start() {}
  void dispose() {}

  /// 模拟真实 Ticker：回调时传入**绝对时刻**（不是段内时刻）
  void fire(Duration absolute) => onTick(_start + absolute);
  Duration _start = Duration.zero;
  set startTime(Duration v) => _start = v;
}

class TickerProvider {
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}

class ValueNotifier<T> {
  ValueNotifier(this._value);
  T _value;
  T get value => _value;
  set value(T v) => _value = v;
  void dispose() {}
}

class ChangeNotifier {
  final List<void Function()> _listeners = [];
  void addListener(void Function() l) => _listeners.add(l);
  void notifyListeners() {
    for (final l in List.of(_listeners)) {
      l();
    }
  }

  void dispose() => _listeners.clear();
}

const visibleForTesting = _VT();
class _VT {
  const _VT();
}

void debugPrint(Object? message, {int? wrapWidth}) {
  print(message);
}

/// Flutter 的调试模式常量（替身固定为 true，与 debug 构建一致）
const bool kDebugMode = true;
'''

# 需要移植的核心文件：src → dst 相对路径
CORE_FILES = [
    "lib/core/engine/kinematics.dart",
    "lib/core/engine/segment_transition.dart",
    "lib/core/engine/segment_transition.dart",
    "lib/core/engine/segment_loader.dart",
    "lib/core/journey/layer_role.dart",
    "lib/core/journey/layer_spec.dart",
    "lib/core/journey/segment.dart",
    "lib/core/journey/journey.dart",
    "lib/core/fx/journey_event.dart",
    "lib/core/storage/preferences.dart",
    "lib/core/build_flags.dart",
    "lib/core/purchase/purchase_controller.dart",
    "lib/core/purchase/purchase_service.dart",
    "lib/core/purchase/unlock_resolver.dart",
]

TEST_FILES = [
    "test/kinematics_test.dart",
    "test/journey_event_test.dart",
    "test/preferences_test.dart",
    "test/continue_watching_test.dart",
    "test/segment_transition_test.dart",
    "test/journey_model_test.dart",
    "test/purchase_test.dart",
    "test/purchase_controller_test.dart",
    "test/segment_transition_test.dart",
    "test/journey_model_test.dart",
    "test/purchase_test.dart",
    "test/purchase_controller_test.dart",
]

# 需要额外移植的 UI 纯逻辑函数（从含 Flutter 的文件里抽出）
#continue_card.dart 的 shouldShowContinue 只依赖 PlaybackMemory，
#    但文件顶部 import 了 material，故单独抽取。
EXTRACT_FUNCS = {
    "lib/features/journey_list/continue_card.dart": [
        "shouldShowContinue",
    ],
}


def strip_flutter(src: str) -> str:
    """去掉 Flutter 依赖，改为替身相对路径。"""
    src = src.replace(
        "import 'package:flutter/foundation.dart';\n", "")
    src = src.replace(
        "import 'package:flutter/foundation.dart';\n\n", "")
    src = src.replace(
        "import 'package:flutter/scheduler.dart';\n", "")
    src = src.replace(
        "import 'package:flutter/services.dart' show rootBundle;\n", "")
    # @immutable 与 const 构造在替身下不成立
    src = src.replace("@immutable\n", "")
    # ⚠️ 只降级字段含 Map/List 的类。
    #    TransitionSpec 字段全是标量，可保持 const——
    #    测试里大量使用 const TransitionSpec(...)，降级会连带报错。
    for cls in ("Segment", "Journey"):
        src = src.replace(f"  const {cls}({{", f"  {cls}({{")
    src = src.replace("const TransitionSpec()", "TransitionSpec()")
    # rootBundle 替身
    src = src.replace(
        "await rootBundle.loadString('assets/journeys/$path')",
        "await _Bundle.loadString('assets/journeys/$path')")
    src = src.replace("debugPrint(", "debugPrint(")
    if "_Bundle" in src and "class _Bundle" not in src:
        src += (
            "\n\nclass _Bundle {\n"
            "  static final Map<String, String> files = {};\n"
            "  static Future<String> loadString(String k) async => files[k]!;\n"
            "}\n"
        )
    # listEquals 替身
    if "listEquals(" in src:
        src = src.replace(
            "listEquals(other.files, files)", "_listEq(other.files, files)")
        if "bool _listEq" not in src:
            src += (
                "\n\nbool _listEq(List<String> a, List<String> b) {\n"
                "  if (a.length != b.length) return false;\n"
                "  for (var i = 0; i < a.length; i++) {\n"
                "    if (a[i] != b[i]) return false;\n"
                "  }\n"
                "  return true;\n"
                "}\n"
            )
    return src


def build() -> int:
    # 1. 清理并建目录
    if os.path.isdir(VD):
        shutil.rmtree(VD)
    for sub in ("lib/core/engine", "lib/core/journey", "lib/core/fx",
                "lib/core/storage", "test"):
        os.makedirs(os.path.join(VD, sub), exist_ok=True)

    # 2. pubspec
    io.open(os.path.join(VD, "pubspec.yaml"), "w", encoding="utf-8").write(
        "name: kd_verify\npublish_to: none\nenvironment:\n"
        "  sdk: ^3.10.7\ndependencies:\n  test: ^1.25.0\n")

    # 3. 替身
    io.open(os.path.join(VD, "lib/core/engine/fakes.dart"), "w",
            encoding="utf-8").write(FAKES)

    # 4. 核心文件
    for rel in CORE_FILES:
        src = io.open(os.path.join(RV, rel), encoding="utf-8").read()
        src = strip_flutter(src)
        dst = os.path.join(VD, rel)
        os.makedirs(os.path.dirname(dst), exist_ok=True)

        # 需要 Flutter 替身的文件：把 import 插到**原有 import 之后**，
        # 不能追加到文件末尾（Dart 要求 directive 在声明之前）
        needs_fakes = (
            "extends ChangeNotifier" in src
            or "debugPrint(" in src
            or "@visibleForTesting" in src
            or "extends Ticker" in src
        )
        if "fakes.dart" not in src and needs_fakes:
            # 所有需要替身的文件都在 lib/core/<dir>/ 下，
            # 到 lib/core/engine/fakes.dart 只需回退一层
            lines = src.split("\n")
            last_import = -1
            for i, l in enumerate(lines):
                if l.startswith("import "):
                    last_import = i
            imp = "import '../engine/fakes.dart';"
            if last_import >= 0:
                lines.insert(last_import + 1, imp)
            else:
                lines.insert(0, imp)
            src = "\n".join(lines)

        io.open(dst, "w", encoding="utf-8").write(src)

    # 5. 引擎（特殊处理：直接复用 strip_flutter）
    eng = io.open(os.path.join(RV, "lib/core/engine/journey_engine.dart"),
                  encoding="utf-8").read()
    eng = strip_flutter(eng)
    eng = eng.replace("import 'kinematics.dart';",
                      "import 'kinematics.dart';\nimport 'fakes.dart';")
    eng = eng.replace("  @visibleForTesting\n", "")
    io.open(os.path.join(VD, "lib/core/engine/journey_engine.dart"), "w",
            encoding="utf-8").write(eng)

    # 5.5 build_flags：依赖 Flutter foundation，验证工程用纯 Dart 替身
    io.open(os.path.join(VD, "lib/core/build_flags.dart"), "w",
            encoding="utf-8").write(
        "// 验证工程替身：真实实现依赖 Flutter SDK 的 kDebugMode\n"
        "const bool kShowDebugPanel = false;\n")

    # 6. storage 的两个文件（需要 Flutter 特有的部分用替身）
    store = io.open(os.path.join(RV, "lib/core/storage/preferences_store.dart"),
                    encoding="utf-8").read()
    # 移植 InMemory 实现（单测需要）
    i = store.find("/// 内存实现（单测与降级用）")
    mem = store[i:] if i >= 0 else ""
    if mem:
        # 去掉对 SharedPreferences 的依赖（验证工程用纯 Dart）
        mem = mem.replace("import 'package:shared_preferences/shared_preferences.dart';", "")
        # 去掉 SharedPreferencesStore 类（它在 lib/ 里用 Flutter）
        marker = "class SharedPreferencesStore"
        k = mem.find(marker)
        if k >= 0:
            mem = mem[:k]
    head = (
        "// 纯 Dart 验证环境：仅接口 + InMemory + SharedPreferences 替身\n"
        "import 'preferences.dart';\n\n"
        "abstract class PreferencesStore {\n"
        "  Future<UserPreferences> load();\n"
        "  Future<void> save(UserPreferences prefs);\n"
        "  Future<UnlockState> loadUnlocks();\n"
        "  Future<void> saveUnlocks(UnlockState state);\n"
        "  Future<void> clear();\n"
        "}\n\n"
        "/// SharedPreferences 的纯 Dart 替身\n"
        "class SharedPreferencesStore implements PreferencesStore {\n"
        "  UserPreferences _p = UserPreferences.defaults;\n"
        "  UnlockState _u = UnlockState.none;\n"
        "  @override\n"
        "  Future<UserPreferences> load() async => _p;\n"
        "  @override\n"
        "  Future<void> save(UserPreferences v) async => _p = v;\n"
        "  @override\n"
        "  Future<UnlockState> loadUnlocks() async => _u;\n"
        "  @override\n"
        "  Future<void> saveUnlocks(UnlockState v) async => _u = v;\n"
        "  @override\n"
        "  Future<void> clear() async {\n"
        "    _p = UserPreferences.defaults;\n"
        "    _u = UnlockState.none;\n"
        "  }\n"
        "}\n\n"
    )
    io.open(os.path.join(VD, "lib/core/storage/preferences_store.dart"), "w",
            encoding="utf-8").write(head + mem)

    ctrl = io.open(os.path.join(RV, "lib/core/storage/preferences_controller.dart"),
                   encoding="utf-8").read()
    ctrl = ctrl.replace("import 'package:flutter/foundation.dart';",
                        "import '../engine/fakes.dart';")
    io.open(os.path.join(VD, "lib/core/storage/preferences_controller.dart"),
            "w", encoding="utf-8").write(ctrl)

    # 6.5 抽取 UI 文件中的纯逻辑函数
    for rel, funcs in EXTRACT_FUNCS.items():
        src = io.open(os.path.join(RV, rel), encoding="utf-8").read()
        out = ["// 自动抽取的纯逻辑函数（供测试使用）",
               "import 'preferences.dart';", ""]
        for fn in funcs:
            i = src.find(f"bool {fn}(")
            if i < 0:
                continue
            # 找到函数结尾（顶层 } ）
            depth = 0
            started = False
            end = i
            for j in range(i, len(src)):
                if src[j] == '{':
                    depth += 1
                    started = True
                elif src[j] == '}':
                    depth -= 1
                    if started and depth == 0:
                        end = j + 1
                        break
            sig_start = src.rfind("///", 0, i)
            seg = src[sig_start if sig_start >= 0 else i:end]
            out.append(seg)
            out.append("")
        dst = os.path.join(VD, "lib/core/storage/_extracted_ui.dart")
        io.open(dst, "w", encoding="utf-8").write("\n".join(out))

    # 6.5 抽取 UI 文件中的纯逻辑函数
    for rel, funcs in EXTRACT_FUNCS.items():
        src = io.open(os.path.join(RV, rel), encoding="utf-8").read()
        out = ["// 自动抽取的纯逻辑函数（供测试使用）",
               "import 'preferences.dart';", ""]
        for fn in funcs:
            i = src.find(f"bool {fn}(")
            if i < 0:
                continue
            # 找到函数结尾（顶层 } ）
            depth = 0
            started = False
            end = i
            for j in range(i, len(src)):
                if src[j] == '{':
                    depth += 1
                    started = True
                elif src[j] == '}':
                    depth -= 1
                    if started and depth == 0:
                        end = j + 1
                        break
            sig_start = src.rfind("///", 0, i)
            seg = src[sig_start if sig_start >= 0 else i:end]
            out.append(seg)
            out.append("")
        dst = os.path.join(VD, "lib/core/storage/_extracted_ui.dart")
        io.open(dst, "w", encoding="utf-8").write("\n".join(out))

    # 7. 测试
    for rel in TEST_FILES:
        t = io.open(os.path.join(RV, rel), encoding="utf-8").read()
        t = t.replace(
            "import 'package:flutter/scheduler.dart';\n"
            "import 'package:flutter_test/flutter_test.dart';\n",
            "import 'package:test/test.dart';\n")
        t = t.replace("import 'package:flutter_test/flutter_test.dart';",
                      "import 'package:test/test.dart';")
        t = t.replace("import 'package:kuangdang/", "import 'package:kd_verify/")
        # UI 纯逻辑测试：重定向到抽取文件
        t = t.replace(
            "import 'package:kd_verify/features/journey_list/continue_card.dart';",
            "import 'package:kd_verify/core/storage/_extracted_ui.dart';")
        # UI 纯逻辑测试：重定向到抽取文件
        t = t.replace(
            "import 'package:kd_verify/features/journey_list/continue_card.dart';",
            "import 'package:kd_verify/core/storage/_extracted_ui.dart';")
        if "engine/fakes.dart" not in t and "journey_engine.dart" in t:
            t = t.replace(
                "import 'package:kd_verify/core/engine/journey_engine.dart';",
                "import 'package:kd_verify/core/engine/fakes.dart';\n"
                "import 'package:kd_verify/core/engine/journey_engine.dart';")
        io.open(os.path.join(VD, rel), "w",
                encoding="utf-8").write(t)

    print(f"✓ 验证工程已重建：{VD}")
    print(f"  核心 {len(CORE_FILES) + 3} 文件 · 测试 {len(TEST_FILES)} 文件")
    return 0


def run() -> int:
    env = dict(os.environ)
    env["PUB_CACHE"] = PUB_CACHE
    os.makedirs(PUB_CACHE, exist_ok=True)

    r = subprocess.run([DART, "pub", "get"], cwd=VD, env=env,
                       capture_output=True, text=True)
    if r.returncode != 0:
        print("✗ pub get 失败：\n" + r.stderr[-800:])
        return 1

    r = subprocess.run([DART, "analyze", "lib", "test"], cwd=VD, env=env,
                       capture_output=True, text=True)
    tail = r.stdout.strip().split("\n")[-1] if r.stdout.strip() else ""
    print(f"  analyze: {tail}")
    if r.returncode != 0 and "No issues found" not in tail:
        print(r.stdout[-1500:])

    r = subprocess.run([DART, "test"], cwd=VD, env=env,
                       capture_output=True, text=True)
    out = r.stdout.strip().split("\n")[-1] if r.stdout.strip() else ""
    print(f"  test: {out}")
    if r.returncode != 0:
        print(r.stdout[-1500:])
    return 0 if r.returncode == 0 else 1


if __name__ == "__main__":
    if "--run" in sys.argv:
        sys.exit(build() or run())
    build()
    run()