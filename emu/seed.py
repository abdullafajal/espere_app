import json,sys,datetime as D,html
over,noinc,out,acc=[a in sys.argv for a in('over','noinc','out')]+[next((int(a[3:]) for a in sys.argv if a.startswith('acc')),0)]
IST=D.timezone(D.timedelta(hours=5,minutes=30)); now=D.datetime.now(IST)
cats=[(11,'Food','restaurant'),(12,'Travel','directions_car'),(13,'Groceries','local_grocery_store'),(14,'Shopping','checkroom'),(15,'Bills','receipt_long'),(16,'Fun','movie'),(17,'Health','local_hospital'),(18,'Other','category')]
C=lambda i:dict(id=cats[i][0],name=cats[i][1],icon=cats[i][2],color='#888888',type='expense',is_system=True)
T=[];n=900
def add(days,h,a,c,note='',typ='expense'):
    global n;n-=1
    d=(now-D.timedelta(days=days)).replace(hour=0,minute=1)+D.timedelta(minutes=h)
    T.append(dict(id=n,amount='%.2f'%a,type=typ,category=C(c),date=d.astimezone(D.timezone.utc).strftime('%Y-%m-%dT%H:%M:%S.000Z'),payment_method='upi',payment_method_display='UPI',notes=note))
add(0,1,1598 if over else 120,0,'Lunch');add(0,0,192,1)
for i,v in enumerate([1032,760,410,920,1480,640],1): add(i,30,v,i%3)
if not noinc: add(now.day-1,2,42000,7,'Salary','income')
q=lambda s:html.escape(s,quote=False)
P={'flutter.cache_transactions':json.dumps(dict(transactions=T,currency_symbol='₹'),ensure_ascii=False),'flutter.cache_categories':json.dumps(dict(categories=[C(i) for i in range(8)],currency_symbol='₹'),ensure_ascii=False),
'flutter.cache_dashboard':json.dumps(dict(total_balance='1000.00',monthly_expenses='5000.00',monthly_savings='1.00',monthly_income='42000.00',recent_transactions=T[:5],pie_labels=['Food'],pie_values=[5],pie_colors=['#1'])),'flutter.sync_queue':'[]','flutter.cache_budgets':json.dumps(dict(budgets=[dict(id=1,month=now.strftime('%Y-%m-01'),category=dict(id=11),amount='4000.00'),dict(id=2,month=now.strftime('%Y-%m-01'),category=dict(id=12),amount='1500.00')]))}
print('<?xml version="1.0" encoding="utf-8" standalone="yes" ?><map>'+''.join(f'<string name="{k}">{q(v)}</string>' for k,v in P.items())+f'<boolean name="flutter.logged_in" value="{str(not out).lower()}" /><boolean name="flutter.places_on" value="{str('nopl' not in sys.argv).lower()}" /><long name="flutter.accent_colour" value="{acc}" /></map>')
