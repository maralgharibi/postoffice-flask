import json, re
from PIL import Image, ImageDraw, ImageFont
FA = '/usr/share/fonts/truetype/vazirmatn/Vazirmatn-Regular.ttf'
FAB = '/usr/share/fonts/truetype/vazirmatn/Vazirmatn-SemiBold.ttf'
MONO = '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf'
S = 2  # supersample
def font(p, size): return ImageFont.truetype(p, size*S, layout_engine=ImageFont.Layout.RAQM)
def text_c(d, xy, s, f, fill='#1f2937', rtl=True):
    kw = dict(direction='rtl', language='fa') if rtl else {}
    w = d.textlength(s, font=f, **kw)
    bbox = d.textbbox((0,0), s, font=f, **kw)
    h = bbox[3]-bbox[1]
    d.text((xy[0]-w/2, xy[1]-h/2-bbox[1]), s, font=f, fill=fill, **kw)

# ---------------------------------------------------------------- architecture
def arch():
    W,H = 1500, 760
    im = Image.new('RGB',(W*S,H*S),'white'); d = ImageDraw.Draw(im)
    def box(x,y,w,h,fill,stroke,lines,r=14):
        d.rounded_rectangle([x*S,y*S,(x+w)*S,(y+h)*S], r*S, fill=fill, outline=stroke, width=2*S)
        n=len(lines); 
        for i,(s,f,rtl) in enumerate(lines):
            text_c(d,((x+w/2)*S,(y+h/2+(i-(n-1)/2)*30)*S),s,f,rtl=rtl)
    def arrow(x1,y1,x2,y2,label=None,dash=False,color='#475569'):
        import math
        if dash:
            L=math.hypot(x2-x1,y2-y1); n=int(L/14)
            for i in range(0,n,2):
                a=i/n; b=min((i+1)/n,1)
                d.line([((x1+(x2-x1)*a)*S,(y1+(y2-y1)*a)*S),((x1+(x2-x1)*b)*S,(y1+(y2-y1)*b)*S)],fill=color,width=3*S)
        else:
            d.line([(x1*S,y1*S),(x2*S,y2*S)],fill=color,width=3*S)
        ang=math.atan2(y2-y1,x2-x1); L=16
        p=[(x2*S,y2*S),((x2-L*math.cos(ang-0.4))*S,(y2-L*math.sin(ang-0.4))*S),((x2-L*math.cos(ang+0.4))*S,(y2-L*math.sin(ang+0.4))*S)]
        d.polygon(p,fill=color)
        if label:
            text_c(d,(((x1+x2)/2)*S,((y1+y2)/2-22)*S),label,font(FA,17),fill='#334155')
    fb, f, fm = font(FAB,22), font(FA,18), font(MONO,16)
    # right to left flow: browser (right) -> flask -> sql server (left)
    box(1170,300,290,150,'#eef2ff','#4f46e5',[('مرورگر کاربر',fb,True),('HTML / CSS / JS، راست‌به‌چپ',f,True),('حالت تیره، موبایل',f,True)])
    box(600,250,420,250,'#ecfdf5','#059669',[('لایه برنامه: Flask',fb,True),('app.py  ·  db.py  ·  catalog.py',fm,False),('فرم‌های ساخته‌شده از ساختار پایگاه داده',f,True),('CSRF، CSP، پرس‌وجوی پارامتری',f,True),('ترجمه خطای SQL Server به فارسی',f,True),('تاریخ شمسی',f,True)])
    box(40,120,420,520,'#fff7ed','#ea580c',[('SQL Server 2022',fb,False),('PostOfficeDB',fm,False),('',f,True),('۲۷ جدول، قیود و RULE',f,True),('۱۱ نوع (دامنه) + نوع جدولی',f,True),('۲۹ تریگر و ممیزی JSON',f,True),('۵۷ نما',f,True),('۱۱۲ رویه ذخیره‌شده',f,True),('۲۰ تابع',f,True),('۱۸ رویه تراکنشی',f,True),('Persian_100_CI_AI',fm,False)])
    arrow(1170,375,1020,375,'HTTP')
    arrow(1020,420,1170,420,None)
    arrow(600,340,460,340,'pyodbc پارامتری')
    arrow(460,400,600,400,None)
    arrow(600,470,460,560,None,dash=True)
    text_c(d,(530*S,600*S),'کاتالوگ سیستم',font(FA,15),fill='#334155')
    box(600,560,420,110,'#f8fafc','#64748b',[('templates/ + static/',fm,False),('قالب‌های Jinja2 و دارایی‌های ایستا',f,True)])
    arrow(810,500,810,560)
    text_c(d,(750*S,40*S),'معماری سه‌لایه سامانه اداره پست',font(FAB,26))
    text_c(d,(750*S,80*S),'همه قواعد کسب‌وکار در خود پایگاه داده اعمال می‌شوند؛ رابط کاربری فقط آن‌ها را فراخوانی می‌کند',font(FA,17),fill='#475569')
    im.resize((W*2//2*1, H), Image.LANCZOS) if False else None
    im.save('arch.png')

# ---------------------------------------------------------------- ER
def er():
    t = json.load(open('schema.json', encoding='utf-8'))
    edges = []
    for n,v in t.items():
        for c in v['cons']:
            m = re.search(r'FOREIGN KEY \(([^)]*)\) REFERENCES (?:dbo\.)?(\w+)', c)
            if m: edges.append((m.group(2), n, 'CASCADE' in c))
    edges.append(('Manager','PostOffice',False))
    BW,BH = 190,46
    pos = {
     'Province':(40,60),'Region':(290,60),'PostalAddress':(790,60),'PostOffice_Phone':(1290,60),
     'PostOffice':(540,190),'Employee_Phone':(40,190),'Tariff':(1290,190),
     'Employee':(290,320),'Manager':(540,320),'POBox':(1040,320),'BoxKey':(1290,320),
     'Clerk':(540,450),'Mailman':(290,450),'Rental':(1040,450),'Payment':(1290,450),
     'VehicleModel':(40,580),'Vehicle':(40,450),'Customer':(790,580),'Customer_Phone':(1290,580),
     'IndividualCustomer':(1040,700),'OrganizationCustomer':(1290,700),
     'Parcel':(540,700),'Letter':(290,830),'Package':(540,830),'TrackingEvent':(790,830),'Complaint':(1040,830),
     'AuditLog':(40,830),
    }
    groups = {'#dbeafe':['Province','Region','PostalAddress','PostOffice','PostOffice_Phone'],
              '#dcfce7':['Employee','Employee_Phone','Manager','Clerk','Mailman'],
              '#fef9c3':['VehicleModel','Vehicle'],
              '#fce7f3':['Customer','Customer_Phone','IndividualCustomer','OrganizationCustomer'],
              '#ffedd5':['Tariff','POBox','BoxKey','Rental','Payment'],
              '#ede9fe':['Parcel','Letter','Package','TrackingEvent','Complaint'],
              '#f1f5f9':['AuditLog']}
    color = {n:c for c,ns in groups.items() for n in ns}
    W,H = 1520, 1000
    im = Image.new('RGB',(W*S,H*S),'white'); d = ImageDraw.Draw(im)
    def center(n): x,y=pos[n]; return x+BW/2, y+BH/2
    def border_pt(n, tx, ty):
        cx,cy = center(n); dx,dy = tx-cx, ty-cy
        if dx==0 and dy==0: return cx,cy
        sx = (BW/2)/abs(dx) if dx else 1e9; sy = (BH/2)/abs(dy) if dy else 1e9
        s = min(sx,sy); return cx+dx*s, cy+dy*s
    import math
    fl = font(FA,15)
    for p,c,casc in edges:
        if p==c:  # self relation Employee
            x,y = pos[p]
            d.arc([(x+BW-40)*S,(y-28)*S,(x+BW+20)*S,(y+22)*S],180,90,fill='#64748b',width=2*S)
            continue
        (px,py),(cx,cy) = center(p), center(c)
        a = border_pt(p,cx,cy); b = border_pt(c,px,py)
        col = '#b45309' if casc else '#64748b'
        d.line([(a[0]*S,a[1]*S),(b[0]*S,b[1]*S)], fill=col, width=2*S)
        # crow's foot at child end: fan from a point 18px out to the box border
        ang = math.atan2(a[1]-b[1], a[0]-b[0])
        bx, by = b[0]+18*math.cos(ang), b[1]+18*math.sin(ang)
        px_, py_ = math.cos(ang+1.5708), math.sin(ang+1.5708)
        for off in (-9,0,9):
            d.line([(bx*S,by*S),((b[0]+off*px_)*S,(b[1]+off*py_)*S)],fill=col,width=2*S)
        # bar at parent end
        ang2 = math.atan2(b[1]-a[1], b[0]-a[0]); mx,my = a[0]+10*math.cos(ang2), a[1]+10*math.sin(ang2)
        d.line([((mx+7*math.cos(ang2+1.57))*S,(my+7*math.sin(ang2+1.57))*S),((mx-7*math.cos(ang2+1.57))*S,(my-7*math.sin(ang2+1.57))*S)],fill=col,width=2*S)
    fm = font(MONO,15)
    for n,(x,y) in pos.items():
        d.rounded_rectangle([x*S,y*S,(x+BW)*S,(y+BH)*S],8*S,fill=color[n],outline='#334155',width=2*S)
        text_c(d,((x+BW/2)*S,(y+BH/2)*S),n,fm,rtl=False)
    # legend
    lf = font(FA,16)
    ly = 950
    items = [('#dbeafe','سازمان و مکان'),('#dcfce7','کارکنان'),('#fef9c3','ناوگان'),('#fce7f3','مشتریان'),('#ffedd5','صندوق و قرارداد'),('#ede9fe','مرسولات و شکایات'),('#f1f5f9','ممیزی')]
    x = W-40
    for c,s in items:
        w = d.textlength(s,font=lf,direction='rtl')/S
        d.rectangle([(x-20)*S,(ly-10)*S,x*S,(ly+10)*S],fill=c,outline='#334155',width=1*S)
        text_c(d,((x-30-w/2)*S,ly*S),s,lf)
        x -= 30+w+40
    d.line([(x*S,ly*S),((x-40)*S,ly*S)],fill='#b45309',width=3*S); x-=50
    s='حذف آبشاری (CASCADE)'; w=d.textlength(s,font=lf,direction='rtl')/S; text_c(d,((x-w/2)*S,ly*S),s,lf); x-=w+30
    im.save('er.png')
    print(len(edges),'edges')
arch(); er()
