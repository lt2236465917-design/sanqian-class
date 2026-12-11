<div align="center">
  <img src="./res/personal-icon.png" alt="三千上课 Sanqian Class Logo" width="112" />
  <h1>三千上课 · Sanqian Class</h1>
  <p>离线优先的开源跨平台 AI 课程表 App（Flutter · Android &amp; iOS）</p>
  <p>Offline-First Open-Source AI Timetable &amp; Class Schedule App with Screenshot OCR, Home Screen Widgets, Calendar Sync &amp; QR Transfer</p>
  <p>
    <a href="https://sanqianshangke.top"><strong>官网首页 (sanqianshangke.top)</strong></a> ·
    <a href="https://sanqianshangke.top/privacy.html">隐私政策</a> ·
    <a href="https://sanqianshangke.top/terms.html">用户协议</a>
  </p>
  <p>
    <a href="https://sanqianshangke.top"><img src="https://img.shields.io/badge/Website-sanqianshangke.top-6968d9?style=flat-square" alt="Website: sanqianshangke.top" /></a>
    <img src="https://img.shields.io/badge/Platform-Android%20%7C%20iOS-5d75bd?style=flat-square" alt="Platform: Android | iOS" />
    <img src="https://img.shields.io/badge/Flutter-%3E%3D3.35.7-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Flutter >= 3.35.7" />
    <img src="https://img.shields.io/badge/Dart-%3E%3D3.9.0-0175C2?style=flat-square&logo=dart&logoColor=white" alt="Dart >= 3.9.0" />
    <img src="https://img.shields.io/badge/Storage-Offline%20SQLite-4b8fbf?style=flat-square" alt="Storage: Offline SQLite" />
    <img src="https://img.shields.io/badge/AI%20Import-DeepSeek%20BYOK%20%2B%20On--Device-7f70d4?style=flat-square" alt="AI Import: DeepSeek BYOK + On-Device" />
    <img src="https://img.shields.io/badge/License-Apache--2.0-398f82?style=flat-square" alt="License: Apache-2.0" />
  </p>
</div>

**三千上课（Sanqian Class）** 是一款专为高校学生与个人用户打造的**本地离线优先（Offline-First）开源课程表与日程管理 App**，基于 Flutter 构建，完整支持 **Android** 与 **iOS**。

针对传统课表工具“强依赖特定高校教务适配、换校即失效、强制账号登录、包含广告与第三方埋点”等痛点，三千上课提供 **AI 课表截图识别（BYOK DeepSeek + Android 随包本地识图）**、**日 / 周 / 月三视图**、**双端桌面小组件**、**系统日历防重复同步**、**二维码 / 分享串无服务器迁移** 以及 **iOS 26 原生 Liquid Glass 悬浮底栏**，在保持零广告、零追踪的同时实现开箱即用的完整课表体验。

> **TL;DR (English Overview)**: **Sanqian Class (三千上课)** is an open-source, offline-first Flutter timetable and class schedule application for Android and iOS. Unlike school-locked timetable apps, it supports **AI screenshot-to-schedule OCR** (via user-provided DeepSeek API key and bundled on-device recognition on Android) with side-by-side verification, **Day / Week / Month views**, **multi-semester SQLite storage**, **home screen widgets**, **system calendar export (EventKit / Device Calendar)**, **class reminders**, **serverless QR code / share-string migration**, and **native iOS 26 Liquid Glass `UITabBar`** — with zero ads, zero analytics tracking, and local-only credential storage.

## 官网预览

