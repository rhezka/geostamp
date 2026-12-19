#!/bin/sh
# Pastikan versi di semua berkas sama dengan VERSION.
set -eu
VER=$(tr -d '[:space:]' < VERSION)
fail=0
check() {
  if ! grep -qF "$2" "$1"; then
    echo "version mismatch: $1 must contain $2" >&2
    fail=1
  fi
}
check index.html "meta name=\"app-version\" content=\"$VER\""
check index.html "<span id=\"ver\">$VER</span>"
check app/Sources/GeoStampApp.swift "index.html?v=$VER"
check app/project.yml "MARKETING_VERSION: \"$VER\""
check android/app/build.gradle.kts "versionName = \"$VER\""
if [ "$fail" -ne 0 ]; then
  echo "VERSION=$VER check failed" >&2
  exit 1
fi
echo "Version $VER OK"
