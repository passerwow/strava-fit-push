<div align="center">
  <img src="assets/icon.png" width="96" height="96" alt="Strava 传轨 Logo" />
  <h1>Strava 传轨 (FIT Push)</h1>
  <p>轻量级 Android Strava 轨迹上传工具 —— 坐标纠偏 · 地图预览 · 自动查重 · 免订阅直传</p>

  <p>
    <a href="https://github.com/passerwow/strava-fit-push/releases/latest">
      <img src="https://img.shields.io/github/v/release/passerwow/strava-fit-push?color=FC4C02&label=Release" alt="Latest Release" />
    </a>
    <a href="https://github.com/passerwow/strava-fit-push/actions/workflows/build-android.yml">
      <img src="https://github.com/passerwow/strava-fit-push/actions/workflows/build-android.yml/badge.svg" alt="Build Android APK" />
    </a>
    <img src="https://img.shields.io/badge/Android-arm64--v8a-3DDC84?logo=android&logoColor=white" alt="Android arm64-v8a" />
    <img src="https://img.shields.io/badge/APK-~9.0%20MB-1F2937" alt="APK Size ~9.0 MB" />
    <a href="LICENSE">
      <img src="https://img.shields.io/badge/License-GPL--3.0-blue.svg" alt="License GPL-3.0" />
    </a>
  </p>
</div>

**Strava 传轨 (FIT Push)** 是一款专为 Android 打造的运动轨迹上传助手，支持直接导入本地 `.fit`、`.gpx`、`.tcx` 文件或接管系统分享，提供 **中国大陆偏移纠偏与地图实时预览**、**盘位自动扫描 + SHA-256 查重/屏蔽** 以及 **WebView 免订阅直传**，安装包仅约 **9.0 MB**。

---

## 下载与安装

