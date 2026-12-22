"""PostOfficeDB web UI (Flask + SQL Server).

Every operation goes through this UI: browse/search, add, edit and delete rows
of every table, run every stored procedure with typed inputs, follow a parcel
and move it through its workflow. Business rules are enforced by the database
(constraints, triggers, procedures); the UI shows their messages in Persian.
"""
import datetime
import decimal
import math
import os
import secrets
from urllib.parse import urlencode

from dotenv import load_dotenv
from flask import Flask, abort, flash, g, redirect, render_template, request, session, url_for

import catalog
from db import Database, DatabaseError, Metadata, options, quote

load_dotenv()

app = Flask(__name__)
app.secret_key = os.getenv('SECRET_KEY') or secrets.token_hex(32)
app.config.update(SESSION_COOKIE_HTTPONLY=True, SESSION_COOKIE_SAMESITE='Lax')
meta = Metadata()
PAGE_SIZE = 25
DATE_TYPES = ('date', 'datetime', 'datetime2', 'smalldatetime', 'datetimeoffset', 'time')
DIGITS = str.maketrans('۰۱۲۳۴۵۶۷۸۹٠١٢٣٤٥٦٧٨٩يك', '01234567890123456789یک')


# ---------------------------------------------------------------- request plumbing
def get_db():
    if 'db' not in g:
        g.db = Database()
    return g.db


@app.teardown_appcontext
def close_db(_exc):
    db = g.pop('db', None)
    if db is not None:
        db.rollback()   # anything not committed explicitly is discarded
        db.close()


@app.before_request
def csrf_protect():
    if 'csrf' not in session:
        session['csrf'] = secrets.token_hex(24)
    if request.method == 'POST' and request.form.get('csrf') != session['csrf']:
        abort(400, 'توکن امنیتی فرم نامعتبر است؛ صفحه را دوباره بارگذاری کنید.')


@app.after_request
def security_headers(resp):
    resp.headers.setdefault('X-Content-Type-Options', 'nosniff')
    resp.headers.setdefault('X-Frame-Options', 'DENY')
    resp.headers.setdefault('Referrer-Policy', 'same-origin')
    resp.headers.setdefault('Content-Security-Policy', "default-src 'self'; img-src 'self' data:; style-src 'self'; script-src 'self'")
    return resp


@app.context_processor
def template_globals():
    return dict(menu=catalog.MENU, tables=catalog.TABLES, reports=catalog.REPORTS, label=catalog.label,
                procedures_catalog=catalog.PROCEDURES, report_info=catalog.REPORT_INFO)


def normalize(value):
    """Form text -> Python value: trims, Persian/Arabic digits -> ASCII, '' -> None."""
    if value is None:
        return None
    value = value.strip().translate(DIGITS)
    return value or None


def column_value(col, raw):
    value = normalize(raw)
    if value is None:
        return None
    if col.input_type == 'datetime-local':
        return value.replace('T', ' ')
    if col.input_type == 'bit':
        return 1 if value in ('1', 'on', 'true') else 0
    return value


def safe_next(target, fallback):
    if target and target.startswith('/') and not target.startswith('//') and '\\' not in target:
        return target
    return fallback


def require_table(name):
    if name not in catalog.TABLES:
        abort(404)


def pk_columns(cols):
    return [c for c in cols if c.pk]


def pk_from_args(cols, source):
    keys = pk_columns(cols)
    if not keys:
        abort(400)
    values = [normalize(source.get('k_' + c.name)) for c in keys]
    if any(v is None for v in values):
        abort(400)
    return keys, values


def row_key(cols, row_dict):
    return {('k_' + c.name): row_dict[c.name] for c in pk_columns(cols)}


def summarize(result):
    """'ContractNo: 1005، ContractAmount: ...' for the flash message after a procedure."""
    if not result or len(result.rows) != 1:
        return ''
    return '، '.join('%s: %s' % (catalog.label(c), fmt(v, c)) for c, v in zip(result.columns, result.rows[0]))


