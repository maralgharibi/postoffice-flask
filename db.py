"""Database access for the PostOfficeDB web UI.

- One connection per request (pyodbc), always parameterised SQL.
- Identifiers are never taken from the user directly: they are checked
  against the database catalog / the app's whitelist first.
- SQL Server errors are turned into short Persian messages.
- Column and parameter metadata is read from sys.* views and cached.
"""
import os
import re
import threading
from dataclasses import dataclass, field

import catalog

try:
    import pyodbc
    _IMPORT_ERROR = None
except ImportError as exc:  # e.g. unixODBC / ODBC driver not installed
    pyodbc = None
    _IMPORT_ERROR = exc

DEFAULT_CONNECTION = ('DRIVER={ODBC Driver 18 for SQL Server};SERVER=localhost;DATABASE=PostOfficeDB;'
                      'Trusted_Connection=yes;TrustServerCertificate=yes;')
IDENT = re.compile(r'[A-Za-z_][A-Za-z_0-9]*\Z')


class DatabaseError(Exception):
    """An error to show to the user: `message` is Persian, `detail` is SQL Server's text."""

    def __init__(self, message, detail='', kind='database', number=None):
        super().__init__(message)
        self.message = message
        self.detail = detail
        self.kind = kind          # driver | config | connection | database | missing
        self.number = number


def quote(name):
    """[name] for a validated identifier."""
    if not isinstance(name, str) or not IDENT.match(name):
        raise ValueError('invalid identifier')
    return '[' + name + ']'


# ---------------------------------------------------------------- errors
_VENDOR = re.compile(r'\[[^\]]*\]')
_TAIL = re.compile(r'\s*\(\d+\)\s*(\(SQL\w+\))?\s*$')
_NUMBER = re.compile(r'\((\d+)\)\s*\(SQL')


def _clean(raw):
    first = raw.split('; [')[0]
    text = _VENDOR.sub('', first)
    text = _TAIL.sub('', text)
    return re.sub(r'\s*\(SQL\w+\)', '', text).strip()


def _quoted(pattern, text):
    match = re.search(pattern, text)
    return match.group(1) if match else ''


def translate(exc):
    """pyodbc.Error -> DatabaseError with a Persian explanation."""
    args = getattr(exc, 'args', ())
    sqlstate = args[0] if args and isinstance(args[0], str) else ''
    raw = args[1] if len(args) > 1 and isinstance(args[1], str) else str(exc)
    match = _NUMBER.search(raw)
    number = int(match.group(1)) if match else None
    text = _clean(raw)

    if number and 50000 <= number < 60000:              # THROW from our triggers / procedures
        return DatabaseError(text, text, 'database', number)
    if number == 547:
        constraint = _quoted(r'constraint "([^"]+)"', text)
        column = _quoted(r"column '([^']+)'", text)
        table = _quoted(r'table "dbo\.([^"]+)"', text)
        if 'REFERENCE constraint' in text:
            msg = 'این رکورد در «%s» استفاده شده است؛ ابتدا رکوردهای وابسته را حذف یا اصلاح کنید.' % catalog.TABLES.get(table, table)
        elif 'FOREIGN KEY' in text:
            msg = 'مقدار انتخاب‌شده برای «%s» در «%s» وجود ندارد.' % (catalog.label(column), catalog.TABLES.get(table, table))
        else:
            msg = 'مقدار واردشده با قاعده «%s» سازگار نیست. محدوده یا قالب مقدار را بررسی کنید.' % constraint
        return DatabaseError(msg, text, 'database', number)
    if number in (2627, 2601):
        value = _quoted(r'duplicate key value is \((.*)\)', text)
        return DatabaseError('رکوردی با همین مقدار%s از قبل وجود دارد.' % (' (%s)' % value if value else ''), text, 'database', number)
    if number == 515:
        column = _quoted(r"column '([^']+)'", text)
        return DatabaseError('فیلد «%s» الزامی است.' % catalog.label(column), text, 'database', number)
    if number in (8152, 2628):
        return DatabaseError('طول مقدار واردشده بیشتر از حد مجاز ستون است.', text, 'database', number)
    if number in (241, 242, 245, 248, 8114, 8115, 8169, 295, 220, 232):
        return DatabaseError('قالب یکی از مقادیر درست نیست (عدد، تاریخ YYYY-MM-DD یا ساعت HH:MM).', text, 'database', number)
    if number in (201, 8144, 8145):
        return DatabaseError('یکی از پارامترهای الزامی خالی است: %s' % text, text, 'database', number)
    if number in (208, 2812):
        return DatabaseError('این شیء در پایگاه داده نیست. اسکریپت‌های پوشه sql را به ترتیب اجرا کرده‌اید؟', text, 'missing', number)
    if number in (229, 230, 262):
        return DatabaseError('کاربر پایگاه داده اجازه این کار را ندارد.', text, 'database', number)
    if number == 18456 or sqlstate == '28000':
        return DatabaseError('ورود به SQL Server ناموفق بود؛ نام کاربری و رمز در DB_CONNECTION را بررسی کنید.', text, 'connection', number)
    if number == 4060:
        return DatabaseError('پایگاه داده PostOfficeDB پیدا نشد یا کاربر به آن دسترسی ندارد.', text, 'connection', number)
    if sqlstate == 'IM002':
        return DatabaseError('درایور ODBC نام‌برده در DB_CONNECTION نصب نیست.', text, 'driver', number)
    if sqlstate in ('08001', '08S01', 'HYT00', 'HYT01'):
        return DatabaseError('اتصال به SQL Server برقرار نشد. روشن بودن سرور، آدرس و پورت را بررسی کنید.', text, 'connection', number)
    return DatabaseError('خطای پایگاه داده: ' + text, text, 'database', number)


