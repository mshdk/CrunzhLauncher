#!/bin/sh
set -eu

repository=${1:?Expected GitHub owner/repository}
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
archive=.build/CrunzhLauncher.zip
test -s "$archive"
checksum=$(shasum -a 256 "$archive" | cut -d ' ' -f 1)

cat <<CASK
cask "crunzhlauncher" do
  version "$version"
  sha256 "$checksum"

  url "https://github.com/$repository/releases/download/v#{version}/CrunzhLauncher.zip"
  name "CrunzhLauncher"
  desc "Global shortcuts for apps, URLs, folders and shell commands"
  homepage "https://github.com/$repository"

  depends_on arch: :arm64
  depends_on macos: ">= :sequoia"

  app "CrunzhLauncher.app"
end
CASK
