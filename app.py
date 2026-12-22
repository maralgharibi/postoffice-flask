import os,re,secrets
from flask import Flask,render_template,request,redirect,url_for,session,flash,abort
from dotenv import load_dotenv
import pyodbc
load_dotenv()
app=Flask(__name__); app.secret_key=os.getenv('SECRET_KEY') or secrets.token_hex(32)
TABLES=dict(zip('Province Region PostalAddress PostOffice PostOffice_Phone Employee Employee_Phone Manager Clerk VehicleModel Vehicle Mailman Customer Customer_Phone IndividualCustomer OrganizationCustomer Tariff POBox BoxKey Rental Payment Parcel Letter Package TrackingEvent Complaint'.split(),'استان منطقه آدرس اداره‌پست تلفن‌اداره کارمند تلفن‌کارمند مدیر متصدی مدل‌خودرو خودرو نامه‌رسان مشتری تلفن‌مشتری مشتری‌حقیقی مشتری‌حقوقی تعرفه صندوق کلید قرارداد پرداخت مرسوله نامه بسته رهگیری شکایت'.split()))
REPORTS=dict(zip('v_AvailableBoxes v_ActiveRentals v_RentalBalance v_OverdueRentals v_ParcelDetails v_LatestTracking v_OpenComplaints v_OfficeEmployees v_OfficeRevenue v_ExpiringInsurance v_CustomerDetails'.split(),'صندوق‌های‌آزاد قراردادهای‌فعال مانده‌بدهی قراردادهای‌منقضی جزئیات‌مرسوله آخرین‌رهگیری شکایات‌باز کارکنان‌شعب درآمد‌شعب بیمه‌خودرو جزئیات‌مشتری'.split()))
def connect():
 return pyodbc.connect(os.getenv('DB_CONNECTION',r'DRIVER={ODBC Driver 18 for SQL Server};SERVER=localhost;DATABASE=PostOfficeDB;Trusted_Connection=yes;TrustServerCertificate=yes;'),timeout=5)
def ident(s):
 if not re.fullmatch(r'[A-Za-z_][A-Za-z_0-9]*',s): abort(400)
 return '['+s+']'
@app.before_request
def csrf():
 if 'csrf' not in session: session['csrf']=secrets.token_hex(24)
 if request.method=='POST' and request.form.get('csrf')!=session['csrf']: abort(400)
@app.context_processor
def globals_(): return dict(tables=TABLES,reports=REPORTS)
@app.route('/')
def home():
 with connect() as c:
  counts={TABLES[t]:c.cursor().execute('SELECT COUNT(*) FROM dbo.'+ident(t)).fetchval() for t in ['Customer','Employee','PostOffice','POBox','Rental','Parcel','Complaint','Payment']}
 return render_template('page.html',title='داشبورد مدیریت',counts=counts)
@app.route('/data/<name>')
def data(name):
 if name not in TABLES and name not in REPORTS: abort(404)
 with connect() as c:
  cur=c.cursor().execute('SELECT TOP (200) * FROM dbo.'+ident(name)); cols=[x[0] for x in cur.description]; rows=cur.fetchall()
 return render_template('page.html',title=(TABLES|REPORTS)[name],cols=cols,rows=rows,name=name,editable=name in TABLES)
@app.route('/add/<name>',methods=['GET','POST'])
def add(name):
 if name not in TABLES: abort(404)
 with connect() as c:
  cur=c.cursor(); fields=cur.execute('SELECT name,is_nullable FROM sys.columns WHERE object_id=OBJECT_ID(?) AND is_identity=0 AND is_computed=0 ORDER BY column_id','dbo.'+name).fetchall()
  if request.method=='POST':
   pairs=[(f[0],request.form.get(f[0])) for f in fields if request.form.get(f[0]) not in ('',None)]
   if not pairs: abort(400)
   cur.execute('INSERT INTO dbo.'+ident(name)+' ('+','.join(ident(k) for k,v in pairs)+') VALUES ('+','.join('?' for _ in pairs)+')',*[v for k,v in pairs]); c.commit(); flash('ثبت شد'); return redirect(url_for('data',name=name))
 return render_template('page.html',title='ثبت '+TABLES[name],fields=fields)
@app.route('/operations',methods=['GET','POST'])
def operations():
 with connect() as c:
  cur=c.cursor(); names=[r[0] for r in cur.execute("SELECT name FROM sys.procedures WHERE schema_id=SCHEMA_ID('dbo') AND name LIKE 'usp[_]%' ORDER BY name")]; name=request.values.get('name',''); fields=[]; rows=None; cols=[]
  if name in names:
   fields=[r[0][1:] for r in cur.execute('SELECT name FROM sys.parameters WHERE object_id=OBJECT_ID(?) ORDER BY parameter_id','dbo.'+name)]
   if request.method=='POST':
    vals=[request.form.get(f) or None for f in fields]; cur.execute('EXEC dbo.'+ident(name)+(' '+','.join('? ' for f in fields) if fields else ''),*vals)
    while cur.description is None and cur.nextset(): pass
    if cur.description: cols=[x[0] for x in cur.description]; rows=cur.fetchall()
    c.commit(); flash('عملیات انجام شد')
 return render_template('page.html',title='عملیات و پروسیجرها',procedures=names,selected=name,params=fields,rows=rows,cols=cols)
@app.errorhandler(pyodbc.Error)
def db_error(e): return render_template('page.html',title='خطای پایگاه داده',error=str(e)),500
if __name__=='__main__': app.run(host='127.0.0.1',port=5000,debug=False)
