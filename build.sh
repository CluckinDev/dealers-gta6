#!/bin/sh
# Compiles the native module and puts the release archives in dist/.
set -eu
cd "$(dirname "$0")"
${CC:-cc} -shared -fPIC -O2 -s -Wall -Wextra -fvisibility=hidden dealers/src/dealers.c -o dealers/libdealers.so -lpthread
rm -rf dist
mkdir -p dist/pengvin
cp -r dealers dist/pengvin/
cp README.md LICENSE dist/pengvin/dealers/
if [ -d licenses ]; then cp -r licenses dist/pengvin/dealers/; fi
(cd dist/pengvin && zip -qrX ../dealers-1.0.6-pengvin.zip dealers)
rm -rf dist/pengvin dist/vise
