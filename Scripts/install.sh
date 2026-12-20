#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
app=CrunzhLauncher.app
destination="/Applications/$app"

# Build separately so the development copy can keep running.
source_app=".build/install/$app"
make -B build APP="$source_app"
codesign --verify --strict "$source_app"

ditto "$source_app" "$destination"
codesign --verify --strict "$destination"
printf 'Installed %s\n' "$destination"