# ---------------------------------------------------------------- connection
def connect():
    if pyodbc is None:
        raise DatabaseError('کتابخانه pyodbc بارگذاری نشد. unixODBC و Microsoft ODBC Driver 18 را نصب کنید.',
                            str(_IMPORT_ERROR), 'driver')
    conn_str = os.getenv('DB_CONNECTION') or DEFAULT_CONNECTION
    try:
        conn = pyodbc.connect(conn_str, timeout=int(os.getenv('DB_LOGIN_TIMEOUT', '5')), autocommit=False)
    except pyodbc.Error as exc:
        raise translate(exc) from None
    conn.timeout = int(os.getenv('DB_QUERY_TIMEOUT', '30'))
    return conn


@dataclass
class Result:
    columns: list
    rows: list

    def dicts(self):
        return [dict(zip(self.columns, row)) for row in self.rows]


class Database:
    """Thin wrapper; every method turns driver errors into DatabaseError."""

    def __init__(self, conn=None):
        self.conn = conn or connect()

    def _cursor(self, sql, params):
        try:
            cur = self.conn.cursor()
            cur.execute(sql, *params) if params else cur.execute(sql)
            return cur
        except Exception as exc:
            raise self._wrap(exc) from None

    @staticmethod
    def _wrap(exc):
        if pyodbc is not None and isinstance(exc, pyodbc.Error):
            return translate(exc)
        if isinstance(exc, DatabaseError):
            return exc
        raise exc

    def query(self, sql, params=()):
        cur = self._cursor(sql, params)
        try:
            while cur.description is None and cur.nextset():
                pass
            if cur.description is None:
                return Result([], [])
            return Result([d[0] for d in cur.description], [tuple(r) for r in cur.fetchall()])
        except Exception as exc:
            raise self._wrap(exc) from None

    def scalar(self, sql, params=()):
        result = self.query(sql, params)
        return result.rows[0][0] if result.rows else None

    def execute(self, sql, params=()):
        cur = self._cursor(sql, params)
        return cur.rowcount

    def call(self, procedure, values):
        """EXEC dbo.proc @A=?, @B=? ... ; returns every result set."""
        names = list(values)
        sql = 'EXEC dbo.' + quote(procedure)
        if names:
            sql += ' ' + ', '.join('@%s = ?' % quote(n)[1:-1] for n in names)
        cur = self._cursor(sql, [values[n] for n in names])
        results = []
        try:
            while True:
                if cur.description is not None:
                    results.append(Result([d[0] for d in cur.description], [tuple(r) for r in cur.fetchall()]))
                if not cur.nextset():
                    break
        except Exception as exc:
            raise self._wrap(exc) from None
        return results

    def commit(self):
        try:
            self.conn.commit()
        except Exception as exc:
            raise self._wrap(exc) from None

    def rollback(self):
        try:
            self.conn.rollback()
        except Exception:
            pass

    def close(self):
        try:
            self.conn.close()
        except Exception:
            pass


