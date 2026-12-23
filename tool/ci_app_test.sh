#!/bin/sh
# Runs the app smoke test on the emulator and copies its results off before
# the test app is uninstalled.
DIR=/sdcard/Android/data/com.khaledzaid.mijwiz/files/apptest
mkdir -p out/apptest out/host
(adb logcat -v time flutter:I AndroidRuntime:E ActivityManager:W lowmemorykiller:I '*:F' > out/host/logcat.txt 2>&1 &)
flutter test integration_test/${APP_TEST:-app_smoke_test}.dart -d emulator-5554 > test.log 2>&1 &
TP=$!
i=0
START=$(date +%s)
while [ $(( $(date +%s) - START )) -lt 1500 ]; do
  if timeout 30 adb shell ls $DIR/done.txt > /dev/null 2>&1; then break; fi
  # The test run ended without results (e.g. the build failed): stop waiting.
  if ! kill -0 $TP 2>/dev/null; then break; fi
  sleep 5
  i=$((i + 1))
  if [ $((i % 6)) -eq 0 ]; then
    timeout 30 adb shell cat $DIR/log.txt > out/host/device-log.txt.new 2>/dev/null && [ -s out/host/device-log.txt.new ] && mv out/host/device-log.txt.new out/host/device-log.txt
    timeout 30 adb logcat -d -v time -s flutter AndroidRuntime DEBUG libc lowmemorykiller ActivityManager:I > out/host/logcat-dump.txt.new 2>/dev/null && mv out/host/logcat-dump.txt.new out/host/logcat-dump.txt
  fi
  if [ $i -eq 48 ] || [ $i -eq 60 ]; then
    P=$(adb shell pidof com.khaledzaid.mijwiz | tr -d '\r')
    timeout 60 adb exec-out screencap -p > out/host/screen-$i.png
    timeout 90 adb shell debuggerd -j $P > out/host/java-stacks-$i.txt 2>&1
    timeout 90 adb shell debuggerd -b $P > out/host/native-stacks-$i.txt 2>&1
  fi
  if [ $((i % 12)) -eq 0 ]; then echo "[$((i * 5))s] $(adb devices | tr '\n' ' ') $(free -m | awk '/Mem/{print "free " $7 " MB"}')" >> out/host/watch.txt; fi
done
mkdir -p out
adb pull $DIR out/ || echo "PULL FAILED"
adb exec-out screencap -p > out/apptest/last-screen.png || true
kill $TP 2>/dev/null
cp test.log out/host/test.log || true
cp test.log out/apptest/test.log 2>/dev/null || true
tail -80 test.log
