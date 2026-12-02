#!/bin/sh
# Собирает установочный zip модуля для Magisk/KernelSU: dist/cast_cancel-<version>.zip
set -e
cd "$(dirname "$0")"
VER=$(sed -n 's/^version=//p' module/module.prop)
mkdir -p dist
rm -f "dist/cast_cancel-$VER.zip"
(cd module && zip -qr9 "../dist/cast_cancel-$VER.zip" . -x '*.tmp' '*.log' '.DS_Store')
echo "dist/cast_cancel-$VER.zip"