# ---------------------------------------------------------------- formatting
def to_jalali(gy, gm, gd):
    """Gregorian -> Jalali (Persian) calendar date."""
    days_before = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334]
    gy2 = gy + 1 if gm > 2 else gy
    days = 355666 + 365 * gy + (gy2 + 3) // 4 - (gy2 + 99) // 100 + (gy2 + 399) // 400 + gd + days_before[gm - 1]
    jy = -1595 + 33 * (days // 12053)
    days %= 12053
    jy += 4 * (days // 1461)
    days %= 1461
    if days > 365:
        jy += (days - 1) // 365
        days = (days - 1) % 365
    if days < 186:
        jm, jd = 1 + days // 31, 1 + days % 31
    else:
        jm, jd = 7 + (days - 186) // 30, 1 + (days - 186) % 30
    return jy, jm, jd


@app.template_filter('jalali')
def jalali(value):
    if isinstance(value, (datetime.date, datetime.datetime)):
        return '%04d/%02d/%02d' % to_jalali(value.year, value.month, value.day)
    return ''


@app.template_filter('fmt')
def fmt(value, column=''):
    if value is None:
        return '—'
    if isinstance(value, bool):
        return 'بله' if value else 'خیر'
    if isinstance(value, datetime.datetime):
        return value.strftime('%Y-%m-%d %H:%M')
    if isinstance(value, datetime.date):
        return value.isoformat()
    if isinstance(value, datetime.time):
        return value.strftime('%H:%M')
    if isinstance(value, decimal.Decimal):
        if value == value.to_integral_value() and abs(value) >= 1000:
            return '{:,}'.format(int(value))
        return format(value.normalize(), 'f') if value == value.to_integral_value() else str(value)
    if isinstance(value, int) and column in ('Revenue', 'TotalPaid', 'Amount', 'Salary'):
        return '{:,}'.format(value)
    return str(value)


@app.template_filter('input_value')
def input_value(value, input_type):
    """DB value -> value attribute of an <input>."""
    if value is None:
        return ''
    if input_type == 'datetime-local' and isinstance(value, datetime.datetime):
        return value.strftime('%Y-%m-%dT%H:%M')
    if input_type == 'time' and isinstance(value, datetime.time):
        return value.strftime('%H:%M')
    if isinstance(value, bool):
        return '1' if value else '0'
    if isinstance(value, decimal.Decimal):
        return format(value, 'f')
    return str(value)


def is_date(value):
    return isinstance(value, (datetime.date, datetime.datetime))


app.jinja_env.tests['date'] = is_date


# ---------------------------------------------------------------- dashboard
@app.route('/')
def home():
    db = get_db()
    if meta.exists(db, 'v_ManagementDashboard'):
        stats = db.query('SELECT * FROM dbo.v_ManagementDashboard').dicts()[0]
    else:   # sql/04 not deployed yet: the same figures from the base tables
        stats = db.query("""
            SELECT (SELECT COUNT(*) FROM dbo.Customer) AS Customers, (SELECT COUNT(*) FROM dbo.Parcel) AS Parcels,
                   (SELECT COUNT(*) FROM dbo.Parcel WHERE Status = N'در حال ارسال') AS InTransit,
                   (SELECT COUNT(*) FROM dbo.Parcel WHERE Status = N'تحویل‌شده') AS Delivered, NULL AS DelayedParcels,
                   (SELECT COUNT(*) FROM dbo.Rental WHERE ContractStatus = N'فعال') AS ActiveRentals,
                   (SELECT COUNT(*) FROM dbo.v_OverdueRentals) AS OverdueRentals, (SELECT COUNT(*) FROM dbo.POBox) AS Boxes,
                   (SELECT COUNT(*) FROM dbo.v_AvailableBoxes) AS FreeBoxes,
                   (SELECT ISNULL(SUM(Amount), 0) FROM dbo.Payment WHERE PayStatus = N'موفق') AS Revenue, NULL AS Outstanding,
                   (SELECT COUNT(*) FROM dbo.v_OpenComplaints) AS OpenComplaints, (SELECT COUNT(*) FROM dbo.Employee) AS Employees,
                   (SELECT COUNT(*) FROM dbo.PostOffice) AS Offices""").dicts()[0]

    enhanced = meta.exists(db, 'v_OfficeBoxOccupancy')
    if enhanced:
        occupancy = db.query('SELECT OfficeName, FreeBoxes, RentedBoxes, BrokenBoxes, TotalBoxes, OccupancyPercent '
                             'FROM dbo.v_OfficeBoxOccupancy ORDER BY OfficeName').dicts()
    else:
        occupancy = db.query("""
            SELECT o.OfficeName,
                   SUM(CASE WHEN b.Status = N'آزاد' THEN 1 ELSE 0 END) AS FreeBoxes,
                   SUM(CASE WHEN b.Status = N'اجاره‌شده' THEN 1 ELSE 0 END) AS RentedBoxes,
                   SUM(CASE WHEN b.Status = N'خراب' THEN 1 ELSE 0 END) AS BrokenBoxes,
                   COUNT(b.BoxNo) AS TotalBoxes,
                   CAST(100.0 * SUM(CASE WHEN b.Status = N'اجاره‌شده' THEN 1 ELSE 0 END) / NULLIF(COUNT(b.BoxNo), 0) AS DECIMAL(5,1)) AS OccupancyPercent
            FROM dbo.PostOffice o LEFT JOIN dbo.POBox b ON b.OfficeID = o.OfficeID
            GROUP BY o.OfficeName ORDER BY o.OfficeName""").dicts()
    monthly = []
    if meta.exists(db, 'v_MonthlyRevenue'):
        monthly = list(reversed(db.query('SELECT TOP (6) MonthStart, Revenue, PaymentCount FROM dbo.v_MonthlyRevenue '
                                         'ORDER BY MonthStart DESC').dicts()))
    peak = max([m['Revenue'] for m in monthly] or [0]) or 1
    events = db.query("""
        SELECT TOP (7) t.ParcelID, t.Status, t.EventDate, t.EventTime, t.Location, p.ReceiverName
        FROM dbo.TrackingEvent t JOIN dbo.Parcel p ON p.ParcelID = t.ParcelID
        ORDER BY t.EventDate DESC, t.EventTime DESC, t.EventNo DESC""").dicts()
    complaints = db.query("""
        SELECT TOP (5) c.ComplaintID, c.Subject, c.Priority, c.FollowUpStatus, c.RegisterDate, cu.Name
        FROM dbo.Complaint c JOIN dbo.Customer cu ON cu.CustomerID = c.CustomerID
        WHERE c.FollowUpStatus <> N'بسته'
        ORDER BY CASE c.Priority WHEN N'فوری' THEN 0 WHEN N'مهم' THEN 1 ELSE 2 END, c.RegisterDate""").dicts()
    procs = set(meta.procedures(db))
    quick = [(t, i, p) for t, i, p in catalog.QUICK_ACTIONS if p in procs]
    return render_template('dashboard.html', title='داشبورد', stats=stats, occupancy=occupancy, monthly=monthly,
                           peak=peak, events=events, complaints=complaints, quick=quick, enhanced=enhanced)


# ---------------------------------------------------------------- lists
@app.route('/data/<name>')
def data(name):
    if name not in catalog.TABLES and name not in catalog.REPORTS:
        abort(404)
    db = get_db()
    if not meta.exists(db, name):
        raise DatabaseError('«%s» در پایگاه داده وجود ندارد. فایل sql/02_enhancements.sql را اجرا کنید.'
                            % catalog.REPORTS.get(name, name), 'dbo.' + name, 'missing')
    cols = meta.columns(db, name)
    names = [c.name for c in cols]
    q = normalize(request.args.get('q'))
    sort = request.args.get('sort')
    direction = 'ASC' if request.args.get('dir') == 'asc' else 'DESC'
    try:
        page = max(1, int(request.args.get('page', 1)))
    except ValueError:
        page = 1

    where, params = '', []
    if q:
        parts = []
        for c in cols:
            if c.type in DATE_TYPES:
                parts.append('CONVERT(NVARCHAR(30), %s, 126) LIKE ?' % quote(c.name))
            else:
                parts.append('CAST(%s AS NVARCHAR(4000)) LIKE ?' % quote(c.name))
            params.append('%' + q + '%')
        where = ' WHERE ' + ' OR '.join(parts)
    if sort not in names:
        keys = pk_columns(cols)
        sort = keys[0].name if keys else names[0]
        if not keys:
            direction = 'ASC'
    order = ' ORDER BY %s %s' % (quote(sort), direction)
    source = 'dbo.' + quote(name)
    total = db.scalar('SELECT COUNT(*) FROM ' + source + where, params)
    pages = max(1, math.ceil(total / PAGE_SIZE))
    page = min(page, pages)
    result = db.query('SELECT %s FROM %s%s%s OFFSET ? ROWS FETCH NEXT ? ROWS ONLY'
                      % (', '.join(quote(n) for n in names), source, where, order),
                      params + [(page - 1) * PAGE_SIZE, PAGE_SIZE])
    editable = name in catalog.TABLES
    rows = []
    for row in result.rows:
        row_dict = dict(zip(names, row))
        rows.append(dict(cells=row, key=row_key(cols, row_dict) if editable and pk_columns(cols) else None,
                         values=row_dict))

    def page_url(**changes):
        args = {k: v for k, v in dict(q=q or '', sort=sort, dir=direction.lower(), page=page).items() if v}
        args.update(changes)
        return url_for('data', name=name) + '?' + urlencode(args)

    title = catalog.TABLES.get(name) or catalog.REPORTS[name]
    return render_template('list.html', title=title, name=name, cols=cols, rows=rows, q=q or '', sort=sort,
                           direction=direction.lower(), page=page, pages=pages, total=total, editable=editable,
                           page_url=page_url, is_report=not editable)


# ---------------------------------------------------------------- reports and analytics
@app.route('/reports')
def reports_index():
    db = get_db()
    groups = [(title, icon, [(v, t, d, meta.exists(db, v)) for v, t, d in items])
              for title, icon, items in catalog.REPORT_GROUPS]
    return render_template('reports.html', title='گزارش‌ها', groups=groups)


def chart(db, sql, label_col, value_col, params=None, limit=None):
    """Rows of a view as bars: [{'label', 'value', 'pct', 'row'}], pct relative to the largest value."""
    rows = db.query(sql, params or []).dicts()
    if limit:
        rows = rows[:limit]
    peak = max([abs(r[value_col] or 0) for r in rows] or [0]) or 1
    return [dict(label=r[label_col], value=r[value_col], pct=round(100 * float(abs(r[value_col] or 0)) / float(peak), 1), row=r)
            for r in rows]


@app.route('/analytics')
def analytics():
    db = get_db()
    needed = ['v_ParcelFullDetails', 'v_ParcelServiceUsage', 'v_OfficePerformance', 'v_PaymentMethodStats',
              'v_ComplaintStatistics', 'v_MonthlyParcelStats', 'v_DeliveredParcels', 'v_CustomerActivity', 'v_KeyStatusSummary']
    missing = [v for v in needed if not meta.exists(db, v)]
    if missing:
        raise DatabaseError('برای صفحه تحلیل، فایل sql/04_domains_functions_views_triggers.sql را اجرا کنید (نماهای %s وجود ندارند).'
                            % '، '.join(missing), kind='missing')
    data = dict(
        status=chart(db, 'SELECT Status, COUNT(*) AS ParcelCount FROM dbo.v_ParcelFullDetails GROUP BY Status ORDER BY ParcelCount DESC',
                     'Status', 'ParcelCount'),
        service=chart(db, 'SELECT ServiceType, ParcelCount, TotalPostage FROM dbo.v_ParcelServiceUsage ORDER BY ParcelCount DESC',
                      'ServiceType', 'ParcelCount'),
        offices=chart(db, 'SELECT OfficeName, Revenue, Deliveries, Employees, RevenueRank FROM dbo.v_OfficePerformance '
                          'ORDER BY Revenue DESC', 'OfficeName', 'Revenue'),
        methods=chart(db, 'SELECT Method, SuccessfulAmount, PaymentCount, SuccessRate FROM dbo.v_PaymentMethodStats '
                          'ORDER BY SuccessfulAmount DESC', 'Method', 'SuccessfulAmount'),
        monthly=chart(db, 'SELECT TOP (12) MonthStart, ParcelCount, Delivered FROM dbo.v_MonthlyParcelStats ORDER BY MonthStart DESC',
                      'MonthStart', 'ParcelCount')[::-1],
        complaints=chart(db, 'SELECT Channel + N\' · \' + Priority AS Name, Total, OpenCount, AvgResponseHours '
                             'FROM dbo.v_ComplaintStatistics ORDER BY Total DESC', 'Name', 'Total'),
        customers=chart(db, 'SELECT TOP (8) Name, TotalPaid, ParcelCount, RentalCount FROM dbo.v_CustomerActivity '
                            'ORDER BY TotalPaid DESC', 'Name', 'TotalPaid'),
        keys=db.query('SELECT OfficeName, TotalKeys, WithCustomer, AtOffice, Lost FROM dbo.v_KeyStatusSummary ORDER BY OfficeName').dicts(),
        sla=db.query("""SELECT COUNT(*) AS Delivered, SUM(CASE WHEN SLAResult = N'به‌موقع' THEN 1 ELSE 0 END) AS OnTime,
                               CAST(AVG(DeliveryHours) AS DECIMAL(10,1)) AS AvgHours FROM dbo.v_DeliveredParcels""").dicts()[0],
    )
    sla = data['sla']
    data['sla_pct'] = round(100.0 * (sla['OnTime'] or 0) / sla['Delivered'], 1) if sla['Delivered'] else None
    return render_template('analytics.html', title='تحلیل و نمودارها', **data)


# ---------------------------------------------------------------- add / edit / delete
def form_options(db, cols):
    return {c.name: options(db, c.ref_table) for c in cols if c.ref_table and c.editable}


@app.route('/add/<name>', methods=['GET', 'POST'])
def add(name):
    require_table(name)
    db = get_db()
    cols = [c for c in meta.columns(db, name) if c.editable]
    values = {c.name: normalize(request.args.get(c.name)) for c in cols}
    if request.method == 'POST':
        values = {c.name: column_value(c, request.form.get(c.name)) for c in cols}
        pairs = [(k, v) for k, v in values.items() if v is not None]
        if not pairs:
            flash('هیچ مقداری وارد نشده است.', 'error')
        else:
            try:
                db.execute('INSERT INTO dbo.%s (%s) VALUES (%s)' % (
                    quote(name), ', '.join(quote(k) for k, _ in pairs), ', '.join('?' for _ in pairs)),
                    [v for _, v in pairs])
                db.commit()
                flash('رکورد جدید در «%s» ثبت شد.' % catalog.TABLES[name], 'success')
                return redirect(url_for('data', name=name))
            except DatabaseError as exc:
                db.rollback()
                flash(exc.message, 'error')
    return render_template('form.html', title='ثبت در ' + catalog.TABLES[name], name=name, cols=cols,
                           values=values, opts=form_options(db, cols), mode='add')


@app.route('/edit/<name>', methods=['GET', 'POST'])
def edit(name):
    require_table(name)
    db = get_db()
    all_cols = meta.columns(db, name)
    keys, key_values = pk_from_args(all_cols, request.values)
    where = ' AND '.join('%s = ?' % quote(c.name) for c in keys)
    cols = [c for c in all_cols if c.editable and not c.pk]
    current = db.query('SELECT * FROM dbo.%s WHERE %s' % (quote(name), where), key_values).dicts()
    if not current:
        flash('این رکورد دیگر وجود ندارد.', 'error')
        return redirect(url_for('data', name=name))
    values = current[0]
    if request.method == 'POST':
        values = dict(values)
        values.update({c.name: column_value(c, request.form.get(c.name)) for c in cols})
        if not cols:
            flash('این جدول ستون قابل ویرایشی جز کلید ندارد؛ برای تغییر، رکورد را حذف و دوباره ثبت کنید.', 'error')
        else:
            try:
                db.execute('UPDATE dbo.%s SET %s WHERE %s' % (
                    quote(name), ', '.join('%s = ?' % quote(c.name) for c in cols), where),
                    [values[c.name] for c in cols] + key_values)
                db.commit()
                flash('تغییرات ذخیره شد.', 'success')
                return redirect(url_for('data', name=name))
            except DatabaseError as exc:
                db.rollback()
                flash(exc.message, 'error')
    key = {('k_' + c.name): v for c, v in zip(keys, key_values)}
    return render_template('form.html', title='ویرایش ' + catalog.TABLES[name], name=name, cols=cols,
                           keys=keys, values=values, key=key, opts=form_options(db, cols), mode='edit')


@app.route('/delete/<name>', methods=['POST'])
def delete(name):
    require_table(name)
    db = get_db()
    keys, key_values = pk_from_args(meta.columns(db, name), request.form)
    try:
        count = db.execute('DELETE FROM dbo.%s WHERE %s' % (
            quote(name), ' AND '.join('%s = ?' % quote(c.name) for c in keys)), key_values)
        db.commit()
        flash('رکورد حذف شد.' if count else 'رکوردی برای حذف پیدا نشد.', 'success' if count else 'error')
    except DatabaseError as exc:
        db.rollback()
        flash(exc.message, 'error')
    return redirect(safe_next(request.form.get('next'), url_for('data', name=name)))


# ---------------------------------------------------------------- stored procedures
def procedure_groups(names):
    groups = {g: [] for g in catalog.PROC_GROUPS}
    groups['سایر'] = []
    for n in names:
        group, title, _ = catalog.PROCEDURES.get(n, ('سایر', n, ''))
        groups[group].append((n, title))
    return [(g, items) for g, items in groups.items() if items]


def param_options(db, params):
    return {p.name: options(db, p.ref_table) for p in params if p.ref_table and not p.is_output}


def given(values):
    """Only the parameters that were filled in: an omitted parameter keeps the procedure's default
    (sending NULL would override defaults such as @Months = 12)."""
    return {k: v for k, v in values.items() if v is not None}


def param_value(param, raw):
    value = normalize(raw)
    if value is not None and param.input_type == 'datetime-local':
        value = value.replace('T', ' ')
    if value is not None and param.input_type == 'bit':
        value = 1 if value in ('1', 'on', 'true') else 0
    return value


@app.route('/operations', methods=['GET', 'POST'])
def operations():
    db = get_db()
    names = meta.procedures(db)
    name = request.values.get('name', '')
    params, results, values = [], None, {}
    if name and name not in names:
        abort(404)
    if name:
        params = [p for p in meta.parameters(db, name) if not p.is_output]
        values = {p.name: normalize(request.args.get(p.name)) for p in params}
        if request.method == 'POST':
            values = {p.name: param_value(p, request.form.get(p.name)) for p in params}
            try:
                results = db.call(name, given(values))
                db.commit()
                flash('عملیات «%s» انجام شد.' % catalog.PROCEDURES.get(name, ('', name, ''))[1], 'success')
            except DatabaseError as exc:
                db.rollback()
                flash(exc.message, 'error')
    info = catalog.PROCEDURES.get(name, ('سایر', name, ''))
    return render_template('operations.html', title='عملیات', groups=procedure_groups(names), selected=name,
                           info=info, params=params, values=values, opts=param_options(db, params),
                           results=results)


@app.route('/run/<name>', methods=['POST'])
def run(name):
    """Run a procedure from a small inline form (tracking page) and go back."""
    db = get_db()
    back = safe_next(request.form.get('next'), url_for('home'))
    if name not in meta.procedures(db):
        abort(404)
    params = [p for p in meta.parameters(db, name) if not p.is_output and p.name in request.form]
    values = {p.name: param_value(p, request.form.get(p.name)) for p in params}
    try:
        results = db.call(name, given(values))
        db.commit()
        detail = summarize(results[0]) if results else ''
        flash('عملیات «%s» انجام شد.%s' % (catalog.PROCEDURES.get(name, ('', name, ''))[1],
                                            (' ' + detail) if detail else ''), 'success')
    except DatabaseError as exc:
        db.rollback()
        flash(exc.message, 'error')
    return redirect(back)


# ---------------------------------------------------------------- parcel tracking
@app.route('/track')
def track():
    db = get_db()
    code = normalize(request.args.get('code'))
    parcel = kind = None
    events, complaints, matches = [], [], []
    if code:
        found = db.query('SELECT * FROM dbo.v_ParcelDetails WHERE ParcelID = ?', [code]).dicts()
        if found:
            parcel = found[0]
            letter = db.query('SELECT LetterType, PageCount, EnvelopeSize FROM dbo.Letter WHERE ParcelID = ?', [code]).dicts()
            package = db.query('SELECT Content, Length, Width, Height, IsFragile, PackagingType FROM dbo.Package '
                               'WHERE ParcelID = ?', [code]).dicts()
            kind = ('نامه', letter[0]) if letter else ('بسته', package[0]) if package else None
            events = db.query('SELECT EventNo, EventDate, EventTime, Status, Location, Description '
                              'FROM dbo.TrackingEvent WHERE ParcelID = ? ORDER BY EventNo DESC', [code]).dicts()
            complaints = db.query('SELECT ComplaintID, Subject, FollowUpStatus, Priority FROM dbo.Complaint '
                                  'WHERE ParcelID = ? ORDER BY ComplaintID DESC', [code]).dicts()
        else:
            matches = db.query("""
                SELECT TOP (20) p.ParcelID, p.ReceiverName, c.Name AS SenderName, p.Status, p.SendDate
                FROM dbo.Parcel p JOIN dbo.Customer c ON c.CustomerID = p.SenderID
                WHERE p.ParcelID LIKE ? OR p.ReceiverName LIKE ? OR c.Name LIKE ? OR p.ReceiverPhone LIKE ?
                ORDER BY p.RegisterDate DESC""", ['%' + code + '%'] * 4).dicts()
    recent = [] if code else db.query("""
        SELECT TOP (10) p.ParcelID, p.ReceiverName, p.Status, p.SendDate, c.Name AS SenderName
        FROM dbo.Parcel p JOIN dbo.Customer c ON c.CustomerID = p.SenderID
        ORDER BY p.RegisterDate DESC""").dicts()
    procs = set(meta.procedures(db))
    deliver_opts = {}
    if parcel and parcel['Status'] == 'در حال ارسال':
        deliver_opts = {'MailmanID': options(db, 'Mailman'), 'OfficeID': options(db, 'PostOffice')}
    return render_template('track.html', title='رهگیری مرسوله', code=code or '', parcel=parcel, kind=kind,
                           events=events, complaints=complaints, matches=matches, recent=recent, procs=procs,
                           deliver_opts=deliver_opts)


@app.route('/refresh-metadata', methods=['POST'])
def refresh_metadata():
    meta.clear()
    flash('اطلاعات ساختار پایگاه داده دوباره خوانده می‌شود.', 'success')
    return redirect(safe_next(request.form.get('next'), url_for('home')))


# ---------------------------------------------------------------- errors
@app.errorhandler(DatabaseError)
def database_error(exc):
    status = 503 if exc.kind in ('driver', 'config', 'connection') else 500
    return render_template('error.html', title='خطای پایگاه داده', error=exc), status


@app.errorhandler(400)
@app.errorhandler(404)
def http_error(exc):
    message = exc.description if exc.code == 400 else 'صفحه یا رکورد موردنظر پیدا نشد.'
    return render_template('error.html', title='خطا', error=DatabaseError(message, kind='http')), exc.code


if __name__ == '__main__':
    app.run(host=os.getenv('HOST', '127.0.0.1'), port=int(os.getenv('PORT', '5000')),
            debug=os.getenv('FLASK_DEBUG') == '1')
