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
PX=1
K(){ for k in $(echo $1 | sed 's/./& /g'); do tap $k; done; }
fix 28.4949,77.0890 12
desc(){ adb shell uiautomator dump /sdcard/u.xml >/dev/null; adb exec-out cat /sdcard/u.xml | grep -o "content-desc=\"$1[^\"]*\"" | head -1 | cut -d'"' -f2; }
k(){ for c in "$@"; do case $c in 6) at 877 1740;; 1) at 203 1578;; 2) at 540 1578;; 5) at 540 1740;; 9) at 877 1902;; 0) at 540 2064;; esac; done; }
days(){ for i in $(seq $1); do adb shell input swipe 950 1340 80 1340 250; sleep 0.5; done; sleep 2; }
theme(){ adb shell "settings put secure theme_customization_overlay_packages '{\"android.theme.customization.system_palette\":\"$1\",\"android.theme.customization.accent_color\":\"$1\",\"android.theme.customization.color_source\":\"preset\",\"android.theme.customization.color_index\":\"1\"}'"; sleep 7; for c in system_accent1_200 system_accent2_200; do echo "$1 $c $(adb shell cmd overlay lookup android android:color/$c)" >> $O/log.txt; done; }
pl(){ adb shell uiautomator dump /sdcard/u.xml >/dev/null; adb exec-out cat /sdcard/u.xml > u.xml; python3 - "$1" "$2" "${3:-Add expense}" <<'Q'
import re,sys
m=[b for d,b in re.findall(r'content-desc="([^"]*)"[^>]*?bounds="([^"]*)"',open('u.xml').read()) if d==sys.argv[3]]
l,t,r,b=map(int,re.findall(r'\d+',m[int(sys.argv[1])])); q=98
print(r-q, {'top':t+q,'bottom':b-q,'side':(t+b)//2}[sys.argv[2]])
Q
}
film(){ adb shell screenrecord --bit-rate 12000000 --time-limit $2 /sdcard/$1.mp4 & sleep 1; }
reel(){ wait $!; adb pull /sdcard/$1.mp4 $O/$1.mp4; }

q(){ adb shell uiautomator dump /sdcard/u.xml >/dev/null; adb exec-out cat /sdcard/u.xml | python3 -c "
import re,sys
m=re.findall(r'content-desc=\"Add expense\"[^>]*?bounds=\"([^\"]*)\"',sys.stdin.read());l,t,r,b=map(int,re.findall(r'\d+',m[$1]));print(r-82,{'t':t+82,'b':b-82}['$2'])"; }
adb shell input keyevent 3; sleep 4; xy "Add expense" 0; P1=$(python3 - <<Q
import re
m=re.findall(r'content-desc="Add expense"[^>]*?bounds="([^"]*)"',open("u.xml").read());l,t,r,b=map(int,re.findall(r"\d+",m[0]));print(r-98,t+98)
Q
); echo "home $P1" >> $O/log.txt
for d in 1.7 2.1 2.5 4; do seed; adb shell input tap $P1; sleep 4; k 9 0; P3=$P1; adb logcat -c; adb shell "input tap 540 2221; log -t HOST save; sleep $d; log -t HOST tap; input tap $P3; log -t HOST tapped"; sleep 5; shot launcher_$d; prefs "launcher d$d" | cut -c1-120; adb logcat -d -v time | grep -E "HOST  |FATAL" | cut -c1-120 >> $O/log.txt; done
for d in 1.4 1.8 2.2 2.6 4; do seed; host; P3=$(q 1 b); adb shell input tap $P3; sleep 3; k 9 0; adb logcat -c; adb shell "input tap 540 2221; log -t HOST save; sleep $d; log -t HOST tap; input tap $P3; log -t HOST tapped"; sleep 5; shot host_$d; prefs "host d$d" | cut -c1-120; adb logcat -d -v time | grep -E "HOST  |FATAL" | cut -c1-120 >> $O/log.txt; done
seed; host; P3=$(q 1 b); adb shell input tap $P3; sleep 4; k 1 2 5 0; film c 10; at 540 2221; reel c; shot 04_two
true
