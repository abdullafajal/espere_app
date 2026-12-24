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
prefs2(){ adb shell run-as $P cat shared_prefs/FlutterSharedPreferences.xml | python3 -c "
import sys,re,json,html;s=sys.stdin.read()
g=lambda k:json.loads(html.unescape(re.search('name=\"flutter.'+k+'\">(.*?)</string>',s,re.S).group(1)))
f=lambda d:{k:d.get(k) for k in('amount','latitude','longitude','place')}
q=g('sync_queue');print('== $1','| queue',[f(o['data']) for o in q],'| list',f(g('cache_transactions')['transactions'][0]),'| home',f(g('cache_dashboard')['recent_transactions'][0]))" | tee -a $O/log.txt; }
plus(){ tap "Add expense" 3; sleep ${1:-2}; }
sv(){ X=$(xy "Save −₹$1 · Food"); adb shell input tap $X; }
L="adb shell cmd location providers"
fix(){ for p in gps network fused; do $L set-test-provider-location $p --location $1 --accuracy $2; done; }
adb shell pm grant $P android.permission.ACCESS_FINE_LOCATION; adb shell pm grant $P android.permission.ACCESS_COARSE_LOCATION
adb shell appops set com.android.shell android:mock_location allow
for p in gps network fused; do $L add-test-provider $p; $L set-test-provider-enabled $p true; done
seed; host; plus 1; shot 01_finding
adb shell screenrecord --time-limit 9 /sdcard/v.mp4 & sleep 2; fix 28.4137,77.0420 12; wait; adb pull /sdcard/v.mp4 $O/v.mp4
shot 02_found; tap 6; tap 0; sv 60; sleep 3; prefs2 good
sleep 5; seed; host; plus 1; tap 7; tap 0; sv 70; sleep 3; prefs2 "last-known-or-none"
sleep 35; seed; host; plus 1; fix 28.6129,77.2295 120; sleep 1; shot 03_poor; tap 8; tap 0; sv 80; sleep 3; prefs2 "poor fix, saved early"
sleep 35; seed; host; plus 1; fix 28.6129,77.2295 2000; sleep 1; tap 8; tap 1; sv 81; sleep 3; prefs2 "2 km off, saved early: no place"
sleep 5; seed; host; fix 28.6129,77.2295 10; plus 4; shot 04_name2; tap "Leave the place out"; sleep 1; shot 05_off; tap 9; tap 0; sv 90; sleep 3; prefs2 "taken off"
seed; adb shell cmd location set-location-enabled false; host; plus 2; shot 06_locoff; tap 5; sv 5; sleep 3; prefs2 "location off"; adb shell cmd location set-location-enabled true
seed nopl; host; fix 28.6129,77.2295 10; plus 3; shot 07_setting_off; tap 4; sv 4; sleep 3; prefs2 "setting off"
python3 emu/seed.py acc4 | sed 's#</map>#<string name="flutter.place_names">[[28.6129,77.2295,"Ghar ke paas wali badi market, New Delhi"]]</string></map>#' > s.xml
adb shell am force-stop $P; adb push s.xml /data/local/tmp/s.xml; adb shell "run-as $P sh -c 'cat /data/local/tmp/s.xml > shared_prefs/FlutterSharedPreferences.xml'"
host; fix 28.6129,77.2295 10; plus 3; shot 08_myname_pink
adb shell am force-stop $P; adb shell am start -W -n $P/$P.autocapture.SavePlaceActivity --el entryId 5 --es title Swiggy; sleep 1; fix 28.6129,77.2295 10; sleep 1; shot 09_saveplace
sleep 3; adb shell run-as $P cat shared_prefs/auto_places.xml | tee -a $O/log.txt
adb logcat -d | grep -E "AndroidRuntime|FATAL|$P.*Exception|HOST|RemoteViews|AppWidget" | tail -80 > $O/logcat.txt
true
