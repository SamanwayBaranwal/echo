#!/bin/zsh
# Builds build/Echo.dmg and build/Echo.zip, the files attached to a GitHub release.
set -euo pipefail
cd "${0:A:h}"
[[ -f Signing/murmur.keychain-db ]] || { print -u2 "Releases must be signed with Echo's own key (Signing/), or updates lose their permissions."; exit 1; }
./build.sh
ditto -c -k --keepParent build/Echo.app build/Echo.zip
stage=$(mktemp -d)
ditto build/Echo.app $stage/Echo.app
ln -s /Applications $stage/Applications
hdiutil create -quiet -ov -volname Echo -srcfolder $stage -format ULFO build/Echo.dmg
ls -lh build/Echo.dmg build/Echo.zip