# ---------------------------------------------------------------- metadata
_ENUM_PART = re.compile(r"^\[(\w+)\]\s*=\s*N?'((?:[^']|'')*)'$")


def parse_enum(definition):
    """CHECK definition -> (column, [values]) when it only lists allowed values.

    SQL Server stores  Status IN (N'a', N'b')  as  ([Status]=N'a' OR [Status]=N'b').
    """
    text = definition.strip()
    while text.startswith('(') and text.endswith(')') and _balanced(text[1:-1]):
        text = text[1:-1].strip()
    parts = [p.strip() for p in re.split(r'\s+OR\s+', text)]
    column, values = None, []
    for part in parts:
        while part.startswith('(') and part.endswith(')'):
            part = part[1:-1].strip()
        match = _ENUM_PART.match(part)
        if not match or (column and match.group(1) != column):
            return None
        column = match.group(1)
        values.append(match.group(2).replace("''", "'"))
    return (column, values) if column and len(values) > 1 else None


def _balanced(text):
    depth = 0
    for ch in text:
        depth += ch == '('
        depth -= ch == ')'
        if depth < 0:
            return False
    return depth == 0


@dataclass
class Column:
    name: str
    type: str
    max_length: int = 0
    precision: int = 0
    scale: int = 0
    nullable: bool = True
    identity: bool = False
    computed: bool = False
    default: str = None
    pk: bool = False
    ref_table: str = None
    choices: list = field(default_factory=list)

    @property
    def label(self):
        return catalog.label(self.name)

    @property
    def editable(self):
        return not self.identity and not self.computed

    @property
    def required(self):
        return not self.nullable and self.default is None and not self.identity and not self.computed

    @property
    def input_type(self):
        t = self.type
        if t == 'date':
            return 'date'
        if t == 'time':
            return 'time'
        if t in ('datetime', 'datetime2', 'smalldatetime', 'datetimeoffset'):
            return 'datetime-local'
        if t in ('int', 'smallint', 'tinyint', 'bigint', 'decimal', 'numeric', 'float', 'real', 'money'):
            return 'number'
        if t == 'bit':
            return 'bit'
        if t in ('nvarchar', 'varchar', 'nchar', 'char') and self.max_length == -1:
            return 'textarea'
        return 'text'

    @property
    def step(self):
        if self.type in ('decimal', 'numeric') and self.scale:
            return '0.' + '0' * (self.scale - 1) + '1'
        if self.type in ('float', 'real', 'money'):
            return 'any'
        return '1'

    @property
    def maxlength(self):
        if self.type in ('nvarchar', 'nchar') and self.max_length > 0:
            return self.max_length // 2
        if self.type in ('varchar', 'char') and self.max_length > 0:
            return self.max_length
        return None

    @property
    def is_money(self):
        return self.type in ('decimal', 'numeric', 'money') and self.scale == 0


@dataclass
class Parameter:
    name: str
    type: str
    max_length: int = 0
    is_output: bool = False
    ref_table: str = None
    choices: list = field(default_factory=list)

    @property
    def label(self):
        return catalog.label(self.name)

    @property
    def input_type(self):
        return Column(self.name, self.type, self.max_length).input_type


