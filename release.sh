#!/bin/zsh
# Builds Dancify and packs it into build/Dancify-<version>.dmg, a window where the app is dragged to Applications.
#
# macOS only opens a downloaded app without a warning when Apple has checked it. For that, set both of these:
#   DANCIFY_IDENTITY   "Developer ID Application: …", from `security find-identity -v -p codesigning`
#   DANCIFY_NOTARY     the profile saved with `xcrun notarytool store-credentials`
# Without them the app is signed for testing only, and macOS blocks it until the user allows it in System Settings.
set -e
cd "${0:h}"
app=build/Build/Products/Release/Dancify.app
rm -rf $app
./build.sh Release
[[ -d $app ]] || { echo "The build failed, so there is no installer."; exit 1 }
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" $app/Contents/Info.plist)
dmg=build/Dancify-$version.dmg
work=$(mktemp -d)
volume=
trap '[[ -n $volume ]] && hdiutil detach -quiet $volume; rm -rf $work' EXIT

ditto $app $work/Dancify.app
if [[ -n $DANCIFY_IDENTITY ]]; then
  codesign --force --options runtime --timestamp --entitlements Config/Dancify.entitlements --sign $DANCIFY_IDENTITY $work/Dancify.app
fi
codesign --verify --strict $work/Dancify.app

notarise() { xcrun notarytool submit $1 --keychain-profile $DANCIFY_NOTARY --wait }
if [[ -n $DANCIFY_IDENTITY && -n $DANCIFY_NOTARY ]]; then
  ditto -c -k --keepParent $work/Dancify.app $work/Dancify.zip
  notarise $work/Dancify.zip
  xcrun stapler staple $work/Dancify.app
fi

swift tools/dmg-background.swift $work
tiffutil -cathidpicheck $work/background.png $work/background@2x.png -out $work/background.tiff >/dev/null
hdiutil create -quiet -size $(( $(du -sm $work/Dancify.app | cut -f1) + 30 ))m -fs HFS+ -volname Dancify $work/draft.dmg
volume=$(hdiutil attach -nobrowse -noautoopen $work/draft.dmg | grep -o '/Volumes/.*')
ditto $work/Dancify.app $volume/Dancify.app
ln -s /Applications $volume/Applications
mkdir $volume/.background
cp $work/background.tiff $volume/.background/
python3 -I tools/dmg-layout.py $volume $volume/.background/background.tiff
sync
hdiutil detach -quiet $volume
volume=
rm -f $dmg
hdiutil convert -quiet $work/draft.dmg -format UDZO -imagekey zlib-level=9 -o $dmg

if [[ -n $DANCIFY_IDENTITY ]]; then
  codesign --timestamp --sign $DANCIFY_IDENTITY $dmg
  if [[ -n $DANCIFY_NOTARY ]]; then notarise $dmg; xcrun stapler staple $dmg; fi
fi
echo $dmg
if spctl --assess --type execute $work/Dancify.app 2>/dev/null; then echo "macOS will open it without a warning."; else echo "Not notarised: macOS blocks it until it is allowed in System Settings."; fi
