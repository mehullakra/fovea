#!/bin/zsh
# Builds Fovea.app into dist/.
#   install   also copies it to ~/Applications, replacing the copy there
#   zip       also makes dist/Fovea.zip, for a GitHub release
set -e
cd "${0:A:h}"
swift build -c release 2>&1 | grep -E "error|Build complete" || { echo "Build failed"; exit 1; }
A=dist/Fovea.app
rm -rf $A && mkdir -p $A/Contents/MacOS $A/Contents/Resources
cp Info.plist $A/Contents/ && cp .build/release/Fovea $A/Contents/MacOS/
[[ -f Fovea.icns ]] && cp Fovea.icns $A/Contents/Resources/
codesign --force --sign - $A 2>/dev/null
if [[ "$1" == install ]]; then mkdir -p ~/Applications; rm -rf ~/Applications/Fovea.app; cp -R $A ~/Applications/; echo "Installed to ~/Applications/Fovea.app"; fi
if [[ "$1" == zip ]]; then rm -f dist/Fovea.zip; ditto -c -k --keepParent $A dist/Fovea.zip; echo "Made dist/Fovea.zip"; fi
