# MKVTool

MKVTool 是一个面向 MKV（Matroska）文件的字幕查看、编辑、转换与无损混流工具，同时提供桌面图形界面和独立命令行程序。

## 项目介绍

项目的核心目标是在不重新编码视频和音频的前提下处理 MKV 字幕。程序可以读取文件中的视频、音频、字幕和附件流，在内存中修改文本字幕，再把修改结果重新封装为 MKV。

主要功能包括：

- 查看 MKV 中的视频、音频、字幕和字体附件等流信息；
- 读取和编辑 SRT、ASS/SSA 等文本字幕；
- 在 SRT 与 ASS 之间转换，并设置 ASS 字体和字号；
- 调整字幕时间，使整条字幕提前或延后；
- 将一条或多条字幕转换后插入输出文件；
- 设置字幕语言、标题、默认轨和强制显示标记；
- 添加字体附件，并可根据字幕文字对子集化字体；
- 保留未修改的视频、音频、字幕、附件和章节，不对音视频重新编码；
- 支持本地文件选择和拖放；
- 提供 Tauri 桌面应用及不依赖 GTK/WebKit 运行时的 `mkv-cli`。

媒体探测、字幕读取和混流都通过统一的 `FfmpegService` 接口调用。当前最终混流实现按以下顺序自动选择：