1. 前往 [**Releases 最新版本**](https://github.com/passerwow/strava-fit-push/releases/latest) 下载 `strava-fit-push-v*-arm64-v8a.apk` 安装包并安装（支持主流 64 位 Android 设备）。
2. 如需体验最新提交构建，可在 [**GitHub Actions**](https://github.com/passerwow/strava-fit-push/actions/workflows/build-android.yml) 最近一次绿色构建记录底部的 **Artifacts** 中下载 `strava-fit-push-android-arm64-apk`。

### 3 步快速上手

1. **连接 Strava**：打开应用点击顶部连接入口，默认通过内置 **Strava WebView** 登录账号即可直接上传（也支持在设置中切换为 **Strava Official API**）。
2. **导入轨迹**：
   - 在首页点击选取 `.fit` / `.gpx` / `.tcx` 文件（支持多选）；
   - 或在文件管理器、码表 Companion App 中选择 **分享 / 用其他应用打开 → Strava 传轨**；
   - 或在 **设置 → 盘位自动扫描** 中添加导出目录，开启自动扫描新文件。
3. **预览纠偏并上传**：在底部审查页核对地图轨迹与纠偏前（虚线）/纠偏后（实线）效果，确认运动类型与标题后点击上传。

---

## 核心特性

- **双通道连接，免订阅可用**：默认内置 Strava WebView 直传方案，无需申请 API 应用或开通 Strava 订阅；高阶用户亦可在设置内填写个人 `Client ID` / `Client Secret` 切换官方 OAuth API 通道。
- **实时地图预览与双向坐标纠偏**：
  - 内置无第三方商业地图 SDK 依赖的交互式预览画布（支持双指/按钮缩放与拖拽）。
  - 支持 `无纠偏`、`GCJ-02 → WGS-84`、`WGS-84 → GCJ-02` 切换，红/橙实线与半透明虚线同屏对比纠偏前后走向。
  - 提供 **暗黑**、**街道**（高德 2× 瓦片）、**卫星**（Esri 高清卫星影像）三套图层，支持自定义 **默认地图图层**。
- **多文件独立审查与跳过/屏蔽隔离**：
  - 批量导入多条轨迹时，每条轨迹独立保存标题、运动类型与纠偏方案。
  - 支持 **跳过本次** 或 **永久屏蔽**：已跳过/已屏蔽轨迹自动归入独立分组并降暗标示，防止误传。
- **多盘位自动扫描与 SHA-256 去重**：
  - 可配置多个本地存储目录进行浅层扫描（深度 ≤ 2），支持在发现新文件弹窗内直接点击进入对应轨迹审查或快捷屏蔽。
  - 通过文件内容 **SHA-256 指纹** 识别已上传或已屏蔽轨迹（重命名拷贝也能准确识别），支持随时恢复或清空列表。
- **本地 JSON 备份与恢复**：
  - 支持将扫描盘位、自动扫描开关、默认纠偏、默认图层、外观主题及已上传/屏蔽指纹导出为单一 JSON 文件，并在更换设备或重装后选择 **合并** 或 **覆盖** 恢复。
  - **严格脱敏**：备份文件不包含任何 Strava 账号凭证、API Secret、OAuth Token 或 WebView Cookie。
- **极致轻量化**：仅保留 Android 核心模块并启用 R8 混淆、资源压缩与分 ABI 打包，arm64-v8a Release APK 体积约 **9.0 MB**。

---

## 常见问题（FAQ）

<details>
<summary><strong>1. 中国大陆录制的轨迹需要开启坐标系纠偏吗？</strong></summary>

- **大多数专业码表 / 手表（Garmin、COROS、Wahoo、Bryton 等）导出的原始 `.fit`**：通常本身已经是标准 `WGS-84` 坐标，选择 **无纠偏** 即可；若叠加到高德“暗黑/街道”底图预览，组件会自动在展示层做展示映射，上传原文件保持不变。
- **部分国内运动 App / 特定设备导出的带偏 `GCJ-02`（火星坐标）轨迹**：如果发现上传到 Strava 后整体向东南/西北偏移数百米，在审查页选择 **GCJ-02 → WGS-84**（也可在设置里设为默认值），应用会在上传前重写轨迹坐标。

</details>

<details>
<summary><strong>2. WebView 模式与 Official API 模式有什么区别？</strong></summary>

- **Strava WebView（默认）**：直接复用浏览器网页端登录态上传文件，门槛最低、不限制订阅状态，推荐日常使用。
- **Strava Official API**：通过 Strava 开发者 OAuth2 接口上传，需自备 API 应用信息并填写在设置中，适合需要稳定标准 API 通道的用户；凭证通过系统加密存储（`FlutterSecureStorage`）保存在本地。

</details>

<details>
<summary><strong>3. 为什么“盘位自动扫描”需要管理外部存储权限？</strong></summary>

- Android 11+ 对直接遍历用户自选文件夹下的 `.fit` / `.gpx` / `.tcx` 文件限制严格，开启盘位扫描时需要授予存储读取/文件访问权限以扫描指定目录；若你仅通过手动选文件或系统分享导入，则无需开启该权限。

</details>

---

## 从源码构建

<details>
<summary>展开查看本地构建环境、命令与项目结构</summary>

### 环境要求

- **Flutter**：3.47+（Dart SDK `^3.11.0`，已通过 Flutter 3.50.1 验证）
- **JDK**：Java 21
- **Android Build Stack**：AGP `9.1.1` / Gradle `9.3.1`

### 构建命令

```bash
# 1. 获取依赖
flutter pub get

# 2. 运行单元测试与静态分析
flutter test
flutter analyze --no-fatal-infos

# 3. 构建 arm64-v8a Release APK
flutter build apk --release --split-per-abi --split-debug-info=build/debug-info --obfuscate
```

> **AGP 9 说明**：由于上游 `flutter_inappwebview_android: 1.1.3` 构建脚本仍引用旧版 `proguard-android.txt`，在全新环境下使用 AGP 9 构建前，需将其 Pub 缓存内的 `android/build.gradle` 中的 `proguard-android.txt` 替换为 `proguard-android-optimize.txt`（详见 [`.github/workflows/build-android.yml`](.github/workflows/build-android.yml)）。

### 代码结构

```text
lib/
├── main.dart                  # 应用入口、主题配色、首页看板、系统分享与深链监听
├── app_prefs.dart             # 全局偏好单例（默认纠偏、默认图层、主题、提示扩展）
├── coord_fixer.dart           # GCJ-02 <-> WGS-84 算法与 FIT/GPX/TCX 解析重写
├── track_map_preview.dart     # 零 SDK 依赖的 Web Mercator 瓦片地图与对比渲染
├── upload_review_sheet.dart   # 多文件独立审查弹窗（待传/跳过分组、屏蔽控制）
├── scan_dedup_manager.dart    # 多盘位目录扫描、SHA-256 指纹查重与屏蔽管理
├── scan_folders_page.dart     # 扫描目录管理、屏蔽名单管理、发现文件交互弹窗
├── backup_manager.dart        # 本地 JSON 备份导出、解析预览与合并/覆盖恢复
├── strava_service.dart        # 上传调度服务与 API OAuth/安全存储封装
├── strava_webview.dart        # Strava WebView 登录桥接与直传页
└── settings_page.dart         # 设置页（同步方式、默认纠偏、默认图层、扫描、备份）
```

</details>

---

## 隐私与开源协议

- **本地优先，零遥测**：轨迹解析、坐标纠偏、SHA-256 指纹与设置备份全部在本地设备执行，应用不连接任何开发者私有服务器。
- **开源协议**：本项目基于 [**GNU General Public License v3.0 (GPL-3.0)**](LICENSE) 协议开源；任何修改与再分发须同样遵循 GPL-3.0 并公开对应源码。
- **致谢与声明**：项目精简重构自开源项目 [`xqdoo00o/strava_auto`](https://github.com/xqdoo00o/strava_auto)，与 Strava 官方无任何从属或关联关系。
