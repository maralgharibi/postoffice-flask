# معماری و طراحی پایگاه داده

## معماری کلی

```mermaid
flowchart LR
  U[مرورگر] -- HTTP (CSRF, CSP) --> F[Flask: app.py]
  F -- قالب‌ها --> T[templates + static]
  F -- pyodbc پارامتری --> D[(SQL Server: PostOfficeDB)]
  F -. خواندن ساختار .-> S[sys.columns / sys.parameters / CHECK]
  D --- R[قیود، RULE، نوع‌ها]
  D --- G[تریگرها و ممیزی JSON]
  D --- P[رویه‌ها و تراکنش‌ها]
  D --- V[نماها و توابع]
```

- **لایه داده (SQL Server):** همه قواعد کسب‌وکار اینجا هستند. هر مسیری که داده را تغییر دهد (رابط کاربری، SSMS، اسکریپت) همان قواعد را می‌بیند.
- **لایه برنامه (Flask):** فرم‌ها از روی ساختار پایگاه داده ساخته می‌شوند: نوع ستون، طول، الزامی بودن، کلید خارجی (فهرست کشویی) و مقادیر مجاز CHECK (فهرست انتخاب). رویه‌ها با پارامترهای نام‌دار و نوع‌دار اجرا می‌شوند و همه جدول‌های خروجی نمایش داده می‌شوند.
- **ترجمه خطا:** `db.translate()` شماره خطای SQL Server را به پیام فارسی تبدیل می‌کند. خطاهای ۵۰۰۰۰ تا ۵۹۹۹۹ (THROW تریگرها و رویه‌ها) همان پیام فارسی پایگاه داده‌اند. خطاهای ۵۴۷ (کلید خارجی/CHECK)، ۲۶۲۷/۲۶۰۱ (تکراری)، ۵۱۵ (NULL)، ۵۱۳ (RULE) و خطاهای اتصال پیام توضیحی دارند.

## موجودیت‌ها و جداول

| جدول | کلید اصلی | توضیح |
|---|---|---|
| `Province` | ProvinceName | استان |
| `Region` | RegionID | منطقه پستی یک استان |
| `PostalAddress` | PostalCode | آدرس پستی (کد پستی ۱۰ رقمی) |
| `PostOffice` | OfficeID | اداره پست: نوع، ساعت کار، ظرفیت صندوق، مدیر |
| `PostOffice_Phone` | OfficeID, Phone | تلفن‌های اداره (صفت چندمقداری) |
| `Employee` | EmpID | کارمند: کد ملی، حقوق، اداره، سرپرست (رابطه بازگشتی) |
| `Employee_Phone` | EmpID, Phone | تلفن‌های کارمند |
| `Manager`, `Clerk`, `Mailman` | EmpID | زیرنوع‌های کارمند (تخصص) |
| `VehicleModel`, `Vehicle` | Model / PlateNo | مدل و خودروی ناوگان |
| `Customer` | CustomerID | مشتری (حقیقی یا حقوقی) |
| `IndividualCustomer`, `OrganizationCustomer` | CustomerID | زیرنوع‌های مجزای مشتری |
| `Customer_Phone` | CustomerID, Phone | تلفن‌های مشتری |
| `Tariff` | TariffID | تعرفه سالانه هر اندازه صندوق با بازه اعتبار |
| `POBox` | OfficeID, BoxNo | صندوق پستی (موجودیت ضعیف وابسته به اداره) |
| `BoxKey` | OfficeID, BoxNo, KeyNo | کلیدهای هر صندوق (موجودیت ضعیف وابسته به صندوق) |
| `Rental` | ContractNo | قرارداد اجاره صندوق: مشتری، صندوق، متصدی، بازه، مبلغ، وضعیت |
| `Payment` | TrackingCode | پرداخت (قسط) قرارداد |
| `Parcel` | ParcelID | مرسوله: فرستنده، گیرنده، وزن، سرویس، اولویت، وضعیت، تحویل |
| `Letter`, `Package` | ParcelID | زیرنوع‌های مجزای مرسوله |
| `TrackingEvent` | ParcelID, EventNo | رویدادهای رهگیری (فقط افزودنی) |
| `Complaint` | ComplaintID | شکایت مشتری، در صورت نیاز درباره یک مرسوله |
| `AuditLog` | AuditID | ممیزی تغییرات (JSON) — افزوده در `02_enhancements.sql` |