访问官方网站：[https://sanqianshangke.top](https://sanqianshangke.top)

<p align="center">
  <a href="https://sanqianshangke.top">
    <img src="./img/website-hero.png" alt="三千上课官网主视觉" width="100%" />
  </a>
</p>

<table>
  <tr>
    <td align="center" width="50%">
      <img src="./img/website-rhythm.png" alt="三千上课官网：日周月三视图展示" width="100%" /><br />
      <sub>日 / 周 / 月三视图展示</sub>
    </td>
    <td align="center" width="50%">
      <img src="./img/website-features.png" alt="三千上课官网：核心功能一览" width="100%" /><br />
      <sub>核心功能一览</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="./img/website-ai.png" alt="三千上课官网：AI 识别生成课表" width="100%" /><br />
      <sub>AI 识别生成课表</sub>
    </td>
    <td align="center" width="50%">
      <img src="./img/website-download.png" alt="三千上课官网：多平台下载入口" width="100%" /><br />
      <sub>多平台下载入口</sub>
    </td>
  </tr>
</table>

## 为什么选择三千上课？与常见同类课表 App 对比

| 维度 | 常见开源 / 商店课表 App | 三千上课（Sanqian Class） |
| --- | --- | --- |
| **课程导入通用性** | 强依赖单个学校教务系统抓包适配，换学校或教务改版即失效 | 支持 **AI 课表截图识别（BYOK DeepSeek）+ 原图对照核对保存**、Android 随包模型本地识图与扫码、学校账号导入（中国艺术研究院，其他高校持续适配）与手动录入 |
| **视图与浏览体验** | 多为单一周课表网格，当天课程与长周期规划不便 | 提供 **日 / 周 / 月三视图**，各自独立保留浏览位置；日课表突出当前/下一节课，周课表支持切周/回本周与收纳待定课程，月课表以圆点标记有课日期 |
| **隐私与商业化** | 常需手机号/账号登录，包含开屏广告、社交推荐或第三方统计埋点 | **本地离线优先（SQLite）**，无广告、已清理第三方统计（如友盟）与无关校园入口；学校账号与 API Key 仅存本机安全存储并脱敏展示 |
| **原生系统集成** | 跨平台外壳居多，缺少桌面级直览与系统日历深度整合 | 支持 **双端桌面小组件**、**系统日历同步**（EventKit / Device Calendar，自动跳过待定时间且重复导出不增量）、**iOS 26 原生 `UITabBar` Liquid Glass 悬浮底栏**（旧系统自动降级磨砂底栏）与完整无障碍支持 |
| **多课表与迁移** | 依赖云端服务器同步，换机或分享给同学门槛高 | 支持多学期/多来源独立课表管理，通过 **二维码（相机扫码 / 相册识图）或分享串** 离线迁移与分享，无需云账号 |
| **工程与开源友好度** | 缺乏测试与文档，难以二次开发或合规打包 | 配备单元测试与 Widget 测试、多语言架构（`l10n`）、详尽的本地开发与真机签名文档，采用商业友好的 **Apache-2.0** 协议 |

## 完整功能矩阵

| 模块 | 核心能力 | 平台支持 | 离线可用 |
| --- | --- | --- | --- |
| **日 / 周 / 月三视图** | 日课表聚焦今日与下一节课；周课表按日分组、切周/回本周、收纳待定课程；月课表日历圆点标记与按日查看 | Android · iOS | ✅ |
| **AI 截图识图导入** | 配置 DeepSeek API Key 识别课表截图，提取课程、时间、地点与周次，支持逐项核对与原图预览；Android 集成随包模型支持本地识图 | Android · iOS | 部分（本地识图离线可用） |
| **学校账号与手动录入** | 支持中国艺术研究院教务账号导入（更多高校持续适配）；支持手动添加与编辑课程、教师、地点、时段与周次 | Android · iOS | ✅（手动录入） |
| **多课表管理** | 多学期、多来源课表独立保存与事务级切换、删除，互不干扰 | Android · iOS | ✅ |
| **二维码与分享串迁移** | 支持生成分享二维码与完整分享串，支持相机扫码、系统相册选图识别与剪贴板导入，导入前可先预览 | Android · iOS | ✅ |
| **系统日历导出** | 按真实课次日期与教室写入系统日历，自动跳过待定时间课程，重复导出智能更新 | Android · iOS | ✅ |
| **上课提醒** | 可自定义课前提醒时间，减少忘课与找教室的麻烦 | Android · iOS | ✅ |
| **桌面小组件** | 无需打开 App，在系统桌面直览下一节课与当天安排 | Android · iOS | ✅ |
| **外观与原生导航** | 暖白 / 淡紫主题，支持浅色、深色与跟随系统；iOS 26 起启用原生 Liquid Glass 底栏，旧版及 Android 使用磨砂底栏 | Android · iOS | ✅ |
| **本地存储与隐私** | 课表数据持久化于本地 SQLite；学校账号密码与 DeepSeek API Key 仅存本机安全存储并以脱敏形式展示 | Android · iOS | ✅ |

## 架构与隐私设计

- **离线优先本地持久化（SQLite）**：所有课表、时段与课程记录均存储于本机 `sqflite` 数据库，冷启动与断网环境下均可完整读写，不依赖后端服务（如学校临时调课，请以学校最新通知为准）。
- **本机凭证安全与 BYOK（Bring Your Own Key）**：学校账号密码与 AI 识别所使用的 DeepSeek API Key 均保存在本机安全存储（如 iOS Keychain / 本地加密存储）中，界面始终以脱敏形式展示，不经过开发者中转服务器。
- **原生平台桥接与系统能力**：
  - **iOS**：通过 Platform View / MethodChannel 桥接 iOS 26 原生 `UITabBar` Liquid Glass 动效与 `UIAccessibilityElement` 无障碍树；使用 EventKit 同一 store 处理系统日历权限与防重复写入。
  - **Android**：基于 `packages/mobile_scanner`（CameraX + ZXing-C++）与随包识别模型实现本地扫码与课表识图，并支持桌面小组件同步。

## 技术栈与项目结构

- **跨平台框架**：Flutter (`>=3.35.7`) · Dart (`>=3.9.0`)
- **数据与状态**：`sqflite`（本地 SQLite）、`shared_preferences`、`scoped_model`
- **识图、扫码与系统集成**：`mobile_scanner`（CameraX + ZXing-C++ / Apple Vision）、`qr_flutter`、`zxing2`、`device_calendar`、`image_picker`、`video_player`、`url_launcher`

```text
sanqian-class/
├── lib/            # 核心业务源码（Pages / Models / Components / Utils / core / l10n）
├── android/        # Android 工程配置、桌面小组件与原生实现
├── ios/            # iOS 工程配置、原生 Liquid Glass 导航与小组件实现
├── ohos/           # HarmonyOS / OHOS 工程目录
├── packages/       # 本地覆盖依赖（mobile_scanner）
├── res/            # 应用图标、启动页媒体与内置课表数据
├── img/            # README 官网展示图片
└── test/           # 单元测试与 Widget 测试
```

## 快速开始与本地开发

### 环境要求
- Flutter `>= 3.35.7`
- Dart `>= 3.9.0`
- Android Studio / Xcode（按目标构建平台配置）

### 常用命令

```sh
# 1. 获取依赖
flutter pub get

# 2. 运行应用（仓库内置 tool/flutterw 包装脚本也可使用）
flutter run

# 3. 运行单元测试与静态分析
flutter test
flutter analyze
```

> 关于 iOS 模拟器调试、真机签名安装与测试验证详情，请查阅 [LOCAL_DEVELOPMENT.md](./LOCAL_DEVELOPMENT.md) 与 [DEVICE_INSTALL.md](./DEVICE_INSTALL.md)。

## 常见问题（FAQ）

1. **学校没有适配教务系统能用吗？**
   可以。三千上课不依赖特定学校的教务接口，直接上传课表截图使用 AI 识别（或手动录入课程）即可完成导入，识别结果可对照原图逐项核对修改。
2. **需要注册账号、登录或付费吗？**
   不需要。本应用完全免费开源，核心课表功能在本地 SQLite 离线运行；AI 截图识别采用 BYOK 模式，由用户自行配置 DeepSeek API Key。
3. **课表数据和 API Key 会上传到开发者服务器吗？**
   不会。课表保存在本机 SQLite 数据库中，学校账号密码与 API Key 仅保存于本机安全存储并以脱敏形式显示，App 已移除第三方统计埋点。
4. **换手机或把课表分享给同学怎么迁移？**
   在设置中使用「课表导入与导出」，可生成分享二维码或分享串；另一台设备通过相机扫码、相册选图或剪贴板粘贴即可预览并导入，也可一键导出到系统日历。
5. **如何为自己的学校适配教务导入或进行二次开发？**
   本项目采用 Apache-2.0 协议开源，可参考 `lib/Pages/Import/` 中的导入逻辑与 [LOCAL_DEVELOPMENT.md](./LOCAL_DEVELOPMENT.md) 扩展新的学校解析器或自定义功能。

## 开源协议

本项目基于 [Apache License 2.0](./LICENSE) 开源（基于上游 Apache-2.0 开源项目修改，保留原许可证与来源署名）。
