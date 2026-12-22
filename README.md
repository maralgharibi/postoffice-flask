# سامانه اداره پست — PostOfficeDB

پروژه درس پایگاه داده پیشرفته: پایگاه داده‌ی SQL Server برای اداره پست (صندوق پستی، قرارداد اجاره، پرداخت، مرسوله و رهگیری، کارکنان، ناوگان و شکایات) همراه با یک رابط کاربری وب سبک با Flask.

قواعد کسب‌وکار در **خود پایگاه داده** اعمال می‌شوند (CHECK، FOREIGN KEY، RULE، تریگر، رویه‌ی ذخیره‌شده و تراکنش). رابط کاربری فقط آن‌ها را صدا می‌زند و پیام خطای فارسی پایگاه داده را نشان می‌دهد.

| بخش | تعداد مستقر و آزموده‌شده |
|---|---|
| جدول | ۲۷ |
| نما (VIEW) | ۵۷ |
| رویه ذخیره‌شده | ۱۱۲ |
| تابع (اسکالر / جدولی درون‌خطی / جدولی چنددستوری) | ۱۳ / ۴ / ۳ |
| تریگر (AFTER / INSTEAD OF) | ۲۶ / ۳ |
| نوع داده کاربر (Alias) + نوع جدولی | ۱۱ + ۱ |
| قاعده (RULE) | ۴ (متصل به ۹ ستون و ۲ نوع) |

جزئیات و جدول انطباق با معیارهای درس: [`docs/compliance.md`](docs/compliance.md).

## ساختار پروژه

```
app.py                Flask: مسیرها، فرم‌ها، CSRF، سربرگ‌های امنیتی، تاریخ شمسی
db.py                 اتصال pyodbc، پارامترها، ترجمه خطاهای SQL Server به فارسی، خواندن ساختار از sys.*
catalog.py            برچسب‌های فارسی، منو، گروه‌بندی گزارش‌ها و رویه‌ها
templates/, static/   رابط کاربری (HTML/CSS/JS بدون فریم‌ورک، راست‌به‌چپ، حالت تیره)
sql/01_schema.sql                          جداول، قیود، نماها و رویه‌های اولیه (طرح ER)
sql/02_enhancements.sql                    ایندکس، SEQUENCE، جدول ممیزی، تریگرها، رویه‌ها و نماهای تکمیلی، نقش‌ها
sql/03_sample_data.sql                     داده نمونه فارسی (فقط روی پایگاه داده خالی اجرا می‌شود)
sql/04_domains_functions_views_triggers.sql نوع‌ها، RULE، توابع، ۳۰ نما، تریگرهای قواعد کسب‌وکار
sql/05_procedures.sql                      ۶۷ رویه: درج، حذف، ویرایش، تراکنش، محاسبه، گزارش و تحلیل
tests/sql/10_database_tests.sql            ۵۲ آزمون پایگاه داده (تریگر، RULE، تراکنش، شمارش اشیا)
tests/smoke_procedures.py                  ۸۴ حالت اجرای رویه‌ها (موفق و ردشده)
tests/test_app.py                          ۲۱ آزمون رابط کاربری روی پایگاه داده واقعی
tools/deploy_sql.py                        اجرای اسکریپت‌ها با تفکیک GO (بدون نیاز به sqlcmd)
docs/                                      مستندات فارسی
```

## پیش‌نیازها

- SQL Server 2019 یا 2022 (هر نسخه‌ای، از جمله Developer/Express یا کانتینر Docker روی سیستم خودتان)
- Python 3.10 یا جدیدتر
- Microsoft ODBC Driver 18 for SQL Server

وابستگی‌های پایتون فقط سه بسته است (`requirements.txt`): Flask، pyodbc و python-dotenv.

## اجرا روی macOS

```bash
# ۱) درایور ODBC (یک بار)
brew tap microsoft/mssql-release https://github.com/Microsoft/homebrew-mssql-release
HOMEBREW_ACCEPT_EULA=Y brew install msodbcsql18

# ۲) محیط پایتون
cd postoffice-flask
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt

# ۳) تنظیمات اتصال
cp .env.example .env        # سپس رمز را در .env بنویسید؛ این فایل در git ثبت نمی‌شود

# ۴) ساخت پایگاه داده (به ترتیب)
.venv/bin/python tools/deploy_sql.py sql/01_schema.sql sql/02_enhancements.sql sql/03_sample_data.sql \
    sql/04_domains_functions_views_triggers.sql sql/05_procedures.sql

# ۵) اجرا
.venv/bin/python app.py      # http://127.0.0.1:5000
```

