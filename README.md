# ScanMaster

一个用 SwiftUI 从零实现的文档扫描工具 iOS 源码工程。所有核心能力均使用 Apple 原生框架，纯本地处理，**无账号、无订阅、无会员限制、不上传任何数据**。

## 功能

- **相机扫描**：调用 `VNDocumentCameraViewController`，自动检测文档边缘并做透视校正，支持多页连拍。
- **相册导入**：`PHPickerViewController` 批量选择图片。
- **裁切校正**：Vision 自动边缘检测 + 四角可拖拽的手动透视裁切。
- **图像增强**：自动文档增强、灰度、黑白文档、锐化。
- **OCR 文字识别**：`VNRecognizeTextRequest`，支持简体中文 / 英文 / 中英混合，结果可编辑、复制、系统分享，并回写到页面。
- **导出 PDF**：多页图片按顺序合成为 A4 PDF。
- **身份证模式**：正反面按真实尺寸合成到一张 A4 并导出；默认开启自动裁切（按 85.6mm × 54mm 比例检测四角并透视校正）与自动旋转摆正（支持横拍/竖拍/倒置，用本地 OCR 判定正向），可一键重新处理，检测失败时自动保留原图，也可点图片右下角按钮手动旋转。支持两种排版：标准单人一页正反各一张，或双人一页两列（左列第 1 人、右列第 2 人，各上人像下国徽，共四张）。
- **本地存储**：图片与元数据保存在 App 的 Documents 目录，支持文档重命名、页面排序与删除。

## 目录结构

```
ScanMaster/
├── ScanMaster.xcodeproj/
│   └── project.pbxproj
└── ScanMaster/
    ├── ScanMasterApp.swift          # App 入口
    ├── ContentView.swift
    ├── Info.plist
    ├── Models/
    │   ├── ScanPage.swift
    │   └── ScannedDocument.swift
    ├── Services/
    │   ├── DocumentStore.swift      # 文件持久化
    │   ├── ImageProcessor.swift     # 边缘检测 / 透视校正 / 滤镜
    │   ├── OCRService.swift         # Vision OCR
    │   └── PDFExporter.swift        # PDF 生成 + 系统分享包装
    ├── Views/
    │   ├── DocumentListView.swift   # 列表 + 文档详情
    │   ├── DocumentCameraView.swift # 系统文档扫描器包装
    │   ├── PhotoPickerView.swift    # 相册选择包装
    │   ├── CropView.swift           # 四角裁切
    │   ├── PageEditView.swift       # 页面编辑
    │   ├── OCRResultView.swift
    │   └── IDCardView.swift
    ├── Utilities/
    │   └── Extensions.swift
    └── Assets.xcassets/
```

## 编译与运行

1. 在 Mac 上用 **Xcode 15 或更高版本**打开 `ScanMaster.xcodeproj`。
2. 选中 target `ScanMaster` → **Signing & Capabilities** → 选择你自己的 Apple ID / Team（Personal Team 免费即可）。
3. 将 **Deployment Target** 按需调整（工程默认 iOS 16.0）。
4. 连接 iPhone，选择真机设备后按 `Cmd + R` 运行。

> 签名与安装细节由你自己的 Apple 开发者账号决定；个人免费签名有 7 天有效期限制，需定期重签。

## 构建 IPA

IPA 必须在 macOS + Xcode 下编译生成，Windows / Linux 无法产出真正的 IPA。工程已内置两条构建路径：

### 方式 A：本地 Mac 一键构建

```bash
cd ScanMaster
bash build_ipa.sh
```

产物在 `build/ipa/ScanMaster.ipa`。脚本做了三件事：archive（不签名）→ 按 `ExportOptions.plist` 以 ad-hoc 方式导出 → 列出 IPA。若你已登录开发者证书，也可以直接在 Xcode 里 **Product → Archive → Distribute App** 手动导出。

### 方式 B：GitHub Actions 云端构建（无需 Mac）

1. 把整个 `ScanMaster` 目录推到 GitHub 仓库（私有仓库也可）。
2. 仓库 **Actions** 页找到 `Build ScanMaster IPA`，点 **Run workflow**。
3. 跑完后在该次运行的 **Artifacts** 区下载 `ScanMaster-adhoc-ipa`，解压得到 `.ipa`。

工作流用 `macos-14` + Xcode 15.4，免费账号的 macOS runner 分钟数足够跑一次构建。

### ⚠️ 关于 ad-hoc IPA 的安装限制

上述方式导出的 IPA 是 **ad-hoc 签名**，只能装到已登记 UDID 的设备上，普通 iPhone 直接安装会失败。要装到自己的手机，任选其一：

- **最省事**：在 Mac 上用 Xcode 打开工程，登录你的 Apple ID（Personal Team 免费即可），直接 `Cmd + R` 真机运行——不经过 IPA。
- **用第三方工具重签**：把 IPA 拖进 Sideloadly / AltStore / 爱思助手，用你的 Apple ID 重新签名后安装。免费签名 7 天有效，到期需重签。
- **正式分发**：加入 Apple Developer Program（￥688/年），在 Xcode 里用 App Store / Ad Hoc 分发并登记设备，可得到长期有效的 IPA。

> 任何声称能在 Windows 上直接"编译出可安装 IPA"的做法都不成立——IPA 内的 Mach-O 二进制只能由 Apple 工具链在 macOS 上生成。

## 注意事项

- **必须使用真机**：`VNDocumentCameraViewController` 在 iOS 模拟器上不可用，相机会直接失败。相册导入、OCR、PDF 导出在模拟器上可正常工作。
- **中文 OCR**：需要 iOS 13 以上并在首次识别时下载系统语言数据（设备联网自动完成），识别过程完全离线。
- **权限**：`Info.plist` 已声明相机与照片库用途字符串，首次使用时系统会自动弹窗授权。
- **文件共享**：开启了 `UIFileSharingEnabled`，可通过 Finder / iTunes 的「文件共享」导出 App 内的扫描文件。

## 合规说明

本项目是独立编写的功能实现，未使用任何第三方商业扫描应用的界面素材、图标、代码或品牌元素。它不破解、不修改、不分发任何第三方应用，也不绕过任何付费授权机制。请在遵守当地法律法规与 Apple 开发者协议的前提下使用。
