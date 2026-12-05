# 从 Windows 打包并安装 LUT Studio 到 iPhone（零基础保姆级教程）

因为你的电脑是 **Windows**，无法直接运行苹果的 Xcode，本工程已经为你配置好了 **GitHub Actions 免费云端 macOS 自动编译脚本**（`.github/workflows/build-ios.yml`）。你只需要把代码传到 GitHub，等 3 分钟就能直接下载 `.ipa` 安装包。

---

## 第一步：把代码上传到 GitHub 并生成 `.ipa`

1. **注册并登录 GitHub**：打开 [github.com](https://github.com) 注册/登录账号。
2. **新建一个公开仓库（Public）**：
   - 点击右上角 `+` → `New repository`
   - Repository name 填 `lut-studio-ios`
   - 选择 **Public**（公开仓库使用 GitHub Actions 的 macOS 编译**完全免费且不限时长**）
   - 点击 `Create repository`。
3. **上传本文件夹代码**：
   - **方法 A（推荐，免命令行）**：下载安装 [GitHub Desktop](https://desktop.github.com/)，登录账号后把 `d:\工作区\lumix` 文件夹添加进去，点击 `Publish repository`。
   - **方法 B（PowerShell 命令行）**：在 `d:\工作区\lumix` 目录打开 PowerShell，依次执行（把 `你的用户名` 换成你的 GitHub 用户名）：
     ```powershell
     git init
     git add .
     git commit -m "Initial LUT Studio iOS"
     git branch -M main
     git remote add origin https://github.com/你的用户名/lut-studio-ios.git
     git push -u origin main
     ```
4. **下载编译好的 `.ipa`**：
   - 推送后打开你的 GitHub 仓库页面，点击顶部的 **Actions** 标签。
   - 点进正在运行的 **Build iOS IPA** 任务，等待大约 2–4 分钟变成绿色对勾 ✅。
   - 页面拉到最底部的 **Artifacts** 区域，点击 **`LUTStudio-ipa`** 下载压缩包，解压后里面就是 **`LUTStudio.ipa`**。

---

## 第二步：把 `LUTStudio.ipa` 装进你的 iPhone（iOS 18.7）

因为未上架 App Store，自制 `.ipa` 需要用免费侧载工具安装（使用普通免费 Apple ID 签名，每 7 天需要续签一次，数据不会丢失）。

### 推荐方式：SideStore（装好后可在手机上直接 Wi-Fi 自动续签，不用每次连电脑）
1. 在 Windows 上安装 **iTunes（苹果官网传统版，非微软商店版）** 和 **AltServer / SideStore 指引工具**（详见 [sidestore.io](https://sidestore.io) 官方文档）。
2. 用数据线连接 iPhone，首次把 SideStore 装进手机。
3. 在 iPhone 上打开 **设置 → 隐私与安全性 → 开发者模式** 并开启（按提示重启一次手机）。
4. 在 iPhone 上打开 **设置 → 通用 → VPN 与设备管理**，点击你的 Apple ID 信任证书。
5. 把下载好的 `LUTStudio.ipa` 发到手机的「文件」App，用 **SideStore** 打开它即可安装。

### 备选方式：爱思助手 / Sideloadly（Windows 插线一键签名）
1. 在 Windows 下载 **Sideloadly** 或 **爱思助手**，用数据线连接 iPhone。
2. 拖入 `LUTStudio.ipa`，输入你的 Apple ID（建议用备用 Apple ID）点击开始签名安装。
3. 安装后同样在手机「设置 → 隐私与安全性 → 开发者模式」开启，并在「VPN 与设备管理」里信任证书即可打开使用。

---

## 第三步：日常使用小技巧

- **导入自己的 `.cube` / `.vlt` / `.zip`**：
  - 在微信或「文件」App 里点击任意 `.cube`、`.vlt` 或包含 LUT 的 `.zip` 压缩包，选择「用其他应用打开 → **LUT Studio**」，就会自动解压并入库。
  - 也可以在 App 的「本地库」右上角点击 `+` 批量选取多个文件导入。
- **双层 LUT 调色（拍 V-Log 必看）**：
  - 在「调色」页，**底层 LUT** 选内置的 `V-Log → Rec.709 标准还原`，**风格 LUT** 选你喜欢的电影/胶片 LUT，两个滑块分别调节强度。
- **添加自定义在线 LUT 源**：
  - 如果松影或社区官方接口以后有变动，你可以在 GitHub 上放一个 `luts.json` 文件，在「发现 → 自定义源」里填入它的 Raw 链接，就能长期稳定同步你的私人 LUT 库。
