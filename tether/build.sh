#!/bin/sh
# Собирает module/tether.dex. Нужны JDK 17 и r8.jar (D8) из Google Maven.
# Заглушки android.os нужны только для компиляции, в dex они не попадают.
set -e
cd "$(dirname "$0")"
JAVA_HOME=${JAVA_HOME:-/opt/homebrew/opt/openjdk@17}
R8=r8-8.5.35.jar
[ -f "$R8" ] || curl -sSfo "$R8" https://dl.google.com/android/maven2/com/android/tools/r8/8.5.35/$R8
rm -rf build && mkdir -p build/stubs build/cls
"$JAVA_HOME/bin/javac" -d build/stubs stubs/android/os/*.java
"$JAVA_HOME/bin/javac" --release 8 -cp build/stubs -d build/cls src/org/xreal/tether/Tether.java
"$JAVA_HOME/bin/java" -cp "$R8" com.android.tools.r8.D8 --min-api 30 --output build build/cls/org/xreal/tether/*.class
cp build/classes.dex ../module/tether.dex
echo "module/tether.dex обновлён"
