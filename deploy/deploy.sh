#!/usr/bin/env bash
# Releases the download page (site/ plus the release's DMG as /Chuxue.dmg) to the host whose Caddy serves it from
# /srv/sites/chuxue: the files go into a new timestamped release, `current` is swapped to it atomically and older
# releases are removed. Caddy resolves `current` on every request, so nothing restarts. When deploy/chuxue.caddy
# differs from the installed block, the shared gateway's installer validates, installs and reloads it.
# The DMG is the GitHub release's for the version in scripts/build.sh; DMG=path overrides it for a preview.
# The target comes from the environment or from deploy/local.conf (not committed): HOST=user@host  KEY=ssh-key
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f deploy/local.conf ] && . deploy/local.conf
: "${HOST:?set HOST (user@host) in the environment or in deploy/local.conf}"
: "${KEY:?set KEY (ssh key file) in the environment or in deploy/local.conf}"
NAME=chuxue
R=/srv/sites/chuxue
INSTALLER=/opt/jchart/app/scripts/install_gateway_site_fragment.sh
STAMP=$(date +%Y%m%d-%H%M%S)
VERSION=$(sed -n 's/^VERSION=//p' scripts/build.sh)

if [ -z "${DMG:-}" ]; then
  mkdir -p build/release
  gh release download "v$VERSION" -R billpwchan/chuxue -p "Chuxue-$VERSION.dmg" -D build/release --clobber
  DMG=build/release/Chuxue-$VERSION.dmg
fi
hdiutil verify -quiet "$DMG"

mkdir -p build/site
rsync -a --delete --exclude .DS_Store site/ build/site/
cp -p "$DMG" build/site/Chuxue.dmg
XIANYU=$(sed -n 's/^const XIANYU = "\(.*\)";$/\1/p' site/index.html)
if [ -n "$XIANYU" ]; then
  [[ -x build/qr-env/bin/segno ]] || { python3 -m venv build/qr-env && build/qr-env/bin/pip install -q 'segno==1.6.*'; }
  build/qr-env/bin/segno --scale 8 --border 0 --dark '#0a0e1a' -o build/site/media/xianyu-qr.png "$XIANYU"
  touch -r site/index.html build/site/media/xianyu-qr.png
fi

PREV=$(ssh -i "$KEY" "$HOST" "sudo install -d -o root -g root -m 0755 $R/releases && (readlink -e $R/current || true)")
# unchanged files (same content and mtime) become hard links into the previous release
rsync -rlptz --rsync-path="sudo rsync" ${PREV:+--link-dest="$PREV/"} -e "ssh -i $KEY" build/site/ "$HOST:$R/releases/$STAMP/"
rsync -z -e "ssh -i $KEY" deploy/chuxue.caddy "$HOST:$NAME-site.caddy"
ssh -i "$KEY" "$HOST" "STAMP=$STAMP NAME=$NAME R=$R INSTALLER=$INSTALLER bash -s" <<'REMOTE'
set -euo pipefail
sudo chmod -R a+rX "$R/releases/$STAMP"
sudo ln -sfn "releases/$STAMP" "$R/current.next"
sudo mv -T "$R/current.next" "$R/current"
for old in "$R"/releases/*; do
  [ "$(basename "$old")" = "$STAMP" ] || sudo rm -rf -- "$old"
done
installed=$("$INSTALLER" status "$NAME" 2>/dev/null | awk 'length($1) == 64 { print $1 }' || true)
wanted=$(sha256sum < ~/"$NAME"-site.caddy | cut -d' ' -f1)
[ "$wanted" = "$installed" ] || "$INSTALLER" install "$NAME" ~/"$NAME"-site.caddy
rm -f ~/"$NAME"-site.caddy
echo "released $STAMP"
REMOTE

curl -fsS -o /dev/null -w "healthz %{http_code}\n" https://chuxue.billpwchan.art/healthz
want=$(shasum -a 256 < "$DMG" | cut -d' ' -f1)
got=$(curl -fsS https://chuxue.billpwchan.art/Chuxue.dmg | shasum -a 256 | cut -d' ' -f1)
[ "$want" = "$got" ] && echo "Chuxue.dmg $VERSION served ($want)" || { echo "served DMG differs from $DMG" >&2; exit 1; }
