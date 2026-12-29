#!/bin/zsh
# Retakes Synonym's video and screenshots, with the images in scripts/shots/images.
#
#   scripts/shots.sh [output folder]     default: build/shots
#
# Hands off for about half a minute: it needs the screen. It runs a copy of Synonym with its own bundle id and
# home folder, so yours can stay open, and its automations, history and files aren't touched.
set -euo pipefail
cd "${0:A:h}/.."

out=${1:-build/shots}
mkdir -p $out
out=${out:A}
command -v cwebp ffmpeg >/dev/null || { echo "Needs cwebp and ffmpeg: brew install webp ffmpeg"; exit 1 }

work=$(mktemp -d)
work=${work:A}   # the real path, as Synonym's file watcher reports it
trap 'rm -rf "${work:?}"' EXIT

echo "Building…"
swift build -c release --product Synonym --quiet
app=$work/Synonym.app
mkdir -p $app/Contents/MacOS $work/raw
cp Support/Info.plist $app/Contents/
plutil -replace CFBundleIdentifier -string com.manik.synonym.shots $app/Contents/Info.plist
cp $(swift build -c release --show-bin-path)/Synonym $app/Contents/MacOS/
codesign --force --sign - $app 2>/dev/null
swiftc -O scripts/shots/main.swift -o $work/shots

echo "Taking pictures. Leave the mouse and keyboard alone…"
# The home folder's name shows in the Automations tray: "manik › Downloads".
mkdir -p $work/$USER
$work/shots $app scripts/shots/backdrop.webp scripts/shots/images $work/$USER $work/raw

# The recording opens, names and renames. The loop starts between the last two, on the frame that stands in for
# it until it plays, and fades from renamed to the list still waiting for names. The end meets the start.
# Nothing is recorded while nothing moves, so the last frame is held to `end`.
mov=$work/raw/rename.mov
source $work/raw/times   # listed, ready, end
ffmpeg -v error -y -i $mov -vf "fps=30,trim=start=${ready}" -frames:v 1 $work/window.png
cwebp -quiet -q 88 -sharp_yuv $work/window.png -o $out/window.webp
# The window closes and opens again as it's handed the folder: the held frame has to be after that.
ffmpeg -v error -y -i $mov -vf "fps=30,trim=start=${listed}" -frames:v 1 $work/listed.png
alike=$(ffmpeg -hide_banner -i $work/listed.png -i $work/window.png -lavfi ssim -f null - 2>&1 | sed -n 's/.*All:\([0-9.]*\).*/\1/p')
(( alike > 0.85 )) || { echo "Missed the list before its first name ($alike). Run it again."; exit 1 }
ffmpeg -v error -y -i $mov -an -filter_complex "
    [0:v]fps=30,settb=1/30,tpad=stop=-1:stop_mode=clone,trim=end=${end},split=3[a][b][c];
    [a]trim=start=${ready},setpts=PTS-STARTPTS[rename];
    [b]trim=start=${listed},trim=end_frame=1,loop=loop=24:size=1,setpts=N,settb=1/30[wait];
    [c]trim=start=${listed}:end=${ready},setpts=PTS-STARTPTS[name];
    [wait][name]concat=n=2,fps=30,settb=1/30[open];
    [rename][open]xfade=transition=fade:duration=0.4:offset=$(( end - ready - 0.45 ))" \
    -c:v libx264 -preset slow -crf 21 -pix_fmt yuv420p \
    -color_primaries bt709 -color_trc bt709 -colorspace bt709 -movflags +faststart $out/rename.mp4

for png in $work/raw/*.png; do
    # From the display's colours to the web's.
    sips --matchTo '/System/Library/ColorSync/Profiles/sRGB Profile.icc' $png >/dev/null
    cwebp -quiet -q 88 -sharp_yuv $png -o $out/${png:t:r}.webp
done
echo "Done: $out"
ls -lh $out | awk 'NR > 1 { print "  " $9, $5 }'
