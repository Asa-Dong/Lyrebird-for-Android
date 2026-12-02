# 琴鸟晨鸣 · Lyrebird for Android

[中文](./README.md) | [English](./README_EN.md)

基于物理鸣管建模的 Android 实时鸟鸣合成器，源自开源项目 [sha5b/M5Stack-Lyrebird](https://github.com/sha5b/M5Stack-Lyrebird) 与 [sha5b/Lyrebird](https://github.com/sha5b/Lyrebird)。应用内置 **2,423 种雀形目鸣禽** 的声学参数，不依赖任何预录音频文件，所有鸟鸣均在手机端通过 C++ NDK + AAudio 实时物理合成。

## 应用预览

| 首页待机 | 合唱 · 星系 | 合唱 · 频谱 | 独奏 · 百科 |
| :---: | :---: | :---: | :---: |
| ![首页待机](./docs/screenshots/home.jpg) | ![合唱星系](./docs/screenshots/chorus_galaxy.jpg) | ![合唱频谱](./docs/screenshots/chorus_spectrogram.jpg) | ![独奏百科](./docs/screenshots/solo_wiki.jpg) |

## 功能特性

- **实时物理鸣管合成（无采样音频）**
  - 原生 C++ 实现 Mindlin–Laje 物理鸣管振荡器（12 复音、44.1 kHz 立体声等功率声像分布），通过 `dart:ffi` 与 AAudio 低延迟音频流直连。
  - 完整收录 2,423 种鸣禽、12,724 个音节与 2,442 段鸣唱数据，支持双模式声学引擎与防爆音软淡出切换。
- **百鸟合唱 & 单种独奏**
  - **合唱模式**：支持自由选择 `2 / 4 / 6 / 8 / 12` 种随机鸟群同台鸣唱、一键「换一批」、查看当前鸟群名单，并实时显示正在发声的鸟类标签（支持点击直达独奏页）。
  - **独奏模式**：支持随机抽鸟、上/下一只切换、收藏夹管理，以及包含中英文/编号检索的高性能虚拟鸟类名录（点击即试听，不自动收起列表）。
- **星系 / 频谱 / 百科 三视图滑动切换**
  - **星系视图**：3D 声学星系实时点亮当前发声物种，轨迹平滑呼吸。
  - **频谱视图**：实时滚动对数频率曲线（250 Hz – 10 kHz）。
  - **百科视图**（独奏模式）：展示物种插画、中英文生态简介，并支持跳转维基百科与 Bird Album 图鉴。
  - 支持顶部标签点击与主画面左右滑动双向联动。
- **极简淡草绿无边界界面 & 后台播放**
  - 全画幅水彩晨光背景搭配柔和渐变与播放时毛玻璃遮罩，界面清爽通透。
  - 内置中英双语界面与全部 2,423 种鸣禽中文译名（IOC / AviList 标准名）。
  - 集成 Android 前台媒体服务（`LyrebirdPlaybackService`），锁屏与切后台持续稳定播放。

## 目录结构

```text
.
├── android/app/src/main/
│   ├── cpp/
│   │   ├── CMakeLists.txt          # NDK CMake 构建脚本
│   │   ├── lyrebird_core.{h,cpp}   # Mindlin–Laje 物理鸣管合成器与合唱调度器
│   │   ├── audio_engine.cpp        # Android AAudio 浮点立体声输出后端
│   │   ├── lyrebird_ffi.{h,cpp}    # 供 Dart FFI 调用的 C ABI 导出接口
│   │   ├── bird_data_full.h        # 2,423 种鸣禽完整声学参数表
│   │   └── upstream/               # 校准表与星系坐标（calibration.h / galaxy_data.h）
│   └── kotlin/.../
│       ├── MainActivity.kt         # 通知权限申请与前台服务 MethodChannel 桥接
│       └── LyrebirdPlaybackService.kt  # Android 后台媒体播放前台服务
├── assets/
│   ├── data/species_guide.json     # 2,423 种鸟类图鉴索引与离线简介数据
│   └── images/paused_bg.jpg        # 全屏水彩晨光背景图
├── lib/
│   ├── main.dart                   # 主界面、PageView 视图联动与播放控制
│   ├── native/lyrebird_engine.dart # dart:ffi 原生引擎封装
│   ├── l10n/                       # 中英双语 UI 文案与 2,423 种鸟类中文名映射
│   ├── data/species_guide.dart     # 鸟类百科数据加载与按需在线简介获取
│   ├── visuals/                    # 星系、频谱 CustomPainter 与配色方案
│   └── widgets/                    # 鸟类名录虚拟列表与百科详情页
└── test/widget_test.dart           # 核心声学配色与频高归一化单元测试
```

## 构建与运行

### 环境要求

- Flutter SDK `>= 3.35`（Dart SDK `^3.9.2`）
- Android SDK（`minSdk 26` / Android 8.0+）
- Android NDK `28.2.13676358`（已在 `android/app/build.gradle.kts` 中配置）
- JDK 17+

### 常用命令

```bash
# 安装依赖
flutter pub get

# 静态检查与单元测试
flutter analyze
flutter test

# 编译 Debug APK
flutter build apk --debug

# 编译 Release APK
flutter build apk --release

# 安装到已连接的 Android 设备（主用户）
adb install -r --user 0 build/app/outputs/flutter-apk/app-debug.apk
```

## 致谢与许可

- 物理鸣管模型、鸣禽声学语料库、校准表与星系布局源自 [sha5b/Lyrebird](https://github.com/sha5b/Lyrebird) 与 [sha5b/M5Stack-Lyrebird](https://github.com/sha5b/M5Stack-Lyrebird)，其语料与校准数据遵循 **CC BY-NC-SA 4.0** 协议。
- 鸟类插画与外部图鉴链接参考 [Bird Album](https://birdalbum.com/) 与 Wikipedia。
