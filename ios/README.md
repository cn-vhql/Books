# 墨读 MoRead — iOS 客户端

`Books`（Go 私有书库服务）的 iOS 原生阅读客户端，界面与交互对标微信读书。

- 语言 / 框架：Swift 5.9 + SwiftUI，iOS 16.0+
- 阅读内核：[Readium Swift Toolkit](https://github.com/readium/swift-toolkit) `3.11.1`（EPUB / PDF）
- 自带 TXT 排版引擎（分页 + 章节识别 + 多编码嗅探）
- 构建：XcodeGen 生成工程，GitHub Actions 在 macOS runner 上云编译

> 仅供个人侧载使用，未做 App Store 上架配置。

## 功能

| 模块 | 说明 |
| --- | --- |
| 登录 | 填服务器地址（内网 IP 直连，允许 http 明文）+ 用户名 / 密码，会话 token 持久化 |
| 书架 | 网格封面墙、标签横滑筛选、搜索、排序、触底分页、继续阅读卡片 |
| 发现 | 今日继续、最近入库、按标签 / 系列 / 格式分组浏览 |
| 阅读 | EPUB / PDF 走 Readium（仿真翻页、平移、滚动），TXT / MD 走自研分页引擎 |
| 划线 | 5 色高亮、笔记、复制；划线内容与想法可随时回看 |
| 书签 | 一键添加、跳转、删除 |
| 进度 | 跨设备同步到 `record_locations`，重进自动回位（EPUB 用 locator，TXT 用章节 + 页码） |
| 离线 | 整本下载到本地后离线阅读，可删除本地文件（进度不丢） |
| 阅读设置 | 背景（日间 / 夜间 / 羊皮纸）、字号、行距、字体、对齐、翻页方式 |

## 目录结构

```text
ios/
├── project.yml                     # XcodeGen 工程定义
├── scripts/build-ipa.sh            # 无签名 ipa 打包脚本
└── MoRead/
    ├── Info.plist
    ├── App/MoReadApp.swift         # @main
    ├── Data/
    │   ├── Models.swift            # 后端 DTO
    │   ├── APIClient.swift         # REST 客户端 + 带进度下载
    │   ├── AppStore.swift          # 全局状态（书籍 / 记录 / 设置）
    │   ├── BookStore.swift         # 本地文件与封面缓存
    │   └── ReadingSettings.swift   # 主题 / 字体 / 颜色
    ├── Design/Components.swift     # 按钮、封面、进度条等原子组件
    ├── Reader/
    │   ├── ReaderView.swift        # 阅读壳（顶/底栏、弹层编排）
    │   ├── ReaderPanels.swift      # 目录 / 设置 / 笔记 / 书签面板
    │   ├── ReaderViewModel.swift   # 阅读状态与进度同步
    │   ├── PublicationReaderView.swift  # Readium 容器
    │   ├── TextBookParser.swift    # TXT 章节解析
    │   └── TextReaderView.swift    # TXT 分页渲染
    └── Views/
        ├── ShelfView.swift         # Root / Tab / 书架 / 发现 / 笔记 / 我的
        └── LoginView.swift         # 登录 + 书籍详情
```

## 本地构建

需要 macOS + Xcode 16 及以上。

```bash
brew install xcodegen
cd ios
xcodegen generate
open MoRead.xcodeproj
```

选一台真机或模拟器直接 Run。真机首次运行需要在 Xcode 里选自己的开发者 Team
（工程默认 `CODE_SIGNING_ALLOWED=NO`，仅用于云构建无签名 ipa）。

## 云构建（GitHub Actions）

`.github/workflows/ios.yml` 在以下情况触发：

- push / PR 改动 `ios/**` 或该 workflow 文件
- 手动 `workflow_dispatch`（可勾选 `build_ipa`）

产物：

- **MoRead-unsigned-ipa** — 未签名 `MoRead.ipa`，用 AltStore / Sideloadly / TrollStore
  等工具自签安装
- **xcodebuild-log** — 完整编译日志，构建失败时排查用

## 服务端要求

App 依赖 Books 的 HTTP 接口，启动时需开启：

```bash
ENABLE_HTTP_SERVER=true HTTP_PORT=8080 ./books
```

用到的接口：

```text
POST /api/user/login                   登录
GET  /api/library/books                书籍列表（分页 / 搜索 / 标签 / 排序）
GET  /api/library/tags                 标签聚合
GET  /api/library/books/{key}          书籍详情
GET  /api/library/records/notes        划线（按 bookKey 过滤）
GET  /api/library/records/bookmarks    书签（按 bookKey 过滤）
GET  /api/library/records/record_locations   阅读进度
PUT  /api/library/records/record_locations/{key}  保存进度
POST/PUT/DELETE /api/library/records/notes/{key}  划线增删改
POST/DELETE     /api/library/records/bookmarks/{key} 书签增删
GET  /api/library/books/{key}/file     整本下载
GET  /api/library/books/{key}/cover    封面
```

`httpserver/library.go` 里已加上 `updated_at` 列与 `?since=<ms>` 增量同步支持，
供移动端后续做「只拉变更」的离线同步。

## 已知限制

- 只支持 EPUB / PDF / TXT / Markdown，MOBI、AZW3、FB2、CBZ 需要在服务端转换
- 未实现听书（TTS）、书评区、阅读时长排行等社交功能
- 首次打开 EPUB 需要下载整本（封面与资源随包请求），大文件首次翻页略慢
