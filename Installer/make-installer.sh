#!/bin/zsh
# Builds the Mac app and wraps it in "Install Czech Cards.scptd", a script
# bundle that opens in Script Editor: click Run and the app is copied into
# Applications without the quarantine flag. Output:
# Installer/build/Czech-Cards-Installer.zip
set -euo pipefail
cd "$(dirname "$0")/.."
App/package_app.sh
app="App/Czech Cards.app"
codesign --verify --deep --strict "$app"

out=Installer/build
bundle="$out/Install Czech Cards.scptd"
rm -rf "$bundle" "$out/Czech-Cards-Installer.zip" && mkdir -p "$out"
osacompile -o "$bundle" "Installer/Install Czech Cards.applescript"
ditto "$app" "$bundle/Contents/Resources/Czech Cards.app"
ditto -c -k --keepParent "$bundle" "$out/Czech-Cards-Installer.zip"
version=$(defaults read "$PWD/$app/Contents/Info" CFBundleShortVersionString)
echo "Czech Cards $version installer: $out/Czech-Cards-Installer.zip ($(du -h "$out/Czech-Cards-Installer.zip" | cut -f1))"
