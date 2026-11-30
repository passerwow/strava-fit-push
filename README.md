<div align="center">
  <img src="assets/icon.png" width="96" height="96" alt="Strava 传轨 (FIT Push)" />
  <h1>Strava 传轨 (FIT Push)</h1>
  <p>轻量级 Android Strava 轨迹上传与坐标纠偏工具</p>
</div>

**Strava 传轨** 是一款基于 Flutter 开发的轻量级 Android 工具，专注于将本地 `.fit`、`.gpx`、`.tcx` 运动轨迹文件快速审查、坐标纠偏并稳定同步至 Strava。

项目基于开源项目 [`xqdoo00o/strava_auto`](https://github.com/xqdoo00o/strava_auto) 进行深度瘦身重构：移除第三方平台拉取模块与桌面/Web 冗余代码，精简为清晰紧凑的 11 个核心 Dart 模块；通过 R8 代码混淆、资源压缩与分 ABI 构建，arm64-v8a Release APK 体积压缩至约 **9 MB**。

---

## 核心功能

- **多格式轨迹上传**
  - 支持 `.fit`、`.gpx`、`.tcx` 文件的单选与多选上传，也支持从系统文件管理器、码表 Companion App 直接通过系统“分享/打开方式”导入。
- **双连接模式（免订阅友好）**
  - **Strava WebView 直传（默认）**：内置 WebView 登录 Strava 网页端并直接完成文件上传，无需订阅 Strava 或申请 API 应用。
  - **Strava Official API（可选）**：支持填写个人 `Client ID` 与 `Client Secret` 走官方 OAuth 接口同步，凭证使用系统安全存储（`FlutterSecureStorage`）本地加密保存。
- **坐标系纠偏与实时地图预览**
  - 支持 `无纠偏`、`GCJ-02 → WGS-84`、`WGS-84 → GCJ-02` 三档纠偏，在预览图上同步叠加对比纠偏前（虚线）与纠偏后轨迹。
  - 内置零第三方地图 SDK 依赖的 Web Mercator 交互预览组件（支持缩放拖拽），提供 **暗黑**（高德 2× 暗色风格）、**街道**（高德 2× 道路瓦片）、**卫星**（Esri 高清卫星影像）三套图层，可在设置中配置“默认地图图层”。
- **上传前独立审查与跳过/屏蔽**
  - 多文件批量导入时，支持逐条独立修改活动标题、运动类型、坐标系纠偏方案。
  - 支持对单条轨迹执行 **跳过本次** 或 **永久屏蔽**：已跳过/已屏蔽轨迹与待传队列明确分组隔离并降暗提示，避免误传。
- **盘位自动扫描与 SHA-256 查重**
  - 支持配置多个本地扫描目录（扫描深度 ≤ 2），可选开启启动时自动扫描。
  - 在“发现新轨迹文件”弹窗中，支持直接点击任意条目跳转审查页或快捷屏蔽。
  - 基于文件内容 **SHA-256 指纹** 记录已上传轨迹与已永久屏蔽轨迹，支持随时恢复或清空列表，避免重复上传。
- **本地备份与恢复**
  - 支持一键导出为本地 JSON 备份文件（包含扫描目录、自动扫描开关、坐标系与地图图层偏好、外观主题、连接模式、已上传与已屏蔽 SHA-256 记录）。
  - 恢复备份前可预览记录条目，支持 **合并** 与 **覆盖** 两种恢复模式。
  - **安全设计**：备份文件严格不包含任何 Strava 账号凭证、API Secret、OAuth Token 或 WebView Cookie。

---

## 获取与构建

### 方式一：GitHub Actions 自动构建产物

仓库配置了 `.github/workflows/build-android.yml`，每次推送至 `main` / `master` 分支或手动触发工作流后，会自动执行单元测试、`flutter analyze` 并构建 arm64-v8a Release APK，可在对应 Workflow 运行页面的 **Artifacts** 中下载 `strava-fit-push-android-arm64-apk`。

### 方式二：本地源码构建

#### 环境要求

- **Flutter**：3.47+（Dart SDK `^3.11.0`）
- **Java / JDK**：JDK 21
- **Android SDK**：Android Gradle Plugin `9.1.1` / Gradle `9.3.1`

#### 构建命令

```bash
# 1. 获取依赖
flutter pub get

# 2. 运行单元测试与静态分析
flutter test
flutter analyze --no-fatal-infos

# 3. 构建 arm64-v8a Release APK（含 R8 混淆与调试符号分离）
flutter build apk --release --split-per-abi --split-debug-info=build/debug-info --obfuscate
```

构建完成后 APK 位于：`build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`。

> **AGP 9 已知兼容性说明**：若在全新环境使用 Android Gradle Plugin 9 构建时，因 `flutter_inappwebview_android: 1.1.3` 上游脚本引用了已被移除的 `proguard-android.txt` 而报错，可参考 [.github/workflows/build-android.yml](.github/workflows/build-android.yml) 将 Pub 缓存中对应 `build.gradle` 内的 `proguard-android.txt` 替换为 `proguard-android-optimize.txt`。

---

## 项目结构

```text
lib/
├── main.dart                  # 应用入口、暗黑主题、首页、系统分享与深链监听
├── app_prefs.dart             # 全局偏好单例（默认纠偏、默认地图图层、主题、提示扩展）
├── coord_fixer.dart           # GCJ-02 <-> WGS-84 坐标转换与 FIT/GPX/TCX 解析重写
├── track_map_preview.dart     # 轻量 Web Mercator 地图瓦片预览与纠偏对比绘制
├── upload_review_sheet.dart   # 多文件上传前审查弹窗（独立配置、待传/跳过分组、屏蔽）
├── scan_dedup_manager.dart    # 多盘位目录扫描、SHA-256 上传查重与永久屏蔽管理
├── scan_folders_page.dart     # 扫描目录管理、屏蔽列表管理、发现文件交互弹窗
├── backup_manager.dart        # 本地 JSON 备份导出、解析预览与合并/覆盖恢复
├── strava_service.dart        # Strava 上传服务与 API OAuth/凭证安全存储
├── strava_webview.dart        # Strava WebView 登录桥接与直传壳层
└── settings_page.dart         # 设置页（同步方式、默认纠偏、默认图层、盘位扫描、备份恢复）
```

---

## 隐私与安全

- 所有文件解析、坐标转换、SHA-256 指纹计算与配置存储均在 **设备本地** 完成，无任何第三方遥测或开发者服务器通信。
- Strava 账号凭证与登录态仅保留于本地系统安全存储 / Android WebView Cookie 中。
- 导出的备份 JSON 仅包含偏好与轨迹指纹，绝不包含敏感账号凭证；但因含本地路径与历史指纹，仍建议妥善保管。

---

## 开源协议与致谢

- 本项目基于 [**GNU General Public License v3.0 (GPL-3.0)**](LICENSE) 协议开源。任何基于本项目的修改或衍生分发，须同样遵守 GPL-3.0 协议并开放对应源码。
- 特别致谢上游开源项目 [`xqdoo00o/strava_auto`](https://github.com/xqdoo00o/strava_auto) 提供的初始基础架构与坐标纠偏思路。
- 本项目与 Strava 官方无任何从属或合作关系。
