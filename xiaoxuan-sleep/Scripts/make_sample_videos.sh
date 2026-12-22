#!/usr/bin/env bash
# 生成用于开发 / 体验的模拟整夜录像：3 段 4 小时 MP4（1 fps，320×180，H.264）。
#
# 模拟场景（12 小时，20:00 → 次日 08:00）：
#   - 20:00–21:30 小萱（橙色）活跃，之后安静
#   - 21:30–次日 07:10 小萱基本不动（应被识别为安静候选段）
#   - 次日 07:10–08:00 小萱醒来活跃
#   - 陪睡的大人（蓝色）每 10 分钟动一次，用来检验安静候选段能否忽略短暂动作
# 只用于测试活动时间轴与回放，不包含任何真实画面。
#
# 用法：Scripts/make_sample_videos.sh [输出目录]（默认 build/sample-recordings）
# 依赖：ffmpeg（仅生成样例时需要，应用本身不依赖 ffmpeg）。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/build/sample-recordings}"

if ! command -v ffmpeg >/dev/null 2>&1; then
    echo "需要先安装 ffmpeg 才能生成模拟录像" >&2
    exit 1
fi

mkdir -p "$OUT"

BASE="color=c=0x14172B:s=320x180:r=1"
SCENE="drawbox=x=38:y=88:w=244:h=64:color=0x343A5C@1.0:t=fill"
SCENE="$SCENE,drawbox=x=52:y=94:w=44:h=22:color=0x9BA3CC@1.0:t=fill"
SCENE="$SCENE,drawbox=x=98:y=96:w=168:h=50:color=0x545B8E@1.0:t=fill"
ADULT_X="215+if(lt(mod(t,600),40),14*sin(t*1.1),0)"
ADULT_Y="102+if(lt(mod(t,600),40),3*sin(t*1.4),0)"

generate_clip() {
    local name="$1" duration="$2" xuan_x="$3" xuan_y="$4"
    echo "生成 ${name}（${duration}s）…"
    # 注意：drawbox 的 t 参数表示线条粗细而不是时间，所以活动用 overlay 的 x/y 表达式实现。
    ffmpeg -loglevel error -y \
        -f lavfi -i "$BASE:d=$duration" \
        -f lavfi -i "color=c=0x9AD0FF:s=44x24:r=1:d=$duration" \
        -f lavfi -i "color=c=0xFFC98A:s=28x18:r=1:d=$duration" \
        -filter_complex "[0:v]$SCENE[scene];[scene][1:v]overlay=x='$ADULT_X':y='$ADULT_Y':eval=frame[tmp];[tmp][2:v]overlay=x='$xuan_x':y='$xuan_y':eval=frame,format=yuv420p[out]" \
        -map "[out]" \
        -c:v libx264 -preset ultrafast -crf 28 -r 1 -g 30 -movflags +faststart \
        -metadata creation_time="2026-01-01T00:00:00Z" \
        "$OUT/$name"
}

# 20:00–24:00：21:30（5400 秒）后安静
generate_clip "20261221_200000_235959.mp4" 14400 \
    "if(lt(t,5400),150+38*sin(t*1.4),150+2.5*sin(t*0.4))" \
    "if(lt(t,5400),106+5*sin(t*2.1),106+1.2*sin(t*0.5))"

# 00:00–04:00：整段安静
generate_clip "20261222_000000_035959.mp4" 14400 \
    "150+2.5*sin(t*0.4)" \
    "106+1.2*sin(t*0.5)"

# 04:00–08:00：07:10（11400 秒）后醒来活跃
generate_clip "20261222_040000_075959.mp4" 14400 \
    "if(lt(t,11400),150+2.5*sin(t*0.4),150+38*sin(t*1.4))" \
    "if(lt(t,11400),106+1.2*sin(t*0.5),106+5*sin(t*2.1))"

echo ""
ls -lh "$OUT"
echo "模拟录像已生成在：$OUT"