اگر SQL Server را در Docker اجرا می‌کنید، `SERVER=tcp:127.0.0.1,1433` و کاربر `sa` با رمزی که هنگام ساخت کانتینر داده‌اید را در `.env` بنویسید.

## اجرا روی Linux (Ubuntu)

```bash
curl -fsSL https://packages.microsoft.com/keys/microsoft.asc | sudo gpg --dearmor -o /usr/share/keyrings/microsoft-prod.gpg
echo "deb [arch=amd64 signed-by=/usr/share/keyrings/microsoft-prod.gpg] https://packages.microsoft.com/ubuntu/24.04/prod noble main" \
  | sudo tee /etc/apt/sources.list.d/mssql-release.list
sudo apt-get update && sudo ACCEPT_EULA=Y apt-get install -y msodbcsql18 unixodbc
```

باقی مراحل مانند macOS است.

## اجرا روی Windows

درایور ODBC 18 را از سایت مایکروسافت نصب کنید، در `.env` از گزینه `Trusted_Connection=yes` استفاده کنید (نمونه در `.env.example`) و دستورات بالا را با `.venv\Scripts\python` اجرا کنید. اسکریپت‌ها را می‌توانید در SSMS هم به همان ترتیب اجرا کنید.

## پایگاه داده روی سیستم شخصی، برنامه روی سرور (تونل SSH)

وقتی SQL Server روی لپ‌تاپ است و برنامه روی سرور اجرا می‌شود، از روی لپ‌تاپ یک تونل دوطرفه بسازید:

```bash
ssh -R 1433:127.0.0.1:1433 -L 5000:127.0.0.1:5000 user@server
```

- `-R 1433` پورت SQL Server لپ‌تاپ را روی `127.0.0.1:1433` سرور در دسترس می‌گذارد (در `.env` سرور: `SERVER=tcp:127.0.0.1,1433`).
- `-L 5000` رابط کاربری سرور را روی `http://localhost:5000` لپ‌تاپ باز می‌کند.

هر دو سرویس فقط روی 127.0.0.1 گوش می‌دهند و به اینترنت باز نیستند.

## آزمون‌ها

```bash
.venv/bin/python tools/deploy_sql.py --show tests/sql/10_database_tests.sql   # ۵۲ آزمون پایگاه داده
.venv/bin/python tests/smoke_procedures.py                                    # ۸۴ حالت رویه‌ها
.venv/bin/python -m unittest discover -s tests -v                             # ۲۱ آزمون رابط کاربری
```

همه آزمون‌ها داخل تراکنشی اجرا می‌شوند که در پایان برگردانده می‌شود؛ داده‌ها تغییر نمی‌کنند. آزمون فایل `tests/sql/10_database_tests.sql` را در SSMS هم می‌توان اجرا کرد.

## امنیت

- رمز و رشته اتصال فقط در `.env` (در `.gitignore`) قرار دارد؛ در کد هیچ رمزی نیست.
- همه پرس‌وجوها پارامتری‌اند؛ نام جدول و ستون فقط از فهرست سفید (کاتالوگ سیستم) پذیرفته می‌شود.
- فرم‌ها توکن CSRF دارند؛ سیاست CSP اسکریپت و استایل درون‌خطی را ممنوع می‌کند.
- اسکریپت‌های SQL قابل اجرای مجددند و هیچ جدول یا داده‌ای را حذف نمی‌کنند.

## مستندات

- [`docs/architecture.md`](docs/architecture.md) — معماری، جداول، روابط و نمودار ER
- [`docs/database_objects.md`](docs/database_objects.md) — نوع‌ها، RULE، توابع، نماها، رویه‌ها، تریگرها، ایندکس‌ها و پرس‌وجوهای پیشرفته
- [`docs/transactions.md`](docs/transactions.md) — تراکنش‌ها و ACID
- [`docs/demo_scenario.md`](docs/demo_scenario.md) — سناریوی نمایش پروژه
- [`docs/compliance.md`](docs/compliance.md) — جدول انطباق با معیارهای درس
