#!/bin/sh
set -eu

# 在 Linux Docker 中交叉构建 Windows x64 FFmpeg。clang-cl 使用 Microsoft CRT/SDK，
# llvm-ar 将原生 COFF 对象归档为 MSVC `.lib`，可供 `x86_64-pc-windows-msvc` 静态链接 FFmpeg。
target=x86_64-pc-windows-msvc
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
src_tauri_dir=$(CDPATH= cd -- "$script_dir/.." && pwd)
workspace_dir=$(CDPATH= cd -- "$src_tauri_dir/.." && pwd)
output_dir=${FFMPEG_DIR:-"$workspace_dir/ffmpeg-Windows"}
ffmpeg_ref=${FFMPEG_REF:-n8.1.2}

case "$output_dir" in
    /*) ;;
    *) output_dir="$(pwd)/$output_dir" ;;
esac

if ! command -v docker >/dev/null 2>&1; then
    echo "错误：未找到 docker，无法构建 Windows FFmpeg。" >&2
    exit 1
fi
if ! docker buildx version >/dev/null 2>&1; then
    echo "错误：Docker Buildx 不可用。" >&2
    exit 1
fi

temporary_output=$(mktemp -d "${TMPDIR:-/tmp}/mkvtool-ffmpeg-windows.XXXXXX")
cleanup() {
    rm -rf "$temporary_output"
}
trap cleanup EXIT HUP INT TERM

docker buildx build \
    --progress=plain \
    --platform=linux/amd64 \
    --build-arg "FFMPEG_REF=$ffmpeg_ref" \
    --file "$script_dir/Dockerfile.windows" \
    --output="type=local,dest=$temporary_output" \
    "$script_dir"

# 先验证临时导出，避免失败构建污染已有的 FFMPEG_DIR。
for file in \
    bin/ffmpeg.exe \
    bin/ffprobe.exe \
    include/libavcodec/avcodec.h \
    lib/avcodec.lib \
    lib/avfilter.lib \
    lib/avformat.lib \
    lib/avutil.lib
do
    if [ ! -s "$temporary_output/$file" ]; then
        echo "错误：Docker 构建缺少产物 $file。" >&2
        exit 1
    fi
done

mkdir -p "$output_dir"
cp -R "$temporary_output/." "$output_dir/"

# Tauri/build.rs 使用按 Rust target 命名的 sidecar。这里只生成 MSVC 版本，不能把该
# UCRT/COFF 构建错误标记为 windows-gnu 版本。
mkdir -p "$src_tauri_dir/binaries"
install -m 755 \
    "$output_dir/bin/ffmpeg.exe" \
    "$src_tauri_dir/binaries/ffm-$target.exe"
install -m 755 \
    "$output_dir/bin/ffprobe.exe" \
    "$src_tauri_dir/binaries/ffp-$target.exe"

echo "Windows FFmpeg 构建完成：$output_dir"
echo "Rust MSVC 构建时请设置：FFMPEG_DIR=$output_dir"
