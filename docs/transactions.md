# تراکنش‌ها و خواص ACID

## الگوی پیاده‌سازی

همه رویه‌هایی که بیش از یک دستور تغییر داده دارند، از یک الگوی واحد پیروی می‌کنند:

```sql
CREATE OR ALTER PROCEDURE dbo.usp_OpenBoxRental ...
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;              -- هر خطای زمان اجرا تراکنش را غیرقابل‌ادامه (doomed) می‌کند
    -- اعتبارسنجی پیش از شروع تراکنش، با پیام روشن
    IF ... THROW 50538, N'این صندوق آزاد نیست (اجاره‌شده یا خراب).', 1;
    BEGIN TRY
        BEGIN TRAN;
        INSERT dbo.Rental ...;      -- ۱) قرارداد (تریگر tr_Rental_Validate)
        UPDATE dbo.BoxKey ...;      -- ۲) تحویل کلید (تریگر tr_BoxKey_Rules)، با قفل UPDLOCK
        INSERT dbo.Payment ...;     -- ۳) پرداخت اول (تریگر tr_Payment_Validate)
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;   -- 1 = قابل‌ادامه، -1 = doomed؛ در هر دو حالت برمی‌گردد
        THROW;                           -- خطای اصلی (شماره و پیام) به فراخواننده می‌رسد
    END CATCH;
END;
```

۱۸ رویه از این الگو استفاده می‌کنند. برخی از آن‌ها:
- `usp_OpenBoxRental`، `usp_RenewRental`، `usp_MoveRentalToBox`، `usp_CancelRentalWithSettlement`
- `usp_ProcessDelivery`، `usp_HireEmployee`، `usp_TransferEmployee`، `usp_DeleteCustomer`
- `usp_ReportLostKey`، `usp_CreateTariff`، `usp_AddPOBoxes`، `usp_BulkDispatchParcels`
- `usp_RegisterParcel`، `usp_RegisterPayment`

### نقطه ذخیره (SAVEPOINT)

`usp_DailyClosing` سه کار مستقل را داخل یک تراکنش انجام می‌دهد. هر کار با `SAVE TRANSACTION stepN` شروع می‌شود:
- اگر یک مرحله خطا دهد و تراکنش هنوز قابل‌ادامه باشد (`XACT_STATE() = 1`)، فقط همان مرحله با `ROLLBACK TRANSACTION stepN` برمی‌گردد و بقیه مراحل ثبت می‌شوند.
- اگر تراکنش doomed شود (`-1`)، کل تراکنش برمی‌گردد و خطا اعلام می‌شود.
- نتیجه هر مرحله به‌صورت جدول برگردانده می‌شود.

به همین دلیل این رویه عمداً `XACT_ABORT` را روشن نمی‌کند.

### هم‌روندی

- کلید یدک با `WITH (UPDLOCK)` انتخاب می‌شود. دو تراکنش هم‌زمان نمی‌توانند یک کلید را به دو مشتری بدهند.
- ایندکس یکتای فیلترشده `UX_Rental_ActiveBox` حتی در شرایط رقابتی، دو قرارداد فعال روی یک صندوق را رد می‌کند (خطای ۲۶۰۱).

## خواص ACID در این پروژه

| خاصیت | چگونه تأمین شده | آزمون |
|---|---|---|
| **اتمی بودن (Atomicity)** | `BEGIN TRAN … COMMIT` + `ROLLBACK` در CATCH؛ خطای تریگر کل دستور را برمی‌گرداند | آزمون ۴۴: خطای مرحله پرداخت در `usp_OpenBoxRental` قرارداد و کلید را هم برمی‌گرداند. آزمون ۴۵: خطای RULE روی تلفن، سطر کارمند را هم برمی‌گرداند. آزمون ۳۷: UPDATE چندسطری با یک سطر نامعتبر هیچ سطری را تغییر نمی‌دهد |
| **سازگاری (Consistency)** | قیود CHECK، FK، UNIQUE، RULE و ۲۹ تریگر قواعد کسب‌وکار؛ هیچ تراکنشی پایگاه داده را در حالت نامعتبر رها نمی‌کند | آزمون‌های ۱ تا ۳۴ |
| **جداسازی (Isolation)** | سطح پیش‌فرض READ COMMITTED؛ `UPDLOCK` برای انتخاب کلید؛ ایندکس یکتای فیلترشده برای صندوق | — (آزمون هم‌روندی خودکار نوشته نشده است) |
| **ماندگاری (Durability)** | با COMMIT، لاگ تراکنش SQL Server روی دیسک نوشته می‌شود | — (ویژگی موتور پایگاه داده) |

## آزمون موفقیت و برگشت

فایل `tests/sql/10_database_tests.sql`:

| آزمون | انتظار | نتیجه |
|---|---|---|
| ۴۱: `usp_OpenBoxRental` موفق | قرارداد فعال + کلید نزد مشتری + پرداخت ۱٬۰۰۰٬۰۰۰ + صندوق «اجاره‌شده» | PASS |
| ۴۲: SAVEPOINT | `ROLLBACK TRANSACTION before_second` فقط تغییر دوم را برمی‌گرداند و تراکنش بیرونی باز می‌ماند | PASS |
| ۴۳: `usp_BulkDispatchParcels` | دو مرسوله ارسال و دو کد (ارسال‌شده و ناموجود) گزارش می‌شوند | PASS |
| ۴۴: برگشت `usp_OpenBoxRental` | خطای ۵۰۱۰۹ و تعداد قرارداد، کلید و وضعیت صندوق بدون تغییر | PASS |
| ۴۵: برگشت `usp_HireEmployee` | خطای ۵۱۳ (RULE) و تعداد کارمندان بدون تغییر | PASS |
| ۴۶: `usp_DailyClosing` | سه مرحله موفق و هیچ قرارداد فعال سررسیدگذشته‌ای باقی نمانده | PASS |

آزمون‌های ۴۴ و ۴۵ عمداً بدون تراکنش بیرونی اجرا می‌شوند. هدفشان نشان دادن این است که خود رویه برگشت را انجام می‌دهد.

## تراکنش در لایه برنامه

- اتصال Flask با `autocommit=False` کار می‌کند و پس از موفقیت هر عملیات `commit()` و در صورت خطا `rollback()` می‌شود.
- در پایان هر درخواست، هر کار ثبت‌نشده‌ای برگردانده می‌شود (`teardown_appcontext`).
- `COMMIT` داخل رویه فقط شمارنده تراکنش تودرتو را کم می‌کند. ثبت نهایی با commit برنامه انجام می‌شود.
