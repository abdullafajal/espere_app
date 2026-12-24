set -x; P=com.example.espere_app; O=emu/out; mkdir -p $O
adb shell cmd alarm set-timezone Asia/Kolkata; adb shell settings put global heads_up_notifications_enabled 0
adb shell settings put global hide_error_dialogs 1; sleep 20; adb install -r build/app/outputs/flutter-apk/app-debug.apk; adb shell appwidget grantbind --package $P --user 0
shot(){ adb exec-out screencap -p > $O/$1.png; }
seed(){ adb shell am force-stop $P; python3 emu/seed.py "$@" > s.xml; adb push s.xml /data/local/tmp/s.xml; adb shell chmod 644 /data/local/tmp/s.xml; adb shell run-as $P mkdir -p shared_prefs; adb shell "run-as $P sh -c 'cat /data/local/tmp/s.xml > shared_prefs/FlutterSharedPreferences.xml'"; adb shell run-as $P rm -f shared_prefs/QuickAddWidgetPreferences.xml; }
ok(){ adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS >/dev/null; [ "$(xy Wait)" = '1 1' ] || tap Wait; }
host(){ adb shell am start -W -n $P/$P.WidgetHostActivity "$@"; sleep 4; ok; }
xy(){ adb shell uiautomator dump /sdcard/u.xml >/dev/null; adb exec-out cat /sdcard/u.xml > u.xml; python3 - "$1" "${2:-0}" <<'Q'
import re,sys
m=[b for t,d,b in re.findall(r'<node[^>]*? text="([^"]*)"[^>]*?content-desc="([^"]*)"[^>]*?bounds="([^"]*)"',open('u.xml').read()) if sys.argv[1] in (t,d)]
a=list(map(int,re.findall(r'\d+',m[int(sys.argv[2])]))) if m else [1,1,1,1]
print((a[0]+a[2])//2,(a[1]+a[3])//2)
Q
}
tap(){ local c=$(xy "$@"); echo "tap $1 -> $c" >> $O/log.txt; adb shell input tap $c; }
prefs(){ adb shell run-as $P cat shared_prefs/FlutterSharedPreferences.xml | python3 -c "
import sys,re,json,html;s=sys.stdin.read()
g=lambda k:json.loads(html.unescape(re.search('name=\"flutter.'+k+'\">(.*?)</string>',s,re.S).group(1)))
q=g('sync_queue');t=g('cache_transactions')['transactions'];d=g('cache_dashboard');print('$1','queue',len(q),q,'txns',len(t),t[0]['amount'],t[0]['notes'],'exp',d['monthly_expenses'],'recent',len(d['recent_transactions']))" | tee -a $O/log.txt; }
adb logcat -c
seed; host; shot 01_all; adb exec-out run-as $P cat files/preview.png > $O/preview.png
prefs before
tap "Add expense" 3; sleep 2; shot 02_slip
tap 6; tap 0; tap Travel; sleep 1; shot 03_typed
tap "+ Note"; sleep 1; adb shell input text Office%sauto; sleep 1; shot 04_note; adb shell input keyevent 66; sleep 1
X=$(xy "Save −₹60 · Travel"); adb shell screenrecord --time-limit 5 /sdcard/v.mp4 & sleep 1; adb shell input tap $X; sleep 2; shot 05_saved; wait; adb pull /sdcard/v.mp4 $O/v.mp4
sleep 4; shot 06_after; prefs saved
sleep 3; tap "Add expense" 0; sleep 2; tap 5; tap .; tap 5; X=$(xy "Save −₹5.5 · Travel"); [ "$X" = "1 1" ] && X=$(xy "Save −₹5.5 · Food"); adb shell input tap $X; sleep 2; tap Undo 0; sleep 1; shot 07_undone; prefs undone
sleep 12; adb shell dumpsys jobscheduler $P | grep -A12 "WidgetSendJob" | head -40 >> $O/log.txt
seed over acc2; host; shot 10_over_sky
seed noinc acc3; host; shot 11_noincome_lavender
seed out acc4; host; shot 12_out_pink
seed acc5; host --ez odd true; shot 13_odd_peach
seed acc6; adb shell settings put system font_scale 1.3; host; shot 14_bigfont_sun; tap "Add expense" 3; sleep 2; shot 15_slip_sun; adb shell settings put system font_scale 1.0
seed acc1; adb shell am force-stop $P; adb shell am start -n $P/$P.WidgetHostActivity --ez pin true; sleep 4; shot 20_pin; tap "Add to home screen"; tap "Add automatically"; sleep 3; adb shell input keyevent 3; sleep 4; shot 21_home; tap "Add expense"; sleep 5; shot 22_home_slip; tap 7; tap 5; X=$(xy "Save −₹75 · Food"); adb shell input tap $X; sleep 2; shot 23_home_saved
adb logcat -d | grep -E "AndroidRuntime|FATAL|$P.*Exception|HOST|RemoteViews|AppWidget" | tail -80 > $O/logcat.txt
true
