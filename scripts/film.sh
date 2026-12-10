#!/bin/zsh
# Films the README media offscreen: the real app on a staged desktop, stepped at exactly 60 fps.
#   ./scripts/film.sh [out-dir]  ->  hero.webp, midnight.webp, fling.webp, shaku.webp, scenes/<scene>.jpg, social.png
# Each scene is filmed once into <out-dir>/<name>/film.mp4 (2560×1600); delete one to film it again.
# Every scene is the app's own output, uncut; the hero only cuts from one scene to the next.
# Needs ffmpeg, imagemagick and img2webp (brew install ffmpeg imagemagick webp).
# Wallpaper: photo by Rubaitul Azad on Unsplash (FFZ7-omOr18, Unsplash License), with its moon
# painted out so the festival moon is the only one in the sky.
set -euo pipefail
cd "${0:A:h}/.."
OUT=${1:-build/film}
mkdir -p "$OUT"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Chuxue"

if [[ ! -f $OUT/wallpaper.png ]]; then
  curl -fsSL -o "$OUT/photo.jpg" "https://unsplash.com/photos/FFZ7-omOr18/download?force=true"
  magick "$OUT/photo.jpg" -gravity center -crop 5402x3376+0+0 +repage -resize 2880x1800 "$OUT/sky.png"
  magick "$OUT/sky.png" -crop 100x100+570+385 +repage \
    \( -size 100x100 radial-gradient:white-black -level 0%,36% \) -alpha off -compose CopyOpacity -composite "$OUT/patch.png"
  magick "$OUT/sky.png" "$OUT/patch.png" -geometry +680+385 -compose over -composite "$OUT/wallpaper.png"
fi

if [[ ! -f $OUT/win_notes.png || ! -f $OUT/win_terminal.png ]]; then
  swiftc -O scripts/dev/windows.swift -o build/film-windows
  build/film-windows "$OUT"
fi

# name, scene, seconds, then any CHUXUE_* settings. Everything else is a new user's defaults.
shoot() {
  local name=$1 scene=$2 secs=$3; shift 3
  [[ -f $OUT/$name/film.mp4 ]] && return
  mkdir -p "$OUT/$name"
  for f in wallpaper win_notes win_terminal; do [[ -f $OUT/$name/$f.png ]] || cp "$OUT/$f.png" "$OUT/$name/"; done
  env CHUXUE_FILM="$OUT/$name" CHUXUE_FILM_SECONDS=$secs CHUXUE_FILM_WARM=1 CHUXUE_OWNED=1 "$@" \
    "$BIN" -sceneMode $scene -snowing YES -amount 0.45 -wind 0.12 -windowSnow YES -snowmen YES -lights YES -music NO -sound NO
}
shoot snow snow 10 CHUXUE_FILM_IDLE=1 CHUXUE_FILM_WARM=45
shoot countdown countdown 30 CHUXUE_FILM_NOTES=380,384
shoot lunarNewYear lunarNewYear 24 CHUXUE_LANTERN=1
shoot sakura sakura 18
shoot rain rain 38
shoot fireworks fireworks 44
shoot autumn autumn 18
shoot qixi qixi 52
shoot midAutumn midAutumn 44
# The pointer at work: a snowman set on a window and shaken off; a shell charged by hand.
shoot snow-play snow 0 CHUXUE_FILM_WARM=30
shoot fireworks-play fireworks 0 CHUXUE_FILM_PLAY=1
# The social card: New Year's Eve on a 2:1 desktop, so the year and the Dock both fit.
mkdir -p "$OUT/social"
[[ -f $OUT/social/wallpaper.png ]] || magick "$OUT/wallpaper.png" -gravity center -crop 2880x1440+0+0 +repage "$OUT/social/wallpaper.png"
shoot social countdown 22 CHUXUE_FILM_SIZE=1440x720

# name start seconds → frames at 25 fps, 1120 wide, cropped first if a crop is given
frames() {
  local dir=$1 name=$2 start=$3 len=$4 crop=${5:-}
  ffmpeg -v error -y -ss $start -t $len -i "$OUT/$name/film.mp4" \
    -vf "${crop:+crop=$crop,}fps=25,scale=${6:-1120}:-1:flags=lanczos" "$dir/%04d.png"
}
webp() { (cd "$1" && img2webp -loop 0 -lossy -q ${3:-62} -m ${4:-6} -d 40 *.png -o "${OUT:A}/$2") }

# The hero: one desktop through the year, each scene at its own moment, cut straight to the next.
# Straight cuts, not crossfades, and no moment while a scene's night is still falling: lossy WebP
# skips per-frame changes below a few levels, so a slow fade leaves stale blocks behind.
#        name:start:seconds
segs=(countdown:14.7:5.2 snow:3:2.6 lunarNewYear:18.5:2.6 sakura:12.8:2.6 fireworks:31.6:2.6 qixi:46.6:2.6 midAutumn:6:2.6)
ins=() graph="" cat=""
for i in {1..$#segs}; do
  IFS=: read -r name start len <<< "${segs[$i]}"
  k=$((i - 1))
  ins+=(-ss $start -t $len -i "$OUT/$name/film.mp4")
  graph+="[$k:v]fps=25,scale=1120:-1:flags=lanczos,setpts=PTS-STARTPTS[s$k];"
  cat+="[s$k]"
done
FR=$(mktemp -d)
ffmpeg -v error -y "${ins[@]}" -filter_complex "${graph}${cat}concat=n=$#segs:v=1:a=0[o]" -map "[o]" "$FR/%04d.png"
webp "$FR" hero.webp 50 4
rm -rf "$FR"
# Midnight on its own, for posts.
FR=$(mktemp -d); frames "$FR" countdown 14.1 8 "" 900; webp "$FR" midnight.webp 50 4; rm -rf "$FR"

# What the hand does: a snowman set on a window and shaken off (free); a 尺玉 charged and let go (the Collection).
FR=$(mktemp -d); frames "$FR" snow-play 2.6 6.4 1856:1160:490:440 640; webp "$FR" fling.webp 70; rm -rf "$FR"
FR=$(mktemp -d); frames "$FR" fireworks-play 14.2 8 "" 640; webp "$FR" shaku.webp 70; rm -rf "$FR"

# The scene cards: the smallest 16:10 box of the 2560×1600 frame that holds what the scene is about,
# with no line of window text cut through.
#        name:time:width:x:y
cards=(snow:6:1856:490:440 sakura:14:1856:490:440 rain:36:1840:490:450 fireworks:33.4:1600:960:0 autumn:14:2000:490:350
       countdown:18:2560:0:0 lunarNewYear:20:2560:0:0 qixi:48.6:1600:960:0 midAutumn:38:2192:368:230)
mkdir -p "$OUT/scenes"
for c in $cards; do
  IFS=: read -r name t w x y <<< "$c"
  ffmpeg -v error -y -ss $t -i "$OUT/$name/film.mp4" -frames:v 1 \
    -vf "crop=$w:$(( w * 5 / 8 )):$x:$y,scale=800:500:flags=lanczos" -q:v 3 "$OUT/scenes/$name.jpg"
done
ffmpeg -v error -y -ss 20.9 -i "$OUT/social/film.mp4" -frames:v 1 -vf "scale=1280:640:flags=lanczos" "$OUT/social.png"
ls -lh "$OUT"/*.webp "$OUT"/social.png "$OUT"/scenes
