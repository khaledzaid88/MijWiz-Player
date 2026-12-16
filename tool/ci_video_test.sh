#!/bin/sh
# Runs the video export test on the emulator and copies its results off
# before the test app is uninstalled.
DIR=/sdcard/Android/data/com.khaledzaid.mijwiz/files/vtest
flutter test integration_test/video_export_test.dart -d emulator-5554 > test.log 2>&1 &
TP=$!
i=0
while [ $i -lt 360 ]; do
  if adb shell ls $DIR/done.txt > /dev/null 2>&1; then break; fi
  sleep 5
  i=$((i + 1))
done
mkdir -p out
adb pull $DIR out/ || echo "PULL FAILED"
adb pull /sdcard/Movies/MijWiz out/gallery || echo "GALLERY PULL FAILED"
wait $TP
tail -60 test.log
