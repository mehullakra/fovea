#!/bin/zsh
# Rebuilds every picture in docs/images. Needs the webp tools: brew install webp
# Clips are rendered off screen. The menu captures open a Fovea window for about 40 seconds.
set -e
cd "${0:A:h}/.."
B=dist/Fovea.app/Contents/MacOS/Fovea; O=docs/images; T=$(mktemp -d)
[[ -x $B ]] || ./build.sh
mkdir -p $O
$B --demo $T/clips &
$B --demo $T/gallery --galleries &
FOVEA_DATA=$T/profile $B --windowed --uishots $T/ui &
wait
# Full frames only (-kmax 1): partial updates smear on moving backgrounds.
clip() { img2webp -loop 0 -lossy -q $1 -m 4 -kmin 0 -kmax 1 -d 25 ${@:3} -o $O/$2.webp >/dev/null 2>&1 }
clip 42 hero $T/clips/hero-?/*.png &
for c in clicking dynamic tracking switching; do clip 48 $c $T/clips/$c/*.png & done
page() { cwebp -quiet -q 86 -resize 2200 0 $T/ui/$1.png -o $O/$2.webp }
for p in home benchmark scenarios look-target lab results-click results-track progress; do page $p $p & done
page training-day training & page training-games games &
for p in themes targets; do cwebp -quiet -q 86 $T/gallery/$p.png -o $O/$p.webp & done
wait
sips -s format png -Z 256 Fovea.icns --out $O/icon.png >/dev/null
rm -rf $T
du -ch $O/* | sort -h
