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
seed acc0; adb shell am start -n $P/$P.WidgetHostActivity --ez pin true; sleep 4; tap "Add to home screen"; sleep 3; adb shell input keyevent 3; sleep 4; shot 00_home
PX=$(xy "Add expense")
K(){ for k in $(echo $1 | sed 's/./& /g'); do tap $k; done; }
fix 28.4949,77.0890 12
desc(){ adb shell uiautomator dump /sdcard/u.xml >/dev/null; adb exec-out cat /sdcard/u.xml | grep -o "content-desc=\"$1[^\"]*\"" | head -1 | cut -d'"' -f2; }
k(){ for c in "$@"; do case $c in 1) at 203 1578;; 2) at 540 1578;; 5) at 540 1740;; 9) at 877 1902;; 0) at 540 2064;; esac; done; }
seed nopl; host; X=$(xy "Add expense" 3); adb shell input tap $X; sleep 2; k 9 9 9 9; sleep 0.5; shot 01_over
tap "Add a note"; sleep 1.5; adb shell input text "Lunch%swith%steam"; sleep 1; tap Done; sleep 1
tap "$(desc 'When: ')"; sleep 1; tap Yesterday; tap Evening; sleep 0.8; shot 02_when; tap "Use Yesterday · 7:00 pm"; sleep 0.8
P2=$(xy "Paid with UPI. Tap for the next, hold for all"); adb shell input swipe $P2 $P2 900; sleep 1; tap Card; sleep 0.8; shot 03_ready
at 540 2221; sleep 0.25; shot 04_saved; sleep 4; shot 05_after; prefs2 "yesterday, card, note"; prefs x
# an entry for last month leaves this month's totals alone
sleep 8; seed nopl; prefs before; host; adb shell input tap $X; sleep 2; k 5 0; tap "$(desc 'When: ')"; sleep 1; for i in 1 2 3 4 5 6; do adb shell input swipe 950 1340 80 1340 400; sleep 0.6; done; shot 06_days; tap "Pick an earlier day"; sleep 1.5; shot 07_calendar; adb shell input keyevent 4; sleep 0.6; at 540 1340; sleep 0.6; shot 08_old; at 540 2221; sleep 1; shot 09_old; at 540 2221; sleep 3; prefs2 "old day"; prefs old
sleep 8; seed; host; adb shell input tap $X; sleep 4; k 1 2 5 9; at 560 1067; sleep 0.5; shot 10_long; adb shell input swipe 540 540 540 1500 200; sleep 1; shot 11_pulled
seed acc3; adb shell input keyevent 3; sleep 3
adb shell screenrecord --bit-rate 12000000 --time-limit 16 /sdcard/a.mp4 & sleep 1.5; adb shell input tap $PX; sleep 3.5; k 2 5 0; sleep 0.8; at 309 1373; sleep 1.2; at 540 2221; wait; adb pull /sdcard/a.mp4 $O/a.mp4; prefs2 "video a"
adb logcat -d | grep -E "AndroidRuntime|FATAL|$P.*Exception|HOST|RemoteViews|AppWidget" | tail -80 > $O/logcat.txt
true
