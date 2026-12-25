#!/bin/bash
# 게임을 고친 다음 실행하면 web/ 의 게임 파일을 새로 만든다. (Godot 4.7.2 와 웹 내보내기 템플릿 필요)
set -euo pipefail
cd "$(dirname "$0")"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
rm -rf build && mkdir build && touch build/.gdignore
"$GODOT" --headless --path . --export-release Web build/doggy.html
cp build/doggy.js build/doggy.audio.worklet.js build/doggy.audio.position.worklet.js web/
# 휴대폰에서도 빨리 열리도록 큰 파일은 압축해 두고 web/index.html 이 풀어서 쓴다
for f in wasm pck; do gzip -9nc "build/doggy.$f" > "web/doggy.$f.bin"; done
rm -rf build
ls -lh web