_COLUMNS_SQL = """
SELECT c.name, TYPE_NAME(c.system_type_id), c.max_length, c.precision, c.scale,
       c.is_nullable, c.is_identity, c.is_computed, dc.definition,
       CASE WHEN EXISTS (SELECT 1 FROM sys.index_columns ic
                         JOIN sys.indexes i ON i.object_id = ic.object_id AND i.index_id = ic.index_id
                         WHERE i.is_primary_key = 1 AND ic.object_id = c.object_id AND ic.column_id = c.column_id)
            THEN 1 ELSE 0 END
FROM sys.columns c
LEFT JOIN sys.default_constraints dc ON dc.object_id = c.default_object_id
WHERE c.object_id = OBJECT_ID(?)
ORDER BY c.column_id"""
_FK_SQL = """
SELECT COL_NAME(fkc.parent_object_id, fkc.parent_column_id), OBJECT_NAME(fkc.referenced_object_id),
       (SELECT COUNT(*) FROM sys.foreign_key_columns x WHERE x.constraint_object_id = fkc.constraint_object_id)
FROM sys.foreign_key_columns fkc
WHERE fkc.parent_object_id = OBJECT_ID(?)"""
_CHECK_SQL = "SELECT definition FROM sys.check_constraints WHERE parent_object_id = OBJECT_ID(?)"
_PARAMS_SQL = """
SELECT SUBSTRING(p.name, 2, 128), TYPE_NAME(p.system_type_id), p.max_length, p.is_output
FROM sys.parameters p
WHERE p.object_id = OBJECT_ID(?) AND p.parameter_id > 0
ORDER BY p.parameter_id"""


class Metadata:
    """Catalog information, cached for the life of the process (schema changes rarely).
    Call clear() (or restart the app) after running a new SQL script."""

    def __init__(self):
        self._lock = threading.Lock()
        self._cache = {}

    def clear(self):
        with self._lock:
            self._cache.clear()

    def _get(self, key, loader):
        with self._lock:
            if key in self._cache:
                return self._cache[key]
        value = loader()
        with self._lock:
            self._cache[key] = value
        return value

    def exists(self, db, name):
        return self._get(('exists', name), lambda: db.scalar('SELECT OBJECT_ID(?)', ['dbo.' + name]) is not None)

    def columns(self, db, name):
        def load():
            full = 'dbo.' + name
            cols = [Column(r[0], r[1], r[2], r[3], r[4], bool(r[5]), bool(r[6]), bool(r[7]), r[8], bool(r[9]))
                    for r in db.query(_COLUMNS_SQL, [full]).rows]
            by_name = {c.name: c for c in cols}
            for col_name, ref, ncols in db.query(_FK_SQL, [full]).rows:
                if ncols == 1 and col_name in by_name and ref in catalog.OPTION_QUERIES:
                    by_name[col_name].ref_table = ref
            for (definition,) in db.query(_CHECK_SQL, [full]).rows:
                parsed = parse_enum(definition or '')
                if parsed and parsed[0] in by_name:
                    by_name[parsed[0]].choices = parsed[1]
            return cols
        return self._get(('columns', name), load)

    def procedures(self, db):
        return self._get(('procedures',), lambda: [r[0] for r in db.query(
            "SELECT name FROM sys.procedures WHERE schema_id = SCHEMA_ID('dbo') AND name LIKE 'usp[_]%' ORDER BY name").rows])

    def parameters(self, db, procedure):
        def load():
            params = [Parameter(r[0], r[1], r[2], bool(r[3])) for r in db.query(_PARAMS_SQL, ['dbo.' + procedure]).rows]
            for p in params:
                key = (procedure, p.name)
                p.ref_table = catalog.PROC_PARAM_REF[key] if key in catalog.PROC_PARAM_REF else catalog.PARAM_REF.get(p.name)
                if key in catalog.PROC_PARAM_CHOICES:
                    p.choices = catalog.PROC_PARAM_CHOICES[key]
                else:
                    source = catalog.PROC_PARAM_CHOICES_FROM.get(key) or catalog.PARAM_CHOICES_FROM.get(p.name)
                    if source and self.exists(db, source[0]):
                        col = next((c for c in self.columns(db, source[0]) if c.name == source[1]), None)
                        p.choices = col.choices if col else []
            return params
        return self._get(('params', procedure), load)


def options(db, table, limit=500):
    """(value, text) pairs for a dropdown. Not cached: data changes."""
    sql = catalog.OPTION_QUERIES[table]
    sql = sql.replace('SELECT ', 'SELECT TOP (%d) ' % int(limit), 1)
    return [(row[0], row[1]) for row in db.query(sql).rows]