1. [MKVToolNix `mkvmerge`](https://mkvtoolnix.download/downloads.html)：优先使用，生成的 Matroska/ASS 对 VLC 等播放器兼容性最好；
2. FFmpeg sidecar：当 `mkvmerge` 不可用且程序旁存在 FFmpeg 可执行文件时使用；
3. FFmpeg FFI：前两种实现都不可用时，使用进程内静态链接的 FFmpeg。

要使用 `mkvmerge` 混流，可将 `mkvmerge`（Windows 为 `mkvmerge.exe`）放在应用程序同目录，或者安装 MKVToolNix 并将其加入 `PATH`。没有安装 MKVToolNix 不影响程序启动，程序会自动回退到其他实现。

命令行示例：

```bash
cargo run \
  --manifest-path src-tauri/Cargo.toml \
  --bin mkv-cli \
  --no-default-features \
  -- subtitle \
  -s 2 \
  --font-size 16 \
  --default-index 2 \
  -a ./font.ttf \
  --no-subset \
  -o ./output.mkv \
  ./input.mkv
```

使用 `-vv` 可以显示 FFmpeg 的详细日志；未指定时会关闭 FFmpeg 的常规日志输出。CLI 的日志和诊断信息写入标准错误流，便于将正常结果通过标准输出重定向给其他程序。

## 技术框架

项目由 Vue 前端、Tauri 桌面容器和 Rust 媒体处理核心组成。

| 层级 | 技术 | 用途 |
| --- | --- | --- |
| 桌面容器 | Tauri 2 | 窗口、文件选择、拖放、打包及前后端调用 |
| 前端 | Vue 3 | 文件与流信息展示、字幕编辑和交互界面 |
| 前端构建 | Vite 8 | 开发服务器和生产资源构建 |
| 后端 | Rust 2021 | CLI、媒体模型、字幕转换、混流和错误处理 |
| FFmpeg FFI | `ffmpeg-next` 8.1 | 媒体探测、字幕解码及进程内 Matroska 处理 |
| MKVToolNix | `mkvmerge` | 优先使用的 Matroska 最终封装实现 |
| 字体处理 | `allsorts` | 字体名称读取和字体子集化 |
| 压缩处理 | `flate2` | 解压 Matroska Content Encoding 中的 zlib 媒体包 |
| 序列化 | Serde / `serde_json` | 前后端数据和 `mkvmerge` JSON 探测结果 |

后端提供两个可执行程序：

- `mkv`：启用 `gui` feature 的 Tauri 桌面应用；
- `mkv-cli`：使用 `--no-default-features` 构建的独立命令行程序。

关键目录如下：

```text
.
├── src/                           Vue 前端源码
├── public/                        前端静态资源
├── src-tauri/
│   ├── src/lib.rs                 媒体、字幕和混流核心逻辑
│   ├── src/main.rs                Tauri GUI 入口
│   ├── src/cli.rs                 独立 CLI 入口
│   ├── build.rs                   构建信息、sidecar 和 Windows 资源处理
│   ├── Cargo.toml                 Rust crate、feature 与二进制定义
│   ├── tauri.conf.json            Tauri 窗口和打包配置
│   ├── binaries/                  按 target 命名的 FFmpeg sidecar
│   └── ffmpeg/                    精简 FFmpeg 的构建脚本与 Dockerfile
├── .github/workflows/release.yml  多平台测试、打包和发布流程
├── package.json                   Vue/Vite/Tauri 前端依赖与脚本
└── vite.config.js                 Vite 开发服务器配置
```

FFmpeg 相关逻辑被抽象为 `FfmpegService`，以避免 GUI、CLI 和媒体实现相互耦合。字幕编辑内容默认保留在内存中；只有调用 `mkvmerge` 时，才会在系统临时目录创建用于外部命令输入的字幕或字体文件，完成后自动清理。

构建脚本会把包版本、Git commit 短哈希和 Rust 编译器版本写入程序。Git 信息是构建必需项，因此源码必须位于有效的 Git 工作区中，并且构建环境需要能够执行 `git`。

## 构建流程

### 1. 准备基础环境

需要安装：

- Git；
- Rust stable 和 Cargo；
- Node.js LTS 与 npm；
- FFmpeg 8.1 的静态库及头文件；
- 构建 Tauri GUI 时所需的平台依赖；
- 可选：MKVToolNix，用于运行时通过 `mkvmerge` 完成最终混流；
- 可选：Docker Buildx，用于通过仓库脚本构建 Linux 精简版 FFmpeg。

首先安装前端依赖：

```bash
npm install
```

Rust 构建需要通过 `FFMPEG_DIR` 环境变量 找到 FFmpeg。该目录应至少包含：

```text
FFMPEG_DIR/
├── include/
├── lib/
└── bin/
    ├── ffmpeg
    └── ffprobe
```

Windows 下可执行文件扩展名为 `.exe`。

### 2. 构建 FFmpeg

Linux 推荐使用仓库提供的脚本：

```bash
sh src-tauri/ffmpeg/build-linux.sh x86_64-unknown-linux-gnu
```

脚本会使用 `src-tauri/ffmpeg/Dockerfile.linux` 构建精简版 FFmpeg，默认输出到项目根目录的 `ffmpeg-Linux`，并将 sidecar 复制为：

```text
src-tauri/binaries/ffm-x86_64-unknown-linux-gnu
src-tauri/binaries/ffp-x86_64-unknown-linux-gnu
```

也可以指定已有输出目录：

```bash
FFMPEG_DIR=/absolute/path/to/ffmpeg \
sh src-tauri/ffmpeg/build-linux.sh x86_64-unknown-linux-gnu
```

若 `FFMPEG_DIR` 已包含编译结果，可跳过 Docker 构建，只准备 sidecar：

```bash
SKIP_DOCKER_BUILD=1 \
FFMPEG_DIR=/absolute/path/to/ffmpeg \
sh src-tauri/ffmpeg/build-linux.sh x86_64-unknown-linux-gnu
```

脚本支持的 Linux target：

- `x86_64-unknown-linux-gnu`
- `x86_64-unknown-linux-musl`
- `aarch64-unknown-linux-gnu`

Windows 和 macOS 的完整 FFmpeg 配置可参考 [.github/workflows/release.yml](.github/workflows/release.yml)。Windows CI 使用 vcpkg 构建 MSVC 静态库及 `ffmpeg.exe`/`ffprobe.exe`；macOS CI 从 FFmpeg `release/8.1` 源码构建静态库。

也可以在安装了 Docker Buildx 的 Linux 主机上交叉构建 Windows MSVC 版本：

```bash
sh src-tauri/ffmpeg/build-windows.sh
```

脚本通过 Clang 的 CL 驱动模式（`clang --driver-mode=cl`）、`lld-link`、`llvm-ar` 和 xwin 提供的 Microsoft CRT/Windows SDK 构建 `x86_64-pc-windows-msvc` COFF 库。默认输出目录是 `ffmpeg-Windows`，也可以显式指定：

```bash
FFMPEG_DIR="$PWD/ffmpeg-Windows" \
FFMPEG_REF=n8.1.2 \
sh src-tauri/ffmpeg/build-windows.sh
```

输出包含供 Rust 静态链接 FFmpeg 组件的 `lib/avcodec.lib`、`lib/avformat.lib`、`lib/avfilter.lib`、`lib/avutil.lib`，以及不依赖 FFmpeg DLL 的 `bin/ffmpeg.exe` 和 `bin/ffprobe.exe`。FFmpeg 使用 `/MD` CRT，与 Rust MSVC target 的默认 CRT 一致，避免 `LIBCMT`/`MSVCRT` 冲突；这里的“静态”指 FFmpeg 组件静态链接，Windows 系统 UCRT 仍按平台约定动态使用。

Windows Docker Desktop 使用 Linux 容器时，也可直接在 PowerShell 构建，并运行字幕转换及 Matroska 封装、提取测试：

```powershell
docker buildx build --platform=linux/amd64 --progress=plain --file src-tauri/ffmpeg/Dockerfile.windows --output=type=local,dest=ffmpeg-Windows src-tauri/ffmpeg
pwsh -File src-tauri/ffmpeg/test-windows.ps1 -FfmpegDir ./ffmpeg-Windows
```

### 3. 启动 GUI 开发环境

Linux 上先安装 Tauri 2 的 WebKit/GTK 依赖。Ubuntu 可使用：

```bash
sudo apt update
sudo apt install -y \
  libwebkit2gtk-4.1-dev \
  libappindicator3-dev \
  librsvg2-dev \
  patchelf \
  xdg-utils
```

然后设置 FFmpeg 路径并启动 Tauri：

```bash
FFMPEG_DIR="$PWD/ffmpeg-Linux" npm run tauri -- dev
```

仅启动前端 Vite 开发服务器：

```bash
npm run dev
```

Vite 固定监听 `127.0.0.1:1420`；端口已被占用时会直接失败。

### 4. 构建 GUI 安装包

```bash
FFMPEG_DIR="$PWD/ffmpeg-Linux" npm run tauri -- build --features gui
```

Tauri 会先执行 `npm run build`，再编译 Rust 后端并根据当前平台生成安装包。产物通常位于：

```text
src-tauri/target/release/
src-tauri/target/release/bundle/
```

### 5. 构建独立 CLI

CLI 不启用默认的 `gui` feature，因此不需要运行时 GTK/WebKit：

```bash
FFMPEG_DIR="$PWD/ffmpeg-Linux" \
cargo build \
  --manifest-path src-tauri/Cargo.toml \
  --release \
  --no-default-features \
  --bin mkv-cli
```

产物位于：

```text
src-tauri/target/release/mkv-cli
```

Windows 对应为 `mkv-cli.exe`。未启用 `gui` feature 的 Windows CLI 会在 `build.rs` 中嵌入应用图标和版本信息；GUI 构建由 Tauri 自己处理资源，不重复执行该逻辑。

构建静态 musl CLI：

```bash
rustup target add x86_64-unknown-linux-musl

FFMPEG_DIR=/absolute/path/to/musl-ffmpeg \
cargo build \
  --manifest-path src-tauri/Cargo.toml \
  --release \
  --no-default-features \
  --target x86_64-unknown-linux-musl \
  --bin mkv-cli
```

musl 使用的 FFmpeg 静态库也必须为 `x86_64-unknown-linux-musl` 构建，不能使用 glibc 版本。

### 6. 运行测试

执行全部 Rust 测试：

```bash
FFMPEG_DIR="$PWD/ffmpeg-Linux" \
cargo test \
  --manifest-path src-tauri/Cargo.toml \
  --no-default-features \
  --lib \
  -- --nocapture
```

部分端到端测试会下载媒体、字体和 FFmpeg 测试资源，并缓存到 Cargo target 目录。若系统存在 `mkvmerge`，还会执行 MKVToolNix 混流测试；未安装时该项自动跳过。

只检查 CLI 是否能够编译：

```bash
FFMPEG_DIR="$PWD/ffmpeg-Linux" \
cargo check \
  --manifest-path src-tauri/Cargo.toml \
  --no-default-features \
  --bin mkv-cli
```

前端生产构建：

```bash
npm run build
```

### 7. CI 与发布

向 `master` 分支推送后，[release 工作流](.github/workflows/release.yml) 会执行：

1. 构建或恢复 FFmpeg 静态库与 sidecar 缓存；
2. 执行 Rust 测试；
3. 构建 Linux、Windows 和 macOS GUI；
4. 构建各平台 CLI；
5. 额外构建 Linux x86-64 musl CLI；
6. 生成便携 ZIP 和平台安装包；
7. 使用日期创建发布标签并上传所有产物。

macOS 安装包当前未签名。系统提示应用已损坏时，需要在确认产物来源可信后移除隔离属性：

```bash
sudo xattr -rd com.apple.quarantine /Applications/mkv.app
```
