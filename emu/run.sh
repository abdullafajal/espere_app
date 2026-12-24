set -x; P=com.example.espere_app; O=emu/out; mkdir -p $O
adb root; sleep 3; adb wait-for-device; adb shell setprop persist.sys.timezone Asia/Kolkata; adb shell cmd alarm set-timezone Asia/Kolkata; adb shell settings put global heads_up_notifications_enabled 0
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
prefs2(){ adb shell run-as $P cat shared_prefs/FlutterSharedPreferences.xml | python3 -c "
import sys,re,json,html;s=sys.stdin.read()
g=lambda k:json.loads(html.unescape(re.search('name=\"flutter.'+k+'\">(.*?)</string>',s,re.S).group(1)))
f=lambda d:{k:d.get(k) for k in('amount','date','notes','payment_method','latitude','longitude','place')}
q=g('sync_queue');print('== $1','| queue',[f(o['data']) for o in q],'| list',f(g('cache_transactions')['transactions'][0]),'| home',f(g('cache_dashboard')['recent_transactions'][0]))" | tee -a $O/log.txt; }
plus(){ tap "Add expense" 3; sleep ${1:-2}; }
sv(){ X=$(xy "Save −₹$1 · Food"); adb shell input tap $X; }
L="adb shell cmd location providers"
fix(){ for p in gps network fused; do $L set-test-provider-location $p --location $1 --accuracy $2; done; }
adb shell pm grant $P android.permission.ACCESS_FINE_LOCATION; adb shell pm grant $P android.permission.ACCESS_COARSE_LOCATION
adb shell appops set com.android.shell android:mock_location allow
for p in gps network fused; do $L add-test-provider $p; $L set-test-provider-enabled $p true; done
at(){ adb shell input tap $1 $2; sleep 0.4; }
save_quick(){ at 882 1740; at 540 2058; at 540 2231; }
L="adb shell cmd location providers"
fix(){ for p in gps network fused; do $L set-test-provider-location $p --location $1 --accuracy $2; done; }
adb shell pm grant $P android.permission.ACCESS_FINE_LOCATION; adb shell pm grant $P android.permission.ACCESS_COARSE_LOCATION
adb shell appops set com.android.shell android:mock_location allow
for p in gps network fused; do $L add-test-provider $p; $L set-test-provider-enabled $p true; done
adb shell settings put global sysui_demo_allowed 1; D="adb shell am broadcast -a com.android.systemui.demo -e command"; $D enter; $D clock -e hhmm 1342; $D notifications -e visible false; $D battery -e level 90 -e plugged false; $D network -e wifi show -e level 4 -e mobile hide
seed acc0; adb shell am start -n $P/$P.WidgetHostActivity --ez pin true; sleep 4; tap "Add to home screen"; sleep 3; adb shell input keyevent 3; sleep 4; shot 01_home
PX=$(xy "Add expense")
K(){ for k in $(echo $1 | sed 's/./& /g'); do tap $k; done; }
fix 28.4949,77.0890 12
# places off first: nothing moves, so the positions can be read
seed nopl; host; adb shell input tap $(xy "Add expense" 3); sleep 2; shot 02_noplace; cp u.xml $O/u.xml; xy 5 >/dev/null; cp u.xml $O/u.xml
C5=$(xy 5); C0=$(xy 0 1); C2=$(xy 2); echo "5 $C5 0 $C0 2 $C2" >> $O/log.txt
tap 5; tap 2; tap 0 1; shot 03_520; tap Groceries; sleep 0.6; shot 04_groc; tap Food; tap "Delete digit"; tap "Delete digit"; tap 9; tap 9; tap 9; tap 9; sleep 0.5; shot 05_over
tap "Add a note"; sleep 1.5; adb shell input text "Lunch%swith%steam"; sleep 1; shot 06_note; tap Done; sleep 1; shot 07_noted
W=$(adb shell uiautomator dump /sdcard/u.xml >/dev/null; adb exec-out cat /sdcard/u.xml | grep -o 'content-desc="When: [^"]*"' | cut -d'"' -f2); echo "when: $W" >> $O/log.txt
tap "$W"; sleep 1; shot 08_when; tap Yesterday; tap Evening; sleep 0.8; shot 09_when2; tap "Use Yesterday · 7:00 pm"; sleep 0.8; shot 10_yest
P2=$(xy "Paid with UPI. Tap for the next, hold for all"); adb shell input swipe $P2 $P2 900; sleep 1; shot 11_pay; tap Card; sleep 0.6; shot 12_card
tap "Save −₹9,999 · Food"; sleep 0.45; shot 13_saved; sleep 3; shot 14_after; prefs2 "yesterday, card, note"
# a wheel, pulled by hand, and Earlier
sleep 1; seed; host; adb shell input tap $(xy "Add expense" 3); sleep 0.9; shot 15_finding; sleep 4; shot 16_found
W=$(adb shell uiautomator dump /sdcard/u.xml >/dev/null; adb exec-out cat /sdcard/u.xml | grep -o 'content-desc="When: [^"]*"' | cut -d'"' -f2); tap "$W"; sleep 1; H=$(adb shell uiautomator dump /sdcard/u.xml >/dev/null; adb exec-out cat /sdcard/u.xml | grep -o 'content-desc="Hour: [^"]*"' | cut -d'"' -f2); HX=($(xy "$H")); adb shell input swipe ${HX[0]} $((HX[1]+60)) ${HX[0]} $((HX[1]-150)) 300; sleep 1; shot 17_wheel
adb shell input swipe 900 $((HX[1]-560)) 100 $((HX[1]-560)) 150; sleep 1; shot 18_days; adb shell input keyevent 4; sleep 0.8
tap "Don't save the place"; sleep 0.6; shot 19_off; tap "Add current location"; sleep 3; shot 20_again; adb shell input keyevent 4; sleep 1; shot 21_closed
adb shell wm size 1080x1920; adb shell wm density 480; sleep 2; seed; host; adb shell input tap $(xy "Add expense" 3); sleep 5; shot 22_small; adb shell input keyevent 4; adb shell settings put system font_scale 1.3; sleep 1; seed; host; adb shell input tap $(xy "Add expense" 3); sleep 5; shot 23_small_big; adb shell input keyevent 4
adb shell wm size reset; adb shell wm density reset; adb shell settings put system font_scale 1.0; sleep 2
seed acc3; adb shell input keyevent 3; sleep 3
adb shell screenrecord --bit-rate 12000000 --time-limit 22 /sdcard/a.mp4 & sleep 1.5; adb shell input tap $PX; sleep 3.5; at $C2; at $C5; at $C0; sleep 1; tap Travel; sleep 1; tap "Save −₹250 · Travel"; wait; adb pull /sdcard/a.mp4 $O/a.mp4; prefs2 "video a"
adb logcat -d | grep -E "AndroidRuntime|FATAL|$P.*Exception|HOST|RemoteViews|AppWidget" | tail -80 > $O/logcat.txt
true
