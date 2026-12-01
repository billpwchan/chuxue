#!/bin/zsh
# Films the README demo offscreen: the real app on a staged desktop, stepped at 60 fps.
#   ./scripts/film.sh [out-dir]     -> film.mp4 (2560×1600 master), hero.webp, still_splat.png
# Needs ffmpeg, imagemagick and img2webp (brew install ffmpeg imagemagick webp).
# Wallpaper: photo by Rubaitul Azad on Unsplash (FFZ7-omOr18, Unsplash License).
set -euo pipefail
cd "${0:A:h}/.."
OUT=${1:-build/film}
mkdir -p "$OUT"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Chuxue"

if [[ ! -f $OUT/wallpaper.png ]]; then
  curl -fsSL -o "$OUT/photo.jpg" "https://unsplash.com/photos/FFZ7-omOr18/download?force=true"
  magick "$OUT/photo.jpg" -gravity center -crop 5402x3376+0+0 +repage -resize 2880x1800 "$OUT/wallpaper.png"
fi

swiftc -O scripts/dev/windows.swift -o build/film-windows
build/film-windows "$OUT"

CHUXUE_FILM="$OUT" CHUXUE_FILM_WARM=30 "$BIN" -snowing YES -amount 0.5 -wind 0.12 -windowSnow YES \
  -snowmen YES -lights YES -music NO

FR=$(mktemp -d)
ffmpeg -v error -y -i "$OUT/film.mp4" -t 17.6 -vf "fps=25,scale=1120:-1:flags=lanczos" "$FR/%04d.png"
(cd "$FR" && img2webp -loop 0 -lossy -q 62 -m 6 -d 40 *.png -o "${OUT:A}/hero.webp")
rm -rf "$FR"
ls -lh "$OUT"/film.mp4 "$OUT"/hero.webp
