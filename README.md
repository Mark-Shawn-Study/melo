# Melo

Melo（取 Melody 的前四个字母）是一个基于 Flutter 的多平台聚合在线音乐客户端，把网易云音乐、QQ 音乐、酷狗音乐的搜索、账号、歌单、播放与歌词整合到同一套 Material 3 界面中。

> 本项目仅供学习与技术交流使用，不是任何音乐平台的官方客户端，与网易云音乐、腾讯音乐、酷狗音乐均无关联。请勿将本项目用于商业用途，使用第三方平台接口产生的风险由使用者自行承担。

## 功能

- **聚合搜索**：网易云、QQ 音乐、酷狗三家平台切换，热门搜索、搜索联想与分页结果
- **平台账号**：三家平台的扫码 / 网页登录，凭据仅保存在本机安全存储
- **在线歌单**：通过歌单链接或 ID 导入平台歌单，保存为本地歌单
- **本地音乐库**：收藏、歌单创建与编辑、封面设置、排序与搜索
- **播放器**：后台播放、系统媒体通知、耳机线控、音质切换、边播边存、淡入淡出、播放队列与随机模式
- **歌词**：逐行与逐字歌词、翻译 / 罗马音、时间轴偏移、桌面歌词浮窗
- **发现**：「你的 REM」本地每日推荐、听歌统计、最近播放、今日播客、共享推荐池
- **外观**：Material 3 主题、封面取色、深浅色模式、预测性返回

## 技术栈

| 领域 | 选型 |
| --- | --- |
| 框架 | Flutter 3.47+ / Dart 3.13+ |
| 状态管理 | Riverpod 3 + riverpod_generator |
| 路由 | go_router |
| 音频 | just_audio + audio_service + audio_session |
| 网络 | Dio |
| 数据模型 | Freezed / json_serializable |
| 本地存储 | sqflite、shared_preferences、flutter_secure_storage |
| 平台协议 | crypto、pointycastle、webview_flutter |

## 项目结构

```
lib/
├── app/            # 应用壳、路由、主题、开屏、自动更新
├── core/           # 音频处理器、缓存、网络、数据库、平台通道等基础设施
├── features/
│   ├── accounts/   # 网易云 / QQ / 酷狗平台账号登录
│   ├── auth/       # Melo 账号（自有服务端）
│   ├── discover/   # 发现页、每日推荐、听歌统计、播客
│   ├── history/    # 收听历史与播放事件
│   ├── library/    # 收藏、歌单、在线歌单
│   ├── player/     # 播放控制、队列、音质、歌词
│   ├── search/     # 聚合搜索与平台客户端
│   └── settings/   # 设置、账号、关于、更新
└── shared/         # 跨功能复用的组件与小工具
```

## 快速开始

### 环境要求

- Flutter `>= 3.47.7`
- Dart `>= 3.13.5`
- Android SDK 或 Xcode（按目标平台准备）

### 获取依赖

```bash
flutter pub get
```

### 配置服务端地址

客户端不内置任何服务端地址，需要在构建时注入 `MELO_SERVER_BASE_URL`。

方式一：使用配置文件（推荐）

```bash
cp config.example.json config.json
# 编辑 config.json，把地址改成你自己的 Melo 服务端
flutter run --dart-define-from-file=config.json
```

方式二：直接传入 Dart Define

```bash
flutter run --dart-define=MELO_SERVER_BASE_URL=https://api.example.com
```

`config.json` 已加入 `.gitignore`，请勿提交真实地址。未配置服务端地址时，搜索、播放、歌词等直连平台的功能仍可使用，但 Melo 账号、播客、首页轮播、共享推荐、远程配置与版本更新会返回「未配置服务端地址」的错误。

### 构建

```bash
flutter build apk --release --dart-define-from-file=config.json
flutter build ios --release --dart-define-from-file=config.json
```

> Android 的 release 构建默认沿用 debug 签名（见 `android/app/build.gradle.kts`）。发布前请配置自己的 keystore；iOS 需要在 Xcode 中设置自己的开发团队与 Bundle Identifier。

### 代码生成

仓库已包含生成的 `*.g.dart` 文件；修改 Riverpod / Freezed 相关代码后执行：

```bash
dart run build_runner build --delete-conflicting-outputs
```

## 服务端接口

Melo 的服务端不在本仓库内。若要让账号与内容相关功能完整运行，服务端需要提供以下接口（均已包含 `/api/v1` 前缀）：

| 功能 | 接口 |
| --- | --- |
| 登录 / 注册 | `POST /auth/login`、`POST /auth/register`、`POST /auth/email-code` |
| 令牌与账号 | `POST /auth/refresh`、`POST /auth/logout`、`GET /me`、`PATCH /me` |
| 客户端配置 | `GET /app/config`、`GET /app/latest` |
| 发现内容 | `GET /discover/carousel`、`GET /discover/rem-defaults` |
| 播客 | `GET /podcasts/today`、`GET /podcasts` |
| 共享推荐池 | `GET /recommendations/random`、`GET /recommendations/status`、`POST /recommendations` |

账号相关接口使用 `Authorization: Bearer <accessToken>`。

## 平台账号与合规说明

- 三家平台的搜索、登录、歌单、播放直链与歌词均通过非官方接口实现，接口可能随时变更或失效。
- 播放第三方平台的歌曲需要先登录对应平台账号，且能否播放取决于版权、账号状态与会员权益。
- 平台凭据（Cookie、设备标识、令牌）仅保存在本机安全存储，只用于向对应平台发起请求，不会上传到 Melo 服务端。
- 请遵守各平台的用户协议与版权规定，不要批量抓取、下载、转售或再分发音乐内容。

## 隐私

- 不接入广告、统计分析或崩溃上报 SDK。
- 搜索历史、收藏、歌单、播放记录、听歌统计与设置保存在本机。
- 只有 Melo 账号、播客、共享推荐、远程配置与更新检查会访问你配置的 Melo 服务端。

## 已知限制

- Android 允许明文流量（`usesCleartextTraffic="true"`），原因是个别平台的令牌续期接口只提供 HTTP 入口。若不需要相关功能，可自行收紧网络安全配置。
- Android / iOS 的包名沿用原项目（`com.markshawn.melo`），二次开发时请更换为自己的包名。
- 当前仓库未包含自动化测试；提交前建议执行 `flutter analyze`。
- 第三方接口属于逆向实现，稳定性和合规性均无保证。

## 致谢

感谢所有贡献者与使用者的反馈；界面使用的 Yozai 字体遵循 SIL Open Font License（见 `assets/fonts/OFL.txt`）；项目依赖的开源组件遵循各自的许可证。

## 许可证

本项目采用 [MIT License](LICENSE) 开源。

Copyright (c) 2026 Mark Shawn

你可以自由使用、修改与分发本项目，但需保留版权声明与许可证文本。
