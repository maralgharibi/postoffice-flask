-- PostOfficeDB SAMPLE DATA for demonstration and testing (not real people or companies).
-- Run after sql/01_schema.sql and sql/02_enhancements.sql.
-- It does nothing if the database already has data (it checks dbo.Province),
-- and it runs in one transaction: either everything is inserted or nothing.
-- Dates are relative to today, so "overdue" and "expiring" reports stay meaningful.
USE PostOfficeDB;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
SET NOCOUNT ON;
SET XACT_ABORT ON;
GO
IF OBJECT_ID(N'dbo.usp_RegisterParcel', N'P') IS NULL
BEGIN
    RAISERROR(N'ابتدا فایل sql/02_enhancements.sql را اجرا کنید.', 16, 1);
    SET NOEXEC ON;
END
ELSE IF EXISTS (SELECT 1 FROM dbo.Province)
BEGIN
    PRINT N'پایگاه داده از قبل داده دارد؛ داده نمونه وارد نشد.';
    SET NOEXEC ON;
END;
GO

BEGIN TRY
    BEGIN TRAN;

    DECLARE @Today DATE = CAST(GETDATE() AS DATE), @Now DATETIME2(0) = SYSDATETIME();

    /* ---------- Provinces, regions, addresses ---------- */
    INSERT dbo.Province (ProvinceName, AreaCode) VALUES (N'تهران', '021'), (N'اصفهان', '031'), (N'فارس', '071');

    DECLARE @RegTehran INT, @RegIsfahan INT, @RegShiraz INT;
    INSERT dbo.Region (RegionName, ProvinceName, CenterCity, CoverageArea) VALUES (N'منطقه مرکزی تهران', N'تهران', N'تهران', 120.50);
    SET @RegTehran = SCOPE_IDENTITY();
    INSERT dbo.Region (RegionName, ProvinceName, CenterCity, CoverageArea) VALUES (N'منطقه شمال اصفهان', N'اصفهان', N'اصفهان', 85.00);
    SET @RegIsfahan = SCOPE_IDENTITY();
    INSERT dbo.Region (RegionName, ProvinceName, CenterCity, CoverageArea) VALUES (N'منطقه مرکزی شیراز', N'فارس', N'شیراز', 64.20);
    SET @RegShiraz = SCOPE_IDENTITY();

    INSERT dbo.PostalAddress (PostalCode, City, Street, BuildingNo) VALUES
        ('1113939111', N'تهران',  N'خیابان امام خمینی', N'12'),
        ('1918913311', N'تهران',  N'خیابان ولیعصر',     N'245'),
        ('1595667811', N'تهران',  N'خیابان کریمخان',    N'18'),
        ('1465813111', N'تهران',  N'خیابان ستارخان',    N'77'),
        ('8143754311', N'اصفهان', N'خیابان چهارباغ عباسی', N'41'),
        ('8174673441', N'اصفهان', N'خیابان هزارجریب',   N'7'),
        ('7134845711', N'شیراز',  N'خیابان زند',        N'63'),
        ('7195734111', N'شیراز',  N'بلوار معالی‌آباد',   N'9');

    /* ---------- Post offices ---------- */
    DECLARE @OffTehran INT, @OffIsfahan INT, @OffShiraz INT;
    INSERT dbo.PostOffice (OfficeName, Email, OfficeType, FoundedDate, PostalCode, OpenTime, CloseTime, BoxCapacity, RegionID)
    VALUES (N'اداره پست مرکزی تهران', 'tehran.central@post.example', N'مرکزی', '1995-04-10', '1113939111', '07:30', '16:00', 20, @RegTehran);
    SET @OffTehran = SCOPE_IDENTITY();
    INSERT dbo.PostOffice (OfficeName, Email, OfficeType, FoundedDate, PostalCode, OpenTime, CloseTime, BoxCapacity, RegionID)
    VALUES (N'اداره پست چهارباغ اصفهان', 'isfahan.chaharbagh@post.example', N'شعبه', '2003-09-01', '8143754311', '08:00', '15:00', 12, @RegIsfahan);
    SET @OffIsfahan = SCOPE_IDENTITY();
    INSERT dbo.PostOffice (OfficeName, Email, OfficeType, FoundedDate, PostalCode, OpenTime, CloseTime, BoxCapacity, RegionID)
    VALUES (N'باجه پستی زند شیراز', NULL, N'باجه', '2012-02-15', '7134845711', '08:00', '14:00', 8, @RegShiraz);
    SET @OffShiraz = SCOPE_IDENTITY();

    INSERT dbo.PostOffice_Phone (OfficeID, Phone) VALUES
        (@OffTehran, '02166700000'), (@OffTehran, '02166700001'), (@OffIsfahan, '03132200000'), (@OffShiraz, '07132300000');

    /* ---------- Employees (3 per office) and their subtypes ---------- */
    DECLARE @MgrT INT, @ClkT INT, @MmT INT, @MgrI INT, @ClkI INT, @MmI INT, @MgrS INT, @ClkS INT, @MmS INT;
    INSERT dbo.Employee (FirstName, LastName, NationalID, BirthDate, Gender, Salary, HireDate, Email, PostalCode, Education, ContractType, OfficeID, WorkStartDate, Position)
    VALUES (N'مریم', N'احمدی', '0012345671', '1978-03-21', N'زن', 420000000, '2004-06-01', 'm.ahmadi@post.example', '1918913311', N'کارشناسی ارشد', N'رسمی', @OffTehran, '2004-06-01', N'مدیر اداره');
    SET @MgrT = SCOPE_IDENTITY();
    INSERT dbo.Employee (FirstName, LastName, NationalID, BirthDate, Gender, Salary, HireDate, Email, PostalCode, Education, ContractType, OfficeID, WorkStartDate, Position)
    VALUES (N'علی', N'رضایی', '0023456782', '1990-07-11', N'مرد', 210000000, '2015-02-01', 'a.rezaei@post.example', '1595667811', N'کارشناسی', N'پیمانی', @OffTehran, '2015-02-01', N'متصدی باجه');
    SET @ClkT = SCOPE_IDENTITY();
    INSERT dbo.Employee (FirstName, LastName, NationalID, BirthDate, Gender, Salary, HireDate, Email, PostalCode, Education, ContractType, OfficeID, WorkStartDate, Position)
    VALUES (N'رضا', N'کریمی', '0034567893', '1993-01-05', N'مرد', 180000000, '2018-09-15', NULL, '1465813111', N'دیپلم', N'قراردادی', @OffTehran, '2018-09-15', N'نامه‌رسان');
    SET @MmT = SCOPE_IDENTITY();
    INSERT dbo.Employee (FirstName, LastName, NationalID, BirthDate, Gender, Salary, HireDate, Email, PostalCode, Education, ContractType, OfficeID, WorkStartDate, Position)
    VALUES (N'زهرا', N'موسوی', '1271234564', '1982-11-30', N'زن', 360000000, '2008-03-01', 'z.mousavi@post.example', '8174673441', N'کارشناسی ارشد', N'رسمی', @OffIsfahan, '2008-03-01', N'مدیر اداره');
    SET @MgrI = SCOPE_IDENTITY();
    INSERT dbo.Employee (FirstName, LastName, NationalID, BirthDate, Gender, Salary, HireDate, Email, PostalCode, Education, ContractType, OfficeID, WorkStartDate, Position)
    VALUES (N'حسین', N'نوری', '1282345675', '1995-05-17', N'مرد', 195000000, '2019-10-01', NULL, NULL, N'کاردانی', N'پیمانی', @OffIsfahan, '2019-10-01', N'متصدی باجه');
    SET @ClkI = SCOPE_IDENTITY();
    INSERT dbo.Employee (FirstName, LastName, NationalID, BirthDate, Gender, Salary, HireDate, Email, PostalCode, Education, ContractType, OfficeID, WorkStartDate, Position)
    VALUES (N'مهدی', N'صالحی', '1293456786', '1991-08-08', N'مرد', 175000000, '2017-04-20', NULL, NULL, N'دیپلم', N'قراردادی', @OffIsfahan, '2017-04-20', N'نامه‌رسان');
    SET @MmI = SCOPE_IDENTITY();
    INSERT dbo.Employee (FirstName, LastName, NationalID, BirthDate, Gender, Salary, HireDate, Email, PostalCode, Education, ContractType, OfficeID, WorkStartDate, Position)
    VALUES (N'فاطمه', N'جعفری', '2281234567', '1985-02-14', N'زن', 330000000, '2011-01-10', 'f.jafari@post.example', '7195734111', N'کارشناسی', N'رسمی', @OffShiraz, '2012-02-15', N'مسئول باجه');
    SET @MgrS = SCOPE_IDENTITY();
    INSERT dbo.Employee (FirstName, LastName, NationalID, BirthDate, Gender, Salary, HireDate, Email, PostalCode, Education, ContractType, OfficeID, WorkStartDate, Position)
    VALUES (N'سارا', N'قاسمی', '2292345678', '1997-12-03', N'زن', 185000000, '2021-06-01', NULL, NULL, N'کارشناسی', N'قراردادی', @OffShiraz, '2021-06-01', N'متصدی باجه');
    SET @ClkS = SCOPE_IDENTITY();
    INSERT dbo.Employee (FirstName, LastName, NationalID, BirthDate, Gender, Salary, HireDate, Email, PostalCode, Education, ContractType, OfficeID, WorkStartDate, Position)
    VALUES (N'امیر', N'حیدری', '2303456789', '1994-09-25', N'مرد', 170000000, '2020-03-01', NULL, NULL, N'دیپلم', N'قراردادی', @OffShiraz, '2020-03-01', N'نامه‌رسان');
    SET @MmS = SCOPE_IDENTITY();

    -- Supervision tree (3 levels): central manager -> branch managers -> staff.
    UPDATE dbo.Employee SET SupervisorID = @MgrT, SupervisionStartDate = '2015-01-01' WHERE EmpID IN (@MgrI, @MgrS);
    UPDATE dbo.Employee SET SupervisorID = @MgrT, SupervisionStartDate = '2018-01-01' WHERE EmpID IN (@ClkT, @MmT);
    UPDATE dbo.Employee SET SupervisorID = @MgrI, SupervisionStartDate = '2019-10-01' WHERE EmpID IN (@ClkI, @MmI);
    UPDATE dbo.Employee SET SupervisorID = @MgrS, SupervisionStartDate = '2021-06-01' WHERE EmpID IN (@ClkS, @MmS);

    INSERT dbo.Manager (EmpID, AppointDate, ManagementLevel, ManagementBonus) VALUES
        (@MgrT, '2010-01-01', N'ارشد', 60000000), (@MgrI, '2014-05-01', N'میانی', 40000000), (@MgrS, '2016-08-01', N'پایه', 25000000);
    UPDATE dbo.PostOffice SET ManagerID = @MgrT, ManageStartDate = '2010-01-01' WHERE OfficeID = @OffTehran;
    UPDATE dbo.PostOffice SET ManagerID = @MgrI, ManageStartDate = '2014-05-01' WHERE OfficeID = @OffIsfahan;
    UPDATE dbo.PostOffice SET ManagerID = @MgrS, ManageStartDate = '2016-08-01' WHERE OfficeID = @OffShiraz;

    INSERT dbo.Clerk (EmpID, CounterNo, WorkShift, AccessLevel) VALUES (@ClkT, 3, N'صبح', 3), (@ClkI, 1, N'صبح', 2), (@ClkS, 1, N'عصر', 2);

    INSERT dbo.Employee_Phone (EmpID, Phone) VALUES (@MgrT, '09121110001'), (@ClkT, '09121110002'), (@MmT, '09121110003'), (@MgrI, '09131110001'), (@MmS, '09171110003');

    /* ---------- Vehicles and mailmen ---------- */
    INSERT dbo.VehicleModel (Model, Type, Capacity) VALUES
        (N'هوندا CG125', N'موتورسیکلت', 0.15), (N'زامیاد Z24', N'وانت', 1.50), (N'پژو پارس', N'خودرو', 0.40);
    INSERT dbo.Vehicle (PlateNo, Model, ManufactureYear, Color, Mileage, InsuranceExpiry, Status) VALUES
        (N'11-ب-345-22', N'هوندا CG125', 2021, N'قرمز',  18500, DATEADD(DAY, 12, @Today),  N'فعال'),
        (N'13-ج-678-33', N'زامیاد Z24',  2019, N'سفید',  96400, DATEADD(DAY, 140, @Today), N'فعال'),
        (N'63-د-912-44', N'پژو پارس',    2018, N'نقره‌ای', 154000, DATEADD(DAY, -5, @Today), N'در تعمیر');
    INSERT dbo.Mailman (EmpID, LicenseNo, LicenseExpiry, DeliveryArea, PlateNo, VehicleAssignDate, StartKm) VALUES
        (@MmT, 'LIC-T-90001', DATEADD(YEAR, 3, @Today), N'منطقه ۶ تهران', N'11-ب-345-22', '2022-01-10', 2000),
        (@MmI, 'LIC-I-90002', DATEADD(YEAR, 2, @Today), N'چهارباغ و هزارجریب', N'13-ج-678-33', '2021-05-01', 61000),
        (@MmS, 'LIC-S-90003', DATEADD(YEAR, 1, @Today), N'مرکز شیراز', NULL, NULL, NULL);

    /* ---------- Customers (individual and organization) ---------- */
    DECLARE @C1 INT, @C2 INT, @C3 INT, @C4 INT, @C5 INT, @C6 INT;
    INSERT dbo.Customer (Name, CustomerType, Email, PostalCode, JoinDate) VALUES (N'نیما شریفی', N'حقیقی', 'nima.sharifi@mail.example', '1918913311', DATEADD(DAY, -420, @Today));
    SET @C1 = SCOPE_IDENTITY();
    INSERT dbo.IndividualCustomer (CustomerID, NationalID, BirthDate, Gender, FatherName, Occupation) VALUES (@C1, '0045678901', '1988-04-02', N'مرد', N'حسن', N'مهندس نرم‌افزار');
    INSERT dbo.Customer (Name, CustomerType, Email, PostalCode, JoinDate) VALUES (N'لیلا کاظمی', N'حقیقی', 'leila.kazemi@mail.example', '8174673441', DATEADD(DAY, -500, @Today));
    SET @C2 = SCOPE_IDENTITY();
    INSERT dbo.IndividualCustomer (CustomerID, NationalID, BirthDate, Gender, FatherName, Occupation) VALUES (@C2, '1276543210', '1992-10-19', N'زن', N'محمود', N'پزشک');
    INSERT dbo.Customer (Name, CustomerType, Email, PostalCode, JoinDate) VALUES (N'کامران یزدانی', N'حقیقی', NULL, '7195734111', DATEADD(DAY, -60, @Today));
    SET @C3 = SCOPE_IDENTITY();
    INSERT dbo.IndividualCustomer (CustomerID, NationalID, BirthDate, Gender, FatherName, Occupation) VALUES (@C3, '2287654321', '1979-06-30', N'مرد', N'رحیم', N'بازرگان');
    INSERT dbo.Customer (Name, CustomerType, Email, PostalCode, JoinDate) VALUES (N'نسترن امینی', N'حقیقی', 'nastaran.amini@mail.example', '1465813111', DATEADD(DAY, -90, @Today));
    SET @C4 = SCOPE_IDENTITY();
    INSERT dbo.IndividualCustomer (CustomerID, NationalID, BirthDate, Gender, FatherName, Occupation) VALUES (@C4, '0056789012', '2000-01-25', N'زن', N'کیوان', N'دانشجو');
    INSERT dbo.Customer (Name, CustomerType, Email, PostalCode, JoinDate) VALUES (N'شرکت نمونه آریا تجارت', N'حقوقی', 'info@arya.example', '1595667811', DATEADD(DAY, -300, @Today));
    SET @C5 = SCOPE_IDENTITY();
    INSERT dbo.OrganizationCustomer (CustomerID, RegNo, CompanyName, NationalCompanyID, EconomicCode, Representative, ActivityType)
    VALUES (@C5, '458921', N'شرکت نمونه آریا تجارت', '10101234567', '411111111111', N'بهرام توکلی', N'بازرگانی');
    INSERT dbo.Customer (Name, CustomerType, Email, PostalCode, JoinDate) VALUES (N'مؤسسه نمونه دانش‌گستر', N'حقوقی', 'contact@danesh.example', '8143754311', DATEADD(DAY, -150, @Today));
    SET @C6 = SCOPE_IDENTITY();
    INSERT dbo.OrganizationCustomer (CustomerID, RegNo, CompanyName, NationalCompanyID, EconomicCode, Representative, ActivityType)
    VALUES (@C6, '773105', N'مؤسسه نمونه دانش‌گستر', '10107654321', '422222222222', N'شیوا رحمانی', N'آموزشی');

    INSERT dbo.Customer_Phone (CustomerID, Phone) VALUES
        (@C1, '09120000001'), (@C1, '02188000001'), (@C2, '09130000002'), (@C3, '09170000003'), (@C4, '09120000004'), (@C5, '02188000005'), (@C6, '03136000006');

    /* ---------- Tariffs, boxes and keys ---------- */
    DECLARE @TSmall INT, @TMedium INT, @TLarge INT;
    INSERT dbo.Tariff (Title, BoxSize, AnnualFee, Deposit, DiscountPercent, ValidFrom) VALUES (N'تعرفه صندوق کوچک', N'کوچک', 1200000, 300000, 0, '2025-01-01');
    SET @TSmall = SCOPE_IDENTITY();
    INSERT dbo.Tariff (Title, BoxSize, AnnualFee, Deposit, DiscountPercent, ValidFrom) VALUES (N'تعرفه صندوق متوسط', N'متوسط', 2000000, 500000, 5, '2025-01-01');
    SET @TMedium = SCOPE_IDENTITY();
    INSERT dbo.Tariff (Title, BoxSize, AnnualFee, Deposit, DiscountPercent, ValidFrom) VALUES (N'تعرفه صندوق بزرگ', N'بزرگ', 3500000, 800000, 10, '2025-01-01');
    SET @TLarge = SCOPE_IDENTITY();

    INSERT dbo.POBox (OfficeID, BoxNo, Status, RowNo, ColumnNo, LockType, InstallDate, TariffID, TariffApplyDate) VALUES
        (@OffTehran, 1, N'آزاد', 1, 1, N'کلیدی', '2015-01-01', @TSmall,  '2025-01-01'),
        (@OffTehran, 2, N'آزاد', 1, 2, N'کلیدی', '2015-01-01', @TMedium, '2025-01-01'),
        (@OffTehran, 3, N'آزاد', 1, 3, N'رمزی',  '2019-05-01', @TSmall,  '2025-01-01'),
        (@OffTehran, 4, N'آزاد', 2, 1, N'رمزی',  '2019-05-01', @TLarge,  '2025-01-01'),
        (@OffTehran, 5, N'آزاد', 2, 2, N'کلیدی', '2019-05-01', @TMedium, '2025-01-01'),
        (@OffTehran, 6, N'خراب', 2, 3, N'کلیدی', '2015-01-01', @TSmall,  '2025-01-01'),
        (@OffIsfahan, 1, N'آزاد', 1, 1, N'کلیدی', '2010-03-01', @TSmall,  '2025-01-01'),
        (@OffIsfahan, 2, N'آزاد', 1, 2, N'کلیدی', '2010-03-01', @TMedium, '2025-01-01'),
        (@OffIsfahan, 3, N'آزاد', 1, 3, N'رمزی',  '2020-07-01', @TLarge,  '2025-01-01'),
        (@OffShiraz, 1, N'آزاد', 1, 1, N'کلیدی', '2012-02-15', @TSmall,  '2025-01-01'),
        (@OffShiraz, 2, N'آزاد', 1, 2, N'کلیدی', '2012-02-15', @TSmall,  '2025-01-01');

    /* ---------- Rental contracts (triggers set box status) ---------- */
    DECLARE @R1 INT, @R2 INT, @R3 INT, @R4 INT, @R5 INT;
    INSERT dbo.Rental (CustomerID, OfficeID, BoxNo, StartDate, EndDate, ContractAmount, ClerkID, RegisterDate)
    VALUES (@C1, @OffTehran, 1, DATEADD(DAY, -200, @Today), DATEADD(DAY, 165, @Today), 1500000, @ClkT, DATEADD(DAY, -200, @Today));
    SET @R1 = SCOPE_IDENTITY();
    INSERT dbo.Rental (CustomerID, OfficeID, BoxNo, StartDate, EndDate, ContractAmount, ClerkID, RegisterDate)
    VALUES (@C5, @OffTehran, 2, DATEADD(DAY, -100, @Today), DATEADD(DAY, 265, @Today), 2400000, @ClkT, DATEADD(DAY, -100, @Today));
    SET @R2 = SCOPE_IDENTITY();
    -- Still "active" but its end date has passed: shows up in the overdue report.
    INSERT dbo.Rental (CustomerID, OfficeID, BoxNo, StartDate, EndDate, ContractAmount, ClerkID, RegisterDate)
    VALUES (@C2, @OffIsfahan, 1, DATEADD(DAY, -400, @Today), DATEADD(DAY, -35, @Today), 1500000, @ClkI, DATEADD(DAY, -400, @Today));
    SET @R3 = SCOPE_IDENTITY();
    INSERT dbo.Rental (CustomerID, OfficeID, BoxNo, StartDate, EndDate, ContractAmount, ClerkID, RegisterDate)
    VALUES (@C3, @OffShiraz, 1, DATEADD(DAY, -30, @Today), DATEADD(DAY, 335, @Today), 1500000, @ClkS, DATEADD(DAY, -30, @Today));
    SET @R4 = SCOPE_IDENTITY();
    INSERT dbo.Rental (CustomerID, OfficeID, BoxNo, StartDate, EndDate, ContractAmount, ContractStatus, ClerkID, RegisterDate)
    VALUES (@C4, @OffTehran, 3, DATEADD(DAY, -60, @Today), DATEADD(DAY, 305, @Today), 1500000, N'لغوشده', @ClkT, DATEADD(DAY, -60, @Today));
    SET @R5 = SCOPE_IDENTITY();

    -- Keys after the contracts: a key can be "with the customer" only for a box with an active contract.
    INSERT dbo.BoxKey (OfficeID, BoxNo, KeyNo, SerialNo, KeyType, IssueDate, Status) VALUES
        (@OffTehran, 1, 1, 'K-TEH-0001-A', N'اصلی', DATEADD(DAY, -200, @Today), N'نزد مشتری'),
        (@OffTehran, 1, 2, 'K-TEH-0001-B', N'یدک',  NULL,                        N'نزد اداره'),
        (@OffTehran, 2, 1, 'K-TEH-0002-A', N'اصلی', DATEADD(DAY, -100, @Today), N'نزد مشتری'),
        (@OffIsfahan, 1, 1, 'K-ISF-0001-A', N'اصلی', DATEADD(DAY, -400, @Today), N'نزد مشتری'),
        (@OffShiraz, 1, 1, 'K-SHZ-0001-A', N'اصلی', NULL,                        N'نزد اداره');

    /* ---------- Payments ---------- */
    INSERT dbo.Payment (TrackingCode, Amount, PayDate, Method, TransactionNo, Bank, PayStatus, ContractNo, InstallmentNo) VALUES
        ('PAY-SAMPLE-0001', 1500000, DATEADD(DAY, -200, @Now), N'نقدی',     NULL,        NULL,     N'موفق',   @R1, 1),
        ('PAY-SAMPLE-0002', 1500000, DATEADD(DAY, -100, @Now), N'کارت',     'TX-700101', N'ملت',   N'موفق',   @R2, 1),
        ('PAY-SAMPLE-0003',  500000, DATEADD(DAY, -40,  @Now), N'اینترنتی', 'TX-700102', N'سامان', N'موفق',   @R2, 2),
        ('PAY-SAMPLE-0004', 1000000, DATEADD(DAY, -400, @Now), N'نقدی',     NULL,        NULL,     N'موفق',   @R3, 1),
        ('PAY-SAMPLE-0005',  200000, DATEADD(DAY, -29,  @Now), N'کارت',     'TX-700103', N'ملی',   N'ناموفق', @R4, 1),
        ('PAY-SAMPLE-0006',  900000, DATEADD(DAY, -28,  @Now), N'کارت',     'TX-700104', N'ملی',   N'موفق',   @R4, 2);

    /* ---------- Parcels (tracking events are written by tr_Parcel_Tracking) ---------- */
    INSERT dbo.Parcel (ParcelID, Weight, SendDate, ReceiverName, ReceiverPhone, ReceiverPostalCode, DeclaredValue, Priority, ServiceType, SenderID, RegisterDate) VALUES
        ('IRSAMPLE000001', 0.050, DATEADD(DAY, -6, @Today), N'نیما شریفی',      '09120000001', '1918913311', 0,        N'عادی', N'سفارشی', @C2, DATEADD(DAY, -6, @Now)),
        ('IRSAMPLE000002', 4.200, DATEADD(DAY, -3, @Today), N'مؤسسه نمونه دانش‌گستر', '03136000006', '8143754311', 25000000, N'فوری', N'پیشتاز', @C5, DATEADD(DAY, -3, @Now)),
        ('IRSAMPLE000003', 0.020, @Today,                   N'کامران یزدانی',   '09170000003', '7195734111', 0,        N'عادی', N'عادی',   @C1, @Now),
        ('IRSAMPLE000004', 1.750, DATEADD(DAY, -9, @Today), N'لیلا کاظمی',      '09130000002', '8174673441', 8000000,  N'عادی', N'سفارشی', @C6, DATEADD(DAY, -9, @Now)),
        ('IRSAMPLE000005', 0.030, DATEADD(DAY, -12, @Today), N'گیرنده نامعلوم',  NULL,          '1465813111', 0,        N'عادی', N'عادی',   @C2, DATEADD(DAY, -12, @Now)),
        ('IRSAMPLE000006', 12.500, @Today,                  N'شرکت نمونه آریا تجارت', '02188000005', '1595667811', 60000000, N'فوری', N'ویژه',   @C3, @Now);

    INSERT dbo.Letter (ParcelID, LetterType, PageCount, EnvelopeSize) VALUES
        ('IRSAMPLE000001', N'سفارشی', 3, N'A4'), ('IRSAMPLE000003', N'عادی', 1, N'A5'), ('IRSAMPLE000005', N'عادی', 2, N'A5');
    INSERT dbo.Package (ParcelID, Content, Length, Width, Height, IsFragile, PackagingType) VALUES
        ('IRSAMPLE000002', N'کتاب و لوازم آموزشی', 40, 30, 20, 0, N'کارتن'),
        ('IRSAMPLE000004', N'ظروف سرامیکی',       35, 25, 25, 1, N'کارتن با ضربه‌گیر'),
        ('IRSAMPLE000006', N'قطعات الکترونیکی',   60, 40, 40, 1, N'جعبه چوبی');

    -- Move parcels through the workflow (each status change adds a tracking event).
    UPDATE dbo.Parcel SET Status = N'در حال ارسال' WHERE ParcelID IN ('IRSAMPLE000001', 'IRSAMPLE000002', 'IRSAMPLE000004', 'IRSAMPLE000005');
    EXEC dbo.usp_AddTrackingEvent @ParcelID = 'IRSAMPLE000002', @Status = N'رسید به مرکز مبادلات', @Location = N'مرکز مبادلات تهران', @Description = N'در انتظار ارسال به اصفهان';
    UPDATE dbo.Parcel
       SET Status = N'تحویل‌شده', MailmanID = @MmT, OfficeID = @OffTehran, BoxNo = 1,
           DeliveryTime = DATEADD(HOUR, 30, RegisterDate), ReceivedBy = N'نیما شریفی', DeliveryStatus = N'موفق'
     WHERE ParcelID = 'IRSAMPLE000001';
    UPDATE dbo.Parcel
       SET Status = N'تحویل‌شده', MailmanID = @MmI, OfficeID = @OffIsfahan, BoxNo = 1,
           DeliveryTime = DATEADD(HOUR, 52, RegisterDate), ReceivedBy = N'لیلا کاظمی', DeliveryStatus = N'موفق'
     WHERE ParcelID = 'IRSAMPLE000004';
    UPDATE dbo.Parcel SET Status = N'برگشتی' WHERE ParcelID = 'IRSAMPLE000005';

    /* ---------- Complaints ---------- */
    INSERT dbo.Complaint (Subject, Text, RegisterDate, FollowUpStatus, Priority, Channel, CustomerID, ParcelID) VALUES
        (N'برگشت خوردن نامه', N'نامه ارسالی من بدون اطلاع قبلی برگشت داده شد. لطفاً علت را بررسی کنید.', DATEADD(DAY, -2, @Now), N'باز', N'مهم', N'تلفنی', @C2, 'IRSAMPLE000005'),
        (N'تأخیر در تحویل بسته', N'بسته پیشتاز ارسالی هنوز به مقصد نرسیده است.', DATEADD(DAY, -1, @Now), N'باز', N'فوری', N'حضوری', @C5, 'IRSAMPLE000002'),
        (N'درخواست کلید یدک', N'برای صندوق پستی خود به کلید یدک نیاز دارم.', DATEADD(DAY, -5, @Now), N'در حال بررسی', N'عادی', N'اینترنتی', @C1, NULL);
    INSERT dbo.Complaint (Subject, Text, RegisterDate, FollowUpStatus, Priority, Response, ResponseDate, Channel, CustomerID, ParcelID) VALUES
        (N'برخورد نامناسب', N'در مراجعه حضوری زمان انتظار طولانی بود.', DATEADD(DAY, -10, @Now), N'بسته', N'عادی',
         N'از شکیبایی شما سپاسگزاریم؛ یک باجه دیگر در ساعات شلوغ فعال شد.', DATEADD(DAY, -8, @Now), N'حضوری', @C3, NULL);

    COMMIT;
    PRINT N'داده نمونه با موفقیت وارد شد.';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    THROW;
END CATCH;
GO
SET NOEXEC OFF;
GO
