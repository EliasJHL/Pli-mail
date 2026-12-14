#!/bin/zsh
# Installs the supplied Pli icon into the asset catalog, at every macOS size, transparency intact.
# Usage: scripts/import-icon.sh <icon-1024.png>
# The PNG is used as drawn: no cropping, padding or recolouring, so its proportions are preserved.
set -euo pipefail
cd "$(dirname "$0")/.."
source_png=${1:?usage: scripts/import-icon.sh <icon-1024.png>}
set -- $(sips -g pixelWidth -g pixelHeight -g hasAlpha "$source_png" | awk '/pixelWidth|pixelHeight|hasAlpha/{print $2}')
[[ $1 == $2 ]] || { echo "The icon must be square (got $1×$2)." >&2; exit 1; }
(( $1 >= 1024 )) || { echo "The icon must be at least 1024 px (got $1)." >&2; exit 1; }
[[ $3 == yes ]] || echo "Warning: the icon has no alpha channel; its corners will not be transparent." >&2
out=Pli/Resources/Assets.xcassets/AppIcon.appiconset
images=()
for pt in 16 32 128 256 512; do
  for scale in 1 2; do
    px=$(( pt * scale )); suffix=""; if (( scale == 2 )); then suffix=@2x; fi; name="icon_${pt}x${pt}${suffix}.png"
    sips -s format png -z $px $px "$source_png" --out "$out/$name" >/dev/null
    images+=("{\"idiom\":\"mac\",\"size\":\"${pt}x${pt}\",\"scale\":\"${scale}x\",\"filename\":\"$name\"}")
  done
done
print -r -- "{\"images\":[${(j:,:)images}],\"info\":{\"author\":\"xcode\",\"version\":1}}" > "$out/Contents.json"
echo "Installed $source_png into $out. Rebuild to see it in the Dock, About window and menu bar panel."
