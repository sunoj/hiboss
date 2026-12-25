#!/usr/bin/env bash
# Assemble the public HiBoss site from an explicit file list.
# The output contains only static files served by the hosting provider.
set -euo pipefail

if [[ $# -ne 1 || $1 != /* || -e $1 ]]; then
  echo "usage: $0 /absolute/new/output-directory" >&2
  exit 2
fi

source_dir=$(cd -- "$(dirname -- "$0")" && pwd)
output_dir=$1

files=(
  index.html 404.html robots.txt sitemap.xml llms.txt 5f45582129ea4e8292119c83d7faa052.txt
  download/index.html changelog/index.html privacy/index.html support/index.html
  docs/self-host/index.html docs/agents/index.html
  docs/index.html docs/cli/index.html docs/panels/index.html docs/security/index.html docs/webhooks/index.html
  mac/index.html zh/mac/index.html
  zh/index.html zh/download/index.html zh/docs/self-host/index.html
  guides/index.html guides/claude-code-notifications/index.html guides/claude-code-from-phone/index.html guides/codex-from-phone/index.html guides/apple-watch/index.html guides/codex-hooks/index.html guides/multiple-agents/index.html guides/claude-code-headless/index.html
  zh/guides/index.html zh/guides/claude-code-notifications/index.html zh/guides/claude-code-from-phone/index.html zh/guides/codex-from-phone/index.html zh/guides/apple-watch/index.html zh/guides/codex-hooks/index.html zh/guides/multiple-agents/index.html zh/guides/claude-code-headless/index.html
  updates/macos/appcast.xml
  assets/site.css assets/island-demo.css assets/island-demo.js assets/promo-video.js
  assets/home.css assets/home.js assets/fonts/schibsted-grotesk.woff2 assets/fonts/OFL.txt
  assets/promo-en.mp4 assets/promo-en.jpg assets/promo-zh.mp4 assets/promo-zh.jpg
  assets/icon.png assets/apple-touch-icon.png assets/og.jpg assets/badge-osa.svg
  assets/shots/watch-detail.jpg assets/shots/watch-options.jpg assets/shots/watch-confirm.jpg assets/shots/watch-detail-zh.jpg assets/shots/watch-options-zh.jpg assets/shots/watch-confirm-zh.jpg
)
for screen in home decision session sessions box allclear panels progress mac-island mac-window \
  home-zh decision-zh session-zh sessions-zh box-zh progress-zh allclear-zh mac-window-zh; do
  files+=("assets/shots/$screen-light.jpg" "assets/shots/$screen-dark.jpg")
done

for file in "${files[@]}"; do
  mkdir -p -- "$output_dir/$(dirname -- "$file")"
  if [[ $file == *.html ]]; then
    python3 "$source_dir/render.py" "$file" > "$output_dir/$file"
  else
    cp -- "$source_dir/$file" "$output_dir/$file"
  fi
done
cp -- "$source_dir/../scripts/install.sh" "$output_dir/install.sh"
echo "$output_dir"