## نمودار ER (کلیدهای خارجی واقعی پایگاه داده)

```mermaid
erDiagram
  Province ||--o{ Region : "دارد"
  Region ||--o{ PostOffice : "شامل"
  PostalAddress ||--o{ PostOffice : "آدرس"
  PostalAddress ||--o{ Employee : "آدرس"
  PostalAddress ||--o{ Customer : "آدرس"
  PostalAddress ||--o{ Parcel : "مقصد"
  PostOffice ||--o{ PostOffice_Phone : "تلفن"
  PostOffice ||--o{ Employee : "کار می‌کند"
  PostOffice ||--o{ POBox : "دارد"
  Manager ||--o| PostOffice : "مدیریت"
  Employee ||--o{ Employee : "سرپرستی"
  Employee ||--o{ Employee_Phone : "تلفن"
  Employee ||--o| Manager : "زیرنوع"
  Employee ||--o| Clerk : "زیرنوع"
  Employee ||--o| Mailman : "زیرنوع"
  VehicleModel ||--o{ Vehicle : "مدل"
  Vehicle |o--o| Mailman : "تحویل"
  Customer ||--o{ Customer_Phone : "تلفن"
  Customer ||--o| IndividualCustomer : "زیرنوع"
  Customer ||--o| OrganizationCustomer : "زیرنوع"
  Tariff ||--o{ POBox : "تعرفه"
  POBox ||--o{ BoxKey : "کلید"
  POBox ||--o{ Rental : "اجاره"
  Customer ||--o{ Rental : "اجاره می‌کند"
  Clerk ||--o{ Rental : "ثبت می‌کند"
  Rental ||--o{ Payment : "پرداخت"
  Customer ||--o{ Parcel : "فرستنده"
  Mailman ||--o{ Parcel : "تحویل"
  POBox ||--o{ Parcel : "صندوق مقصد"
  Parcel ||--o| Letter : "زیرنوع"
  Parcel ||--o| Package : "زیرنوع"
  Parcel ||--o{ TrackingEvent : "رهگیری"
  Customer ||--o{ Complaint : "ثبت می‌کند"
  Parcel ||--o{ Complaint : "درباره"
```

### نکات طراحی

- **تخصص و تعمیم:**
  - کارمند ← مدیر / متصدی / نامه‌رسان (همپوشان و جزئی).
  - مشتری ← حقیقی / حقوقی (مجزا و کامل).
  - مرسوله ← نامه / بسته (مجزا و کامل).
  - کلید خارجی به‌تنهایی «مجزا بودن» زیرنوع‌ها را تضمین نمی‌کند. این کار با تریگرهای `tr_Individual_Type`، `tr_Organization_Type`، `tr_Customer_Type`، `tr_Letter_Disjoint` و `tr_Package_Disjoint` انجام می‌شود.
- **موجودیت ضعیف:** `POBox` (کلید مرکب OfficeID+BoxNo) و `BoxKey` (OfficeID+BoxNo+KeyNo).
- **صفت چندمقداری:** تلفن‌ها در جداول `*_Phone`.
- **رابطه بازگشتی:** `Employee.SupervisorID`. چرخه سرپرستی با تریگر `tr_Employee_Validate` منع می‌شود (CTE بازگشتی).
- **حذف آبشاری:**
  - فقط برای داده‌های وابسته محض (تلفن‌ها، زیرنوع‌ها، کلیدها، رویدادهای رهگیری) CASCADE تعریف شده است.
  - داده‌های تاریخی (قرارداد، پرداخت، مرسوله) با NO ACTION و تریگرهای INSTEAD OF محافظت می‌شوند.
- **یک قرارداد فعال برای هر صندوق:** ایندکس یکتای فیلترشده `UX_Rental_ActiveBox` روی `Rental(OfficeID, BoxNo) WHERE ContractStatus = N'فعال'`.
- **نرمال‌سازی:** جداول در سطح 3NF هستند.
  - مقادیر محاسبه‌شده (مانده قرارداد، هزینه پستی، سن، مهلت تحویل) ذخیره نمی‌شوند.
  - این مقادیر با توابع و نماها محاسبه می‌شوند تا ناسازگاری پیش نیاید.
- **کالیشن:** `Persian_100_CI_AI` (جستجوی فارسی بدون حساسیت به اعراب و حروف).
