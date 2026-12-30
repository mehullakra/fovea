#!/bin/zsh
# Builds Fovea.app into dist/ for this Mac.
#   install    also copies it to ~/Applications, replacing the copy there
#   universal  builds for both Apple silicon and Intel Macs instead
#   zip        universal, and also makes dist/Fovea.zip for a GitHub release
set -e
cd "${0:A:h}"
setopt pipefail
build() { swift build -c release $@ 2>&1 | { grep -E "error:|Undefined|Build complete" || true } || { echo "Build failed"; exit 1; } }
# Recent Command Line Tools have no Intel copy of Swift's back-compatibility libraries. Fovea uses nothing from them.
INTEL=(--arch x86_64 --scratch-path .build/intel -Xswiftc -runtime-compatibility-version -Xswiftc none)
A=dist/Fovea.app
mkdir -p dist
if [[ "$1" == universal || "$1" == zip ]]; then
  B=dist/Fovea.universal
  build; build $INTEL
  lipo -create .build/release/Fovea .build/intel/release/Fovea -output $B
else
  build; B=.build/release/Fovea
fi
rm -rf $A && mkdir -p $A/Contents/MacOS $A/Contents/Resources
cp Info.plist $A/Contents/ && cp $B $A/Contents/MacOS/Fovea
rm -f dist/Fovea.universal
[[ -f Fovea.icns ]] && cp Fovea.icns $A/Contents/Resources/
codesign --force --sign - $A 2>/dev/null
if [[ "$1" == install ]]; then mkdir -p ~/Applications; rm -rf ~/Applications/Fovea.app; cp -R $A ~/Applications/; echo "Installed to ~/Applications/Fovea.app"; fi
if [[ "$1" == zip ]]; then rm -f dist/Fovea.zip; ditto -c -k --keepParent $A dist/Fovea.zip; echo "Made dist/Fovea.zip"; fi
