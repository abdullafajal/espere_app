set -x; P=com.example.espere_app; O=emu/out30; mkdir -p $O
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

pl(){ adb shell uiautomator dump /sdcard/u.xml >/dev/null; adb exec-out cat /sdcard/u.xml > u.xml; python3 - "$1" "$2" "${3:-Add expense}" <<'Q'
import re,sys
m=[b for d,b in re.findall(r'content-desc="([^"]*)"[^>]*?bounds="([^"]*)"',open('u.xml').read()) if d==sys.argv[3]]
l,t,r,b=map(int,re.findall(r'\d+',m[int(sys.argv[1])])); q=98
print(r-q, {'top':t+q,'bottom':b-q,'side':(t+b)//2}[sys.argv[2]])
Q
}
film(){ adb shell screenrecord --bit-rate 12000000 --time-limit $2 /sdcard/$1.mp4 & sleep 1; }
reel(){ wait $!; adb pull /sdcard/$1.mp4 $O/$1.mp4; }
at(){ adb shell input tap $1 $2; sleep 0.4; }
K0(){ at 877 1680; at 540 2004; }
seed; host; shot 20_android11; P3=$(pl 2 top); echo "$P3" >> $O/log.txt; adb shell input tap $P3; sleep 3; K0; shot 21_slip; film d_old 6; at 540 2171; reel d_old; shot 22_after
adb logcat -d | grep -E "FATAL|AndroidRuntime" | tail -30 > $O/logcat.txt
true
