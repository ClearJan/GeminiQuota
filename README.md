<div align="center">

# GeminiQuota

**轻量级原生 macOS 多账号 Gemini 额度监控工具**

`macOS 14.0+` · `Apple Silicon (arm64)` · `Swift 原生零依赖` · `安装包 ~1.7 MB` · `MIT License`

[**功能特性**](#核心特性) · [**安装与使用**](#安装与使用) · [**从源码编译**](#从源码编译) · [**隐私与安全**](#隐私与安全)

</div>

---

**GeminiQuota** 是一款专为 macOS 设计的原生桌面效率工具，用于实时追踪多个 Google 账号的 Gemini **5 小时滚动额度**与 **周额度**。它原生集成 **macOS 系统桌面小组件（小 / 中 / 大三种尺寸）**、**顶部菜单栏弹窗** 与 **主窗口全景面板**，让你在多账号切换与额度管理时一目了然。

## 核心特性

| 界面形态 | 核心能力 | 适用场景 |
| :--- | :--- | :--- |
| **原生桌面小组件（WidgetKit）** | 支持 macOS 桌面 **小 / 中 / 大** 三种尺寸独立排版优化，通过系统「编辑小组件」自由添加 | 桌面常驻一眼看清主力号与备用号余量 |
| **顶部菜单栏弹窗** | 菜单栏常驻当前主力号剩余百分比，点击下拉查看全部账号双进度条并一键切换主力号 | 写代码、写文档时随手查看与切号 |
| **主窗口全景面板** | 顶部 KPI 概览 + 账号卡片网格，支持搜索、分组（主力组 / 备用组 / Ultra）、排序与智能切号推荐 | 批量管理多账号（新增 / 替换 / 删除 / 编辑 / 重新验证） |

### 桌面小组件三尺寸独立优化
- **小号（Small）**：聚焦当前主力账号，紧凑展示 5h 与周额度双圆环及重置倒计时。
- **中号（Medium）**：经典横排 4 环卡片（主力号 5h / 周 + 最佳备用号 5h / 周；仅登录单账号时左侧自动展示 Mac 电池电量）。
- **大号（Large）**：上方展示主力 + 备用 4 环概览，下方列出其余账号池的双进度条一览，一屏可总览多达 8 个账号。

### 账号管理与稳定性设计
- **自由增删改与替换**：不限账号数量，随时新增、编辑备注/分组、单号重新登录验证或一键删除。
- **独立会话隔离**：每个账号绑定独立的 `WKWebsiteDataStore(forIdentifier:)` 沙盒容器，互不串号、无需频繁退出重登。
- **防风控错峰轮询**：后台采用串行错峰刷新策略（每次请求间隔 3–5.5 秒随机抖动），避免并发高频请求触发限制。
- **极致轻量原生**：纯系统框架编写，无 Electron、无 Node.js、无任何第三方依赖，常驻内存低，编译无需完整 Xcode。

## 安装与使用

### 1. 下载与安装
1. 点击本仓库右侧 **Releases** 下载最新的 `GeminiQuota-1.0.0-arm64.dmg`。
2. 双击打开 DMG，将 **GeminiQuota.app** 拖入「应用程序（Applications）」文件夹。
3. 首次启动如果遇到 macOS Gatekeeper 提示「无法验证开发者」或「已损坏」，在终端执行一次放行命令即可：

```bash
xattr -cr /Applications/GeminiQuota.app
```

### 2. 添加你的 Gemini 账号
1. 打开 `/Applications/GeminiQuota.app`，点击 **「添加账号」**。
2. 在独立隔离的登录窗口中登录你的 Google 账号，应用会自动同步该账号的 5 小时与周额度。
3. 可重复添加任意数量账号，并为每个账号设置标签、分组与主力状态。

### 3. 添加原生 macOS 桌面小组件
> **提示**：macOS 只有在应用位于 `/Applications` 且至少启动过一次后，系统小组件库才会扫描并注册内置的 WidgetKit 扩展。

1. 确保已打开过 `/Applications/GeminiQuota.app`。
2. 在 Mac 桌面空白处 **右键 →「编辑小组件…」**。
3. 搜索 **GeminiQuota**，选择 **小 / 中 / 大** 任意尺寸拖放到桌面即可。

## 从源码编译

仅需 **macOS 14.0+**（Sonoma / Sequoia 及以上）与 **Xcode Command Line Tools**（`xcode-select --install`），**无需安装完整 Xcode**。

```bash
# 克隆本仓库后进入项目目录
cd GeminiQuota
chmod +x build_app.sh

# 编译本地 GeminiQuota.app（含原生 WidgetKit 小组件扩展与矢量应用图标）
./build_app.sh

# 编译并打包可分发的 DMG 安装包（输出到 dist/）
./build_app.sh --dmg
```

## 项目结构

```text
GeminiQuota/
├── Assets/                     # 应用图标资源（AppIcon.icns）
├── Sources/
│   ├── GeminiQuota/            # 主应用源码（Models / Services / Views）
│   ├── Shared/                 # 主应用与 WidgetKit 共享的数据快照模型
│   └── Widget/                 # 原生 macOS WidgetKit 桌面小组件扩展与权限配置
├── scripts/
│   └── generate_icon.swift     # 纯 Swift 矢量图标生成脚本
├── .github/workflows/
│   └── release.yml             # 推送 v* 标签自动构建并发布 DMG Release
├── Package.swift
├── build_app.sh                # 一键编译、签名与 DMG 打包脚本
└── LICENSE
```

## 隐私与安全

- **100% 本地运行**：无任何第三方服务器、无遥测、无埋点，所有网络请求仅直连 Google 官方域名。
- **零侵入系统凭证**：不读取 Chrome / Safari 的浏览器 Cookie，不访问 macOS 系统钥匙串。
- **完全开源透明**：所有代码均在本仓库公开，可自行审查或本地编译使用。

## 开源协议

本项目基于 [MIT License](LICENSE) 开源，欢迎提交 Issue 与 Pull Request。
