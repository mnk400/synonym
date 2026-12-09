#!/bin/zsh
# Builds Synonym.app from the Swift package and installs it to ~/Applications.
#
#   scripts/bundle.sh                     signed with the first Apple Development identity
#   CONFIG=debug scripts/bundle.sh        a debug build, installed the same way
#   SIGN_IDENTITY=- scripts/bundle.sh     ad-hoc (macOS forgets folder-access grants on every build)
#
# A stable identity matters: folder-access grants (Downloads, Desktop…) are tied to the code signature.
set -euo pipefail
cd "${0:A:h}/.."

config=${CONFIG:-release}
swift build -c $config --product Synonym
bin=$(swift build -c $config --show-bin-path)
app=build/Synonym.app

rm -rf $app
mkdir -p $app/Contents/MacOS $app/Contents/Resources
cp Support/Info.plist $app/Contents/
cp $bin/Synonym $app/Contents/MacOS/
# The app icon, from Icon Composer, once there is one.
if [[ -d Support/Synonym.icon ]]; then
    xcrun actool Support/Synonym.icon --compile $app/Contents/Resources --platform macosx --minimum-deployment-target 27.0 \
        --app-icon Synonym --output-partial-info-plist build/icon-info.plist > /dev/null
    plutil -replace CFBundleIconName -string Synonym $app/Contents/Info.plist
    plutil -replace CFBundleIconFile -string Synonym $app/Contents/Info.plist
fi

identity=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ { print $2; exit }')}
codesign --force --sign "${identity:--}" $app

mkdir -p ~/Applications
rm -rf ~/Applications/Synonym.app
mv $app ~/Applications/   # moved, not copied: a second copy in build/ would show up in Spotlight too
echo "Installed ~/Applications/Synonym.app (signed: ${identity:-ad-hoc})"
