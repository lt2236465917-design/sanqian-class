<div align="center">
  <img src="./res/personal-icon.png" alt="三千上课 Logo" width="112" />
  <h1>三千上课</h1>
  <p>把课程、提醒和每天的安排，放进一个刚刚好的节奏里。</p>
  <p>
    <img src="https://img.shields.io/badge/Platform-Android%20%7C%20iOS-5d75bd?style=flat-square" alt="Platform: Android | iOS" />
    <img src="https://img.shields.io/badge/Flutter-%3E%3D3.35.7-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Flutter >= 3.35.7" />
    <img src="https://img.shields.io/badge/Dart-%3E%3D3.9.0-0175C2?style=flat-square&logo=dart&logoColor=white" alt="Dart >= 3.9.0" />
    <img src="https://img.shields.io/badge/License-Apache--2.0-7bd8d0?style=flat-square" alt="License: Apache-2.0" />
  </p>
</div>

**三千上课**是一款面向高校学生与个人用户的本地离线优先课表 App。支持通过 AI 课表截图识别、学校账号导入或手动录入整理课程，提供日 / 周 / 月三视图查看、上课提醒、桌面小组件与多课表管理，减少忘课与找教室的麻烦。

## 官网预览

<p align="center">
  <img src="./img/website-hero.png" alt="三千上课官网主视觉" width="100%" />
</p>

<p align="center">
  <img src="./img/website-features.png" alt="三千上课官网功能一览" width="100%" />
</p>

## 核心功能

### 1. 日 / 周 / 月三视图课表
- **日课表**：聚焦当天安排，突出展示正在进行或下一节即将开始的课程，无课日提供简洁的下一节提示。
- **周课表**：按日期分组展示一周课程分布，支持切换周次与一键「本周」返回，并收纳待定时间课程。
- **月课表**：以日历圆点标出有课日期，点击日期即可查看当日完整课程安排与详情。

### 2. 多种课程导入方式
- **AI 截图识别课表**：配置 DeepSeek API Key 后上传课表截图，自动提取课程名称、上课时间、地点与周次，支持逐项核对、修改后再保存；Android 端同时集成随包模型以支持本地课表识图与扫码。
- **学校账号导入**：支持从学校页面读取课程并在确认后保存（目前适配中国艺术研究院，其他高校持续适配中）。
- **手动添加与编辑**：支持自定义课程名称、教师、地点、时段与周次，临时调课或新增课程也能随时录入。

### 3. 多课表管理与迁移
- **多课表独立管理**：不同学期或不同来源的课表分开保存，切换互不干扰。
- **二维码与分享串**：支持通过二维码扫描、相册选图或分享文本快速导入与导出课表。
- **系统日历导出**：可将已排课程一键导出至系统日历（自动跳过时间待定安排，重复导出智能更新）。

### 4. 提醒、桌面小组件与外观
- **上课提醒**：按个人习惯设置课前提醒，避免错过课程。
- **桌面小组件**：无需打开 App，在系统桌面即可直览下一节课与当天安排。
- **外观与交互**：提供暖白 / 淡紫主题，支持浅色、深色及跟随系统切换；iOS 26 起采用原生 `UITabBar` Liquid Glass 悬浮底栏，其余平台提供磨砂底栏。

### 5. 本地优先与隐私保护
- **离线可用**：所有已保存的课表数据存储在本地 SQLite 数据库中，断网环境下依然可随时查看（学校临时调课请以学校最新通知为准）。
- **本机安全存储**：学校账号密码与 DeepSeek API Key 仅保存于本机安全存储中，界面中始终以脱敏形式展示。

## 技术栈与目录结构

- **框架与语言**：Flutter (`>=3.35.7`)、Dart (`>=3.9.0`)
- **核心依赖**：`sqflite`（本地 SQLite 存储）、`scoped_model`（状态管理）、`mobile_scanner`（扫码）、`qr_flutter` / `zxing2`（二维码生成与解析）、`device_calendar`（系统日历同步）、`shared_preferences`、`image_picker`、`url_launcher`

```text
sanqian-class/
├── lib/            # 核心业务代码（Pages / Models / Components / Utils / core / l10n）
├── android/        # Android 工程配置与原生实现
├── ios/            # iOS 工程配置、原生导航与小组件实现
├── ohos/           # HarmonyOS / OHOS 工程目录
├── packages/       # 本地覆盖依赖（如 mobile_scanner）
├── res/            # 应用图标、启动页媒体与内置课表数据
├── img/            # README 展示图片
└── test/           # 单元测试与 Widget 测试
```

## 本地开发与运行

### 环境要求
- Flutter `>= 3.35.7`
- Dart `>= 3.9.0`
- Android Studio / Xcode（按目标平台配置）

### 常用命令

```sh
# 获取依赖
flutter pub get

# 运行应用（如有包装脚本可使用 tool/flutterw）
flutter run

# 运行测试与静态分析
flutter test
flutter analyze
```

> 更多 iOS 模拟器/真机签名、工具链与构建说明，请参考 [LOCAL_DEVELOPMENT.md](./LOCAL_DEVELOPMENT.md) 与 [DEVICE_INSTALL.md](./DEVICE_INSTALL.md)。

## 平台支持

- **Android**
- **iOS**

## 开源协议

本项目基于 [Apache License 2.0](./LICENSE) 开源（基于上游 Apache-2.0 开源项目修改，保留原许可证与来源署名）。
