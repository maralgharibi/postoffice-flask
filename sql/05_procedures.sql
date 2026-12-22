-- PostOfficeDB: stored procedures (INSERT, DELETE, UPDATE, transactions, reports and analytics).
-- SQL Server 2016 SP1+. Run after 01–04. Safe to run again (CREATE OR ALTER); nothing is dropped.
-- Conventions: SET NOCOUNT ON; write procedures use SET XACT_ABORT ON + TRY/CATCH + THROW and
-- roll back with XACT_STATE(); business errors use THROW 50500–50799 with a Persian message.
USE PostOfficeDB;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
IF OBJECT_ID(N'dbo.fn_ParcelPostage', N'FN') IS NULL
BEGIN
    RAISERROR(N'ابتدا sql/04_domains_functions_views_triggers.sql را اجرا کنید.', 16, 1);
    SET NOEXEC ON;
END;
GO

/* =====================================================================
   A. INSERT procedures
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.usp_AddCustomerPhone @CustomerID INT, @Phone dbo.PhoneNumberType
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Customer WHERE CustomerID = @CustomerID)
        THROW 50500, N'مشتری یافت نشد.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Customer_Phone WHERE CustomerID = @CustomerID AND Phone = @Phone)
        THROW 50501, N'این شماره قبلاً برای مشتری ثبت شده است.', 1;
    INSERT dbo.Customer_Phone (CustomerID, Phone) VALUES (@CustomerID, @Phone);
    SELECT CustomerID, Phone FROM dbo.Customer_Phone WHERE CustomerID = @CustomerID ORDER BY Phone;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_RegisterComplaint
    @CustomerID INT, @Subject NVARCHAR(150), @Text NVARCHAR(MAX), @Channel NVARCHAR(10),
    @Priority NVARCHAR(10) = NULL, @ParcelID VARCHAR(24) = NULL, @ComplaintID INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    -- Business rule: a complaint about an urgent/special parcel is at least «مهم».
    IF @Priority IS NULL
        SET @Priority = CASE WHEN EXISTS (SELECT 1 FROM dbo.Parcel WHERE ParcelID = @ParcelID AND (Priority = N'فوری' OR ServiceType = N'ویژه'))
                             THEN N'مهم' ELSE N'عادی' END;
    INSERT dbo.Complaint (Subject, Text, Priority, Channel, CustomerID, ParcelID)
    VALUES (@Subject, @Text, @Priority, @Channel, @CustomerID, NULLIF(@ParcelID, ''));
    SET @ComplaintID = CAST(SCOPE_IDENTITY() AS INT);
    SELECT @ComplaintID AS ComplaintID, @Priority AS Priority;
END;
GO

-- Hire an employee together with the subtype row (manager / clerk / mailman): one transaction.
CREATE OR ALTER PROCEDURE dbo.usp_HireEmployee
    @FirstName NVARCHAR(50), @LastName NVARCHAR(50), @NationalID dbo.NationalIDType, @Salary dbo.MoneyRialType,
    @OfficeID INT, @Role NVARCHAR(20), @Position NVARCHAR(50) = NULL, @BirthDate DATE = NULL, @Gender NVARCHAR(3) = NULL,
    @ContractType NVARCHAR(20) = NULL, @Phone dbo.PhoneNumberType = NULL, @CounterNo INT = NULL, @WorkShift NVARCHAR(5) = NULL,
    @LicenseNo VARCHAR(20) = NULL, @DeliveryArea NVARCHAR(100) = NULL, @EmpID INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF @Role NOT IN (N'مدیر', N'متصدی', N'نامه‌رسان', N'سایر')
        THROW 50502, N'نقش باید یکی از «مدیر، متصدی، نامه‌رسان، سایر» باشد.', 1;
    IF @Role = N'متصدی' AND @CounterNo IS NULL THROW 50503, N'برای متصدی، شماره باجه الزامی است.', 1;
    IF @Role = N'نامه‌رسان' AND @LicenseNo IS NULL THROW 50504, N'برای نامه‌رسان، شماره گواهینامه الزامی است.', 1;
    BEGIN TRY
        BEGIN TRAN;
        INSERT dbo.Employee (FirstName, LastName, NationalID, BirthDate, Gender, Salary, ContractType, OfficeID, WorkStartDate, Position)
        VALUES (@FirstName, @LastName, @NationalID, @BirthDate, @Gender, @Salary, @ContractType, @OfficeID, CAST(GETDATE() AS DATE),
                ISNULL(@Position, CASE @Role WHEN N'مدیر' THEN N'مدیر اداره' WHEN N'متصدی' THEN N'متصدی باجه' WHEN N'نامه‌رسان' THEN N'نامه‌رسان' END));
        SET @EmpID = CAST(SCOPE_IDENTITY() AS INT);
        IF @Phone IS NOT NULL INSERT dbo.Employee_Phone (EmpID, Phone) VALUES (@EmpID, @Phone);
        IF @Role = N'مدیر'      INSERT dbo.Manager (EmpID, AppointDate) VALUES (@EmpID, CAST(GETDATE() AS DATE));
        IF @Role = N'متصدی'     INSERT dbo.Clerk (EmpID, CounterNo, WorkShift) VALUES (@EmpID, @CounterNo, @WorkShift);
        IF @Role = N'نامه‌رسان' INSERT dbo.Mailman (EmpID, LicenseNo, DeliveryArea) VALUES (@EmpID, @LicenseNo, @DeliveryArea);
        COMMIT;
        SELECT @EmpID AS EmpID, @FirstName + N' ' + @LastName AS FullName, @Role AS RoleName;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO

-- Install a grid of boxes in an office (capacity checked by tr_POBox_Validate): set-based, one transaction.
CREATE OR ALTER PROCEDURE dbo.usp_AddPOBoxes
    @OfficeID INT, @Rows INT, @Columns INT, @TariffID INT, @LockType NVARCHAR(20) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF @Rows NOT BETWEEN 1 AND 20 OR @Columns NOT BETWEEN 1 AND 20
        THROW 50505, N'تعداد ردیف و ستون باید بین ۱ و ۲۰ باشد.', 1;
    DECLARE @Free INT, @Need INT = @Rows * @Columns;
    SELECT @Free = o.BoxCapacity - (SELECT COUNT(*) FROM dbo.POBox b WHERE b.OfficeID = o.OfficeID)
    FROM dbo.PostOffice o WHERE o.OfficeID = @OfficeID;
    IF @Free IS NULL THROW 50506, N'اداره یافت نشد.', 1;
    IF @Need > @Free
    BEGIN
        DECLARE @Msg NVARCHAR(200) = N'ظرفیت کافی نیست: ' + CAST(@Need AS NVARCHAR(10)) + N' صندوق لازم است و ' + CAST(@Free AS NVARCHAR(10)) + N' جای خالی وجود دارد.';
        THROW 50507, @Msg, 1;
    END;
    BEGIN TRY
        BEGIN TRAN;
        DECLARE @StartRow INT = ISNULL((SELECT MAX(RowNo) FROM dbo.POBox WHERE OfficeID = @OfficeID), 0);
        DECLARE @StartNo INT = ISNULL((SELECT MAX(BoxNo) FROM dbo.POBox WHERE OfficeID = @OfficeID), 0);
        WITH n AS (SELECT TOP (@Need) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS k FROM sys.all_objects)
        INSERT dbo.POBox (OfficeID, BoxNo, RowNo, ColumnNo, LockType, InstallDate, TariffID, TariffApplyDate)
        SELECT @OfficeID, @StartNo + k + 1, @StartRow + k / @Columns + 1, k % @Columns + 1, @LockType,
               CAST(GETDATE() AS DATE), @TariffID, CAST(GETDATE() AS DATE)
        FROM n;
        COMMIT;
        SELECT * FROM dbo.fn_OfficeBoxes(@OfficeID) WHERE BoxNo > @StartNo ORDER BY BoxNo;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO

-- New tariff for a box size: the current tariff of that size is closed the day before (transaction).
CREATE OR ALTER PROCEDURE dbo.usp_CreateTariff
    @Title NVARCHAR(100), @BoxSize NVARCHAR(10), @AnnualFee dbo.MoneyRialType, @Deposit DECIMAL(15,0) = 0,
    @DiscountPercent DECIMAL(5,2) = 0, @ValidFrom DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @ValidFrom = ISNULL(@ValidFrom, CAST(GETDATE() AS DATE));
    BEGIN TRY
        BEGIN TRAN;
        UPDATE dbo.Tariff SET ValidTo = DATEADD(DAY, -1, @ValidFrom)
        WHERE BoxSize = @BoxSize AND ValidFrom < @ValidFrom AND (ValidTo IS NULL OR ValidTo >= @ValidFrom);
        INSERT dbo.Tariff (Title, BoxSize, AnnualFee, Deposit, DiscountPercent, ValidFrom)
        VALUES (@Title, @BoxSize, @AnnualFee, ISNULL(@Deposit, 0), ISNULL(@DiscountPercent, 0), @ValidFrom);
        DECLARE @ID INT = CAST(SCOPE_IDENTITY() AS INT);
        COMMIT;
        SELECT * FROM dbo.v_TariffEffectiveFee WHERE BoxSize = @BoxSize ORDER BY TariffID;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_RegisterVehicle
    @PlateNo NVARCHAR(20), @Model NVARCHAR(50), @ManufactureYear SMALLINT = NULL, @Color NVARCHAR(20) = NULL,
    @Mileage INT = 0, @InsuranceExpiry DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.VehicleModel WHERE Model = @Model)
        THROW 50508, N'مدل خودرو تعریف نشده است؛ ابتدا آن را در «مدل‌های خودرو» ثبت کنید.', 1;
    IF @InsuranceExpiry < CAST(GETDATE() AS DATE)
        THROW 50509, N'خودروی بدون بیمه معتبر قابل ثبت نیست.', 1;
    INSERT dbo.Vehicle (PlateNo, Model, ManufactureYear, Color, Mileage, InsuranceExpiry)
    VALUES (@PlateNo, @Model, @ManufactureYear, @Color, ISNULL(@Mileage, 0), @InsuranceExpiry);
    SELECT * FROM dbo.v_VehicleFleetStatus WHERE PlateNo = @PlateNo;
END;
GO

/* =====================================================================
   B. DELETE procedures (with business checks)
   ===================================================================== */
-- A customer can be deleted only with no history (contracts, parcels, complaints);
-- phones and subtype rows go with it (transaction).
CREATE OR ALTER PROCEDURE dbo.usp_DeleteCustomer @CustomerID INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Customer WHERE CustomerID = @CustomerID) THROW 50510, N'مشتری یافت نشد.', 1;
    DECLARE @Rentals INT = (SELECT COUNT(*) FROM dbo.Rental WHERE CustomerID = @CustomerID),
            @Parcels INT = (SELECT COUNT(*) FROM dbo.Parcel WHERE SenderID = @CustomerID),
            @Complaints INT = (SELECT COUNT(*) FROM dbo.Complaint WHERE CustomerID = @CustomerID);
    IF @Rentals + @Parcels + @Complaints > 0
    BEGIN
        DECLARE @Msg NVARCHAR(300) = N'این مشتری سابقه دارد و حذف نمی‌شود (قرارداد: ' + CAST(@Rentals AS NVARCHAR(10))
            + N'، مرسوله: ' + CAST(@Parcels AS NVARCHAR(10)) + N'، شکایت: ' + CAST(@Complaints AS NVARCHAR(10)) + N').';
        THROW 50511, @Msg, 1;
    END;
    BEGIN TRY
        BEGIN TRAN;
        DELETE dbo.Customer_Phone WHERE CustomerID = @CustomerID;
        DELETE dbo.IndividualCustomer WHERE CustomerID = @CustomerID;
        DELETE dbo.OrganizationCustomer WHERE CustomerID = @CustomerID;
        DELETE dbo.Customer WHERE CustomerID = @CustomerID;
        COMMIT;
        SELECT @CustomerID AS DeletedCustomerID;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO

-- Deletes an unsent parcel; the rules live in tr_Parcel_InsteadOfDelete.
CREATE OR ALTER PROCEDURE dbo.usp_DeleteParcel @ParcelID VARCHAR(24)
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Parcel WHERE ParcelID = @ParcelID) THROW 50512, N'مرسوله یافت نشد.', 1;
    DELETE dbo.Parcel WHERE ParcelID = @ParcelID;
    SELECT @ParcelID AS DeletedParcelID;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_RemoveCustomerPhone @CustomerID INT, @Phone VARCHAR(15)
AS
BEGIN
    SET NOCOUNT ON;
    IF (SELECT COUNT(*) FROM dbo.Customer_Phone WHERE CustomerID = @CustomerID) = 1
       AND EXISTS (SELECT 1 FROM dbo.Rental WHERE CustomerID = @CustomerID AND ContractStatus = N'فعال')
        THROW 50513, N'مشتری با قرارداد فعال باید حداقل یک شماره تماس داشته باشد.', 1;
    DELETE dbo.Customer_Phone WHERE CustomerID = @CustomerID AND Phone = @Phone;
    IF @@ROWCOUNT = 0 THROW 50514, N'این شماره برای مشتری ثبت نشده است.', 1;
    SELECT CustomerID, Phone FROM dbo.Customer_Phone WHERE CustomerID = @CustomerID;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_DeleteUnusedTariff @TariffID INT
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM dbo.POBox WHERE TariffID = @TariffID)
        THROW 50515, N'این تعرفه به صندوق‌ها اختصاص دارد و قابل حذف نیست.', 1;
    DELETE dbo.Tariff WHERE TariffID = @TariffID;
    IF @@ROWCOUNT = 0 THROW 50516, N'تعرفه یافت نشد.', 1;
    SELECT @TariffID AS DeletedTariffID;
END;
GO

-- Housekeeping: remove audit rows older than N days (at least 90 days are always kept).
CREATE OR ALTER PROCEDURE dbo.usp_PurgeAuditLog @OlderThanDays INT = 365, @Deleted INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    IF @OlderThanDays < 90 THROW 50517, N'برای حفظ سابقه، حداقل ۹۰ روز اخیر نگه داشته می‌شود.', 1;
    DELETE dbo.AuditLog WHERE ChangedAt < DATEADD(DAY, -@OlderThanDays, SYSDATETIME());
    SET @Deleted = @@ROWCOUNT;
    SELECT @Deleted AS DeletedRows, (SELECT COUNT(*) FROM dbo.AuditLog) AS RemainingRows;
END;
GO

/* =====================================================================
   C. UPDATE procedures
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.usp_UpdateCustomerContact
    @CustomerID INT, @Email dbo.EmailType = NULL, @PostalCode CHAR(10) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE dbo.Customer SET Email = ISNULL(@Email, Email), PostalCode = ISNULL(@PostalCode, PostalCode)
    WHERE CustomerID = @CustomerID;
    IF @@ROWCOUNT = 0 THROW 50520, N'مشتری یافت نشد.', 1;
    SELECT CustomerID, Name, Email, PostalCode FROM dbo.Customer WHERE CustomerID = @CustomerID;
END;
GO

-- A key is lost: mark it, then hand a spare key (or a new key) to the customer (transaction).
CREATE OR ALTER PROCEDURE dbo.usp_ReportLostKey @OfficeID INT, @BoxNo INT, @KeyNo TINYINT, @NewSerialNo VARCHAR(30) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRAN;
        UPDATE dbo.BoxKey SET Status = N'مفقود' WHERE OfficeID = @OfficeID AND BoxNo = @BoxNo AND KeyNo = @KeyNo AND Status = N'نزد مشتری';
        IF @@ROWCOUNT = 0 THROW 50521, N'کلیدی با این مشخصات نزد مشتری نیست.', 1;
        DECLARE @Spare TINYINT = (SELECT TOP (1) KeyNo FROM dbo.BoxKey WITH (UPDLOCK)
                                  WHERE OfficeID = @OfficeID AND BoxNo = @BoxNo AND Status = N'نزد اداره' ORDER BY KeyNo);
        IF @Spare IS NOT NULL
            UPDATE dbo.BoxKey SET Status = N'نزد مشتری', IssueDate = CAST(GETDATE() AS DATE), ReturnDate = NULL
            WHERE OfficeID = @OfficeID AND BoxNo = @BoxNo AND KeyNo = @Spare;
        ELSE
        BEGIN
            IF @NewSerialNo IS NULL THROW 50522, N'کلید یدک موجود نیست؛ شماره سریال کلید جدید را وارد کنید.', 1;
            SET @Spare = (SELECT MAX(KeyNo) + 1 FROM dbo.BoxKey WHERE OfficeID = @OfficeID AND BoxNo = @BoxNo);
            INSERT dbo.BoxKey (OfficeID, BoxNo, KeyNo, SerialNo, KeyType, IssueDate, Status)
            VALUES (@OfficeID, @BoxNo, @Spare, @NewSerialNo, N'یدک', CAST(GETDATE() AS DATE), N'نزد مشتری');
        END;
        COMMIT;
        SELECT OfficeID, BoxNo, KeyNo, SerialNo, KeyType, Status, IssueDate FROM dbo.BoxKey
        WHERE OfficeID = @OfficeID AND BoxNo = @BoxNo ORDER BY KeyNo;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO

-- Move an employee to another office: hand over office management, drop subordinates'
-- supervision links and the old supervisor, then move (transaction).
CREATE OR ALTER PROCEDURE dbo.usp_TransferEmployee @EmpID INT, @NewOfficeID INT, @NewSupervisorID INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Employee WHERE EmpID = @EmpID) THROW 50523, N'کارمند یافت نشد.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.PostOffice WHERE OfficeID = @NewOfficeID) THROW 50524, N'اداره مقصد یافت نشد.', 1;
    IF @NewSupervisorID IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Employee WHERE EmpID = @NewSupervisorID AND OfficeID = @NewOfficeID)
        THROW 50525, N'سرپرست جدید باید کارمند اداره مقصد باشد.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Rental WHERE ClerkID = @EmpID AND ContractStatus = N'فعال')
        THROW 50526, N'این متصدی قراردادهای فعال ثبت کرده است؛ انتقال او قواعد قرارداد را نقض می‌کند.', 1;
    BEGIN TRY
        BEGIN TRAN;
        DECLARE @ManagedOffices INT, @Subordinates INT;
        UPDATE dbo.PostOffice SET ManagerID = NULL, ManageStartDate = NULL WHERE ManagerID = @EmpID;
        SET @ManagedOffices = @@ROWCOUNT;
        UPDATE dbo.Employee SET SupervisorID = NULL, SupervisionStartDate = NULL WHERE SupervisorID = @EmpID;
        SET @Subordinates = @@ROWCOUNT;
        UPDATE dbo.Employee
        SET OfficeID = @NewOfficeID, WorkStartDate = CAST(GETDATE() AS DATE), SupervisorID = @NewSupervisorID,
            SupervisionStartDate = CASE WHEN @NewSupervisorID IS NULL THEN NULL ELSE CAST(GETDATE() AS DATE) END
        WHERE EmpID = @EmpID;
        COMMIT;
        SELECT @EmpID AS EmpID, @NewOfficeID AS NewOfficeID, @ManagedOffices AS OfficesHandedOver, @Subordinates AS SubordinatesReleased;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO

-- Raise the priority of complaints left open too long (set-based; returns what changed).
CREATE OR ALTER PROCEDURE dbo.usp_EscalateComplaints @OpenDays INT = 3
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @changed TABLE (ComplaintID INT, OldPriority NVARCHAR(10), NewPriority NVARCHAR(10));
    UPDATE dbo.Complaint
    SET Priority = CASE Priority WHEN N'عادی' THEN N'مهم' ELSE N'فوری' END
    OUTPUT inserted.ComplaintID, deleted.Priority, inserted.Priority INTO @changed
    WHERE FollowUpStatus <> N'بسته' AND Priority <> N'فوری' AND RegisterDate < DATEADD(DAY, -@OpenDays, SYSDATETIME());
    SELECT c.ComplaintID, x.Subject, c.OldPriority, c.NewPriority FROM @changed c JOIN dbo.Complaint x ON x.ComplaintID = c.ComplaintID;
END;
GO

-- Repair box statuses so they match the contracts (maintenance; set-based).
CREATE OR ALTER PROCEDURE dbo.usp_RecalculateBoxStatuses
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @fixed TABLE (OfficeID INT, BoxNo INT, OldStatus NVARCHAR(15), NewStatus NVARCHAR(15));
    UPDATE b SET Status = CASE WHEN a.HasActive = 1 THEN N'اجاره‌شده' ELSE N'آزاد' END
    OUTPUT inserted.OfficeID, inserted.BoxNo, deleted.Status, inserted.Status INTO @fixed
    FROM dbo.POBox b
    CROSS APPLY (SELECT CASE WHEN EXISTS (SELECT 1 FROM dbo.Rental r WHERE r.OfficeID = b.OfficeID AND r.BoxNo = b.BoxNo AND r.ContractStatus = N'فعال')
                             THEN 1 ELSE 0 END AS HasActive) a
    WHERE b.Status <> N'خراب'
      AND b.Status <> CASE WHEN a.HasActive = 1 THEN N'اجاره‌شده' ELSE N'آزاد' END;
    SELECT (SELECT COUNT(*) FROM @fixed) AS FixedBoxes;
    SELECT * FROM @fixed;
END;
GO

/* =====================================================================
   D. TRANSACTIONS: multi-step business operations
   ===================================================================== */
-- Open a box rental: contract + first key to the customer + first payment, all or nothing.
CREATE OR ALTER PROCEDURE dbo.usp_OpenBoxRental
    @CustomerID INT, @OfficeID INT, @BoxNo INT, @ClerkID INT, @Months INT = 12,
    @FirstPayment DECIMAL(15,0) = NULL, @Method NVARCHAR(10) = N'نقدی', @Bank NVARCHAR(50) = NULL,
    @TransactionNo VARCHAR(30) = NULL, @ContractNo INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF @Months NOT BETWEEN 1 AND 60 THROW 50530, N'مدت قرارداد باید بین ۱ تا ۶۰ ماه باشد.', 1;
    DECLARE @Start DATE = CAST(GETDATE() AS DATE);
    DECLARE @End DATE = DATEADD(MONTH, @Months, @Start), @Amount DECIMAL(15,0), @Key TINYINT, @Code VARCHAR(30);
    SELECT @Amount = ROUND(t.AnnualFee * (1 - t.DiscountPercent / 100.0) * @Months / 12.0 + t.Deposit, -3)
    FROM dbo.POBox b JOIN dbo.Tariff t ON t.TariffID = b.TariffID WHERE b.OfficeID = @OfficeID AND b.BoxNo = @BoxNo;
    IF @Amount IS NULL THROW 50531, N'صندوق یافت نشد.', 1;
    IF EXISTS (SELECT 1 FROM dbo.POBox WHERE OfficeID = @OfficeID AND BoxNo = @BoxNo AND Status <> N'آزاد')
        THROW 50538, N'این صندوق آزاد نیست (اجاره‌شده یا خراب).', 1;
    BEGIN TRY
        BEGIN TRAN;
        INSERT dbo.Rental (CustomerID, OfficeID, BoxNo, StartDate, EndDate, ContractAmount, ClerkID)
        VALUES (@CustomerID, @OfficeID, @BoxNo, @Start, @End, @Amount, @ClerkID);       -- tr_Rental_Validate: clerk, box, overlap
        SET @ContractNo = CAST(SCOPE_IDENTITY() AS INT);

        SELECT TOP (1) @Key = KeyNo FROM dbo.BoxKey WITH (UPDLOCK)
        WHERE OfficeID = @OfficeID AND BoxNo = @BoxNo AND Status = N'نزد اداره' ORDER BY KeyNo;
        IF @Key IS NULL
        BEGIN
            SET @Key = ISNULL((SELECT MAX(KeyNo) FROM dbo.BoxKey WHERE OfficeID = @OfficeID AND BoxNo = @BoxNo), 0) + 1;
            INSERT dbo.BoxKey (OfficeID, BoxNo, KeyNo, SerialNo, KeyType, IssueDate, Status)
            VALUES (@OfficeID, @BoxNo, @Key, CONCAT('K-', @OfficeID, '-', @BoxNo, '-', @ContractNo), N'اصلی', @Start, N'نزد مشتری');
        END
        ELSE
            UPDATE dbo.BoxKey SET Status = N'نزد مشتری', IssueDate = @Start, ReturnDate = NULL
            WHERE OfficeID = @OfficeID AND BoxNo = @BoxNo AND KeyNo = @Key;               -- tr_BoxKey_Rules

        IF ISNULL(@FirstPayment, 0) > 0
        BEGIN
            SET @Code = 'PAY' + CONVERT(CHAR(6), GETDATE(), 12) + RIGHT('000000' + CAST(NEXT VALUE FOR dbo.seq_PaymentNo AS VARCHAR(10)), 6);
            INSERT dbo.Payment (TrackingCode, Amount, Method, Bank, TransactionNo, ContractNo, InstallmentNo)
            VALUES (@Code, @FirstPayment, @Method, @Bank, @TransactionNo, @ContractNo, 1);   -- tr_Payment_Validate: not above amount
        END;
        COMMIT;
        SELECT @ContractNo AS ContractNo, @Amount AS ContractAmount, @End AS EndDate, @Key AS KeyNo, @Code AS PaymentCode,
               dbo.fn_RentalBalance(@ContractNo) AS Balance;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO

-- Renew: the current contract is finished and a new one for the same box starts the next day,
-- with the amount from the current tariff (transaction).
CREATE OR ALTER PROCEDURE dbo.usp_RenewRental @ContractNo INT, @Months INT = 12, @ClerkID INT = NULL, @NewContractNo INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @Cust INT, @Office INT, @Box INT, @End DATE, @Clerk INT, @Status NVARCHAR(15), @Amount DECIMAL(15,0);
    SELECT @Cust = CustomerID, @Office = OfficeID, @Box = BoxNo, @End = EndDate, @Clerk = ISNULL(@ClerkID, ClerkID), @Status = ContractStatus
    FROM dbo.Rental WHERE ContractNo = @ContractNo;
    IF @Status IS NULL THROW 50532, N'قرارداد یافت نشد.', 1;
    IF @Status <> N'فعال' THROW 50533, N'فقط قرارداد فعال قابل تمدید است.', 1;
    IF dbo.fn_RentalBalance(@ContractNo) > 0 THROW 50534, N'ابتدا مانده قرارداد فعلی را تسویه کنید.', 1;
    SELECT @Amount = ROUND(t.AnnualFee * (1 - t.DiscountPercent / 100.0) * @Months / 12.0, -3)
    FROM dbo.POBox b JOIN dbo.Tariff t ON t.TariffID = b.TariffID WHERE b.OfficeID = @Office AND b.BoxNo = @Box;
    DECLARE @NewStart DATE = CASE WHEN @End > CAST(GETDATE() AS DATE) THEN @End ELSE CAST(GETDATE() AS DATE) END;
    BEGIN TRY
        BEGIN TRAN;
        -- Keys stay with the customer: mark them as reissued after the old contract ends.
        DECLARE @keys TABLE (KeyNo TINYINT);
        INSERT @keys SELECT KeyNo FROM dbo.BoxKey WHERE OfficeID = @Office AND BoxNo = @Box AND Status = N'نزد مشتری';
        UPDATE dbo.Rental SET ContractStatus = N'پایان‌یافته', EndDate = CASE WHEN EndDate > @NewStart THEN @NewStart ELSE EndDate END
        WHERE ContractNo = @ContractNo;                       -- tr_Rental_KeyReturn returns the keys
        INSERT dbo.Rental (CustomerID, OfficeID, BoxNo, StartDate, EndDate, ContractAmount, ClerkID)
        VALUES (@Cust, @Office, @Box, @NewStart, DATEADD(MONTH, @Months, @NewStart), @Amount, @Clerk);
        SET @NewContractNo = CAST(SCOPE_IDENTITY() AS INT);
        UPDATE k SET Status = N'نزد مشتری', IssueDate = CAST(GETDATE() AS DATE), ReturnDate = NULL
        FROM dbo.BoxKey k JOIN @keys x ON x.KeyNo = k.KeyNo WHERE k.OfficeID = @Office AND k.BoxNo = @Box;
        COMMIT;
        SELECT @ContractNo AS OldContractNo, @NewContractNo AS NewContractNo, @NewStart AS StartDate,
               DATEADD(MONTH, @Months, @NewStart) AS EndDate, @Amount AS ContractAmount;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO

-- Move a customer to another box (e.g. the old one is broken): cancel the old contract,
-- open one for the rest of the period on the new box, carry the paid amount over, set the old box broken.
CREATE OR ALTER PROCEDURE dbo.usp_MoveRentalToBox @ContractNo INT, @NewBoxNo INT, @MarkOldBroken BIT = 1, @NewContractNo INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @Cust INT, @Office INT, @OldBox INT, @End DATE, @Clerk INT, @Amount DECIMAL(15,0), @Status NVARCHAR(15), @Paid DECIMAL(38,0);
    SELECT @Cust = CustomerID, @Office = OfficeID, @OldBox = BoxNo, @End = EndDate, @Clerk = ClerkID, @Amount = ContractAmount, @Status = ContractStatus
    FROM dbo.Rental WHERE ContractNo = @ContractNo;
    IF @Status IS NULL OR @Status <> N'فعال' THROW 50535, N'قرارداد فعالی با این شماره یافت نشد.', 1;
    IF @NewBoxNo = @OldBox THROW 50536, N'صندوق جدید با صندوق فعلی یکی است.', 1;
    SELECT @Paid = Paid FROM dbo.v_RentalBalance WHERE ContractNo = @ContractNo;
    BEGIN TRY
        BEGIN TRAN;
        UPDATE dbo.Rental SET ContractStatus = N'لغوشده' WHERE ContractNo = @ContractNo;     -- frees old box, returns keys
        INSERT dbo.Rental (CustomerID, OfficeID, BoxNo, StartDate, EndDate, ContractAmount, ClerkID)
        VALUES (@Cust, @Office, @NewBoxNo, CAST(GETDATE() AS DATE),
                CASE WHEN @End > CAST(GETDATE() AS DATE) THEN @End ELSE DATEADD(MONTH, 1, CAST(GETDATE() AS DATE)) END,
                CASE WHEN @Amount < @Paid THEN @Paid ELSE @Amount END, @Clerk);
        SET @NewContractNo = CAST(SCOPE_IDENTITY() AS INT);
        IF @Paid > 0
            INSERT dbo.Payment (TrackingCode, Amount, Method, ContractNo, InstallmentNo, PayStatus)
            VALUES ('MOVE' + CAST(@ContractNo AS VARCHAR(10)) + '-' + CAST(@NewContractNo AS VARCHAR(10)), @Paid, N'نقدی', @NewContractNo, 1, N'موفق');
        IF @MarkOldBroken = 1
            UPDATE dbo.POBox SET Status = N'خراب' WHERE OfficeID = @Office AND BoxNo = @OldBox;
        COMMIT;
        SELECT @ContractNo AS OldContractNo, @NewContractNo AS NewContractNo, @NewBoxNo AS NewBoxNo, @Paid AS CarriedOverPayment;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO

-- Cancel with settlement: pending payments fail, the contract is cancelled (keys return via trigger)
-- and the refund (paid minus used share) is calculated with fn_RentalRefundAmount.
CREATE OR ALTER PROCEDURE dbo.usp_CancelRentalWithSettlement @ContractNo INT, @Refund DECIMAL(19,0) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Rental WHERE ContractNo = @ContractNo AND ContractStatus = N'فعال')
        THROW 50537, N'قرارداد فعالی با این شماره یافت نشد.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SET @Refund = dbo.fn_RentalRefundAmount(@ContractNo, CAST(GETDATE() AS DATE));
        UPDATE dbo.Payment SET PayStatus = N'ناموفق' WHERE ContractNo = @ContractNo AND PayStatus = N'در انتظار';
        DECLARE @CancelledPending INT = @@ROWCOUNT;
        UPDATE dbo.Rental SET ContractStatus = N'لغوشده' WHERE ContractNo = @ContractNo;
        COMMIT;
        SELECT @ContractNo AS ContractNo, @Refund AS RefundAmount, @CancelledPending AS PendingPaymentsCancelled,
               (SELECT COUNT(*) FROM dbo.BoxKey k JOIN dbo.Rental r ON r.OfficeID = k.OfficeID AND r.BoxNo = k.BoxNo
                 WHERE r.ContractNo = @ContractNo AND k.Status = N'نزد اداره') AS KeysAtOffice;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO

-- Deliver with business rules checked up front (clear messages), then the update and a
-- tracking note in one transaction (tr_Parcel_* triggers enforce the same rules).
CREATE OR ALTER PROCEDURE dbo.usp_ProcessDelivery
    @ParcelID VARCHAR(24), @MailmanID INT, @BoxNo INT, @ReceivedBy NVARCHAR(100), @Note NVARCHAR(500) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @Status NVARCHAR(15), @Office INT, @Vehicle NVARCHAR(20);
    SELECT @Status = Status FROM dbo.Parcel WHERE ParcelID = @ParcelID;
    IF @Status IS NULL THROW 50540, N'مرسوله یافت نشد.', 1;
    IF dbo.fn_IsValidParcelTransition(@Status, N'تحویل‌شده') = 0
    BEGIN
        DECLARE @Msg NVARCHAR(200) = N'مرسوله در وضعیت «' + @Status + N'» است و قابل تحویل نیست.';
        THROW 50541, @Msg, 1;
    END;
    SELECT @Office = e.OfficeID, @Vehicle = m.PlateNo FROM dbo.Mailman m JOIN dbo.Employee e ON e.EmpID = m.EmpID WHERE m.EmpID = @MailmanID;
    IF @Office IS NULL THROW 50542, N'نامه‌رسان یافت نشد.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Rental WHERE OfficeID = @Office AND BoxNo = @BoxNo AND ContractStatus = N'فعال')
        THROW 50543, N'این صندوق در اداره نامه‌رسان قرارداد فعال ندارد.', 1;
    BEGIN TRY
        BEGIN TRAN;
        UPDATE dbo.Parcel SET Status = N'تحویل‌شده', MailmanID = @MailmanID, OfficeID = @Office, BoxNo = @BoxNo,
               ReceivedBy = @ReceivedBy, DeliveryTime = SYSDATETIME(), DeliveryStatus = N'موفق'
        WHERE ParcelID = @ParcelID;
        IF @Note IS NOT NULL
            EXEC dbo.usp_AddTrackingEvent @ParcelID = @ParcelID, @Status = N'یادداشت تحویل', @Description = @Note;
        COMMIT;
        SELECT ParcelID, Status, DeliveryTime, ReceivedBy, DeliveryHours, MailmanName, DeliveryOffice
        FROM dbo.v_ParcelFullDetails WHERE ParcelID = @ParcelID;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO

-- Daily closing: expire finished contracts, return parcels stuck in transit too long and escalate
-- old complaints. Each step has a SAVEPOINT: a failing step is undone alone, the others are kept.
CREATE OR ALTER PROCEDURE dbo.usp_DailyClosing @ReturnAfterDays INT = 30
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @log TABLE (Step NVARCHAR(100), Affected INT, Result NVARCHAR(400));
    DECLARE @n INT;
    BEGIN TRAN;
    BEGIN TRY
        SAVE TRANSACTION step1;
        UPDATE dbo.Rental SET ContractStatus = N'پایان‌یافته' WHERE ContractStatus = N'فعال' AND EndDate < CAST(GETDATE() AS DATE);
        SET @n = @@ROWCOUNT;
        INSERT @log VALUES (N'پایان قراردادهای سررسیدشده', @n, N'موفق');
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = 1 ROLLBACK TRANSACTION step1;
        INSERT @log VALUES (N'پایان قراردادهای سررسیدشده', 0, ERROR_MESSAGE());
    END CATCH;
    IF XACT_STATE() = -1 BEGIN ROLLBACK; THROW 50544, N'تراکنش بستن روزانه غیرقابل ادامه شد و برگشت خورد.', 1; END;
    BEGIN TRY
        SAVE TRANSACTION step2;
        UPDATE dbo.Parcel SET Status = N'برگشتی'
        WHERE Status = N'در حال ارسال' AND RegisterDate < DATEADD(DAY, -@ReturnAfterDays, SYSDATETIME());
        SET @n = @@ROWCOUNT;
        INSERT @log VALUES (N'برگشت مرسوله‌های معطل', @n, N'موفق');
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = 1 ROLLBACK TRANSACTION step2;
        INSERT @log VALUES (N'برگشت مرسوله‌های معطل', 0, ERROR_MESSAGE());
    END CATCH;
    IF XACT_STATE() = -1 BEGIN ROLLBACK; THROW 50544, N'تراکنش بستن روزانه غیرقابل ادامه شد و برگشت خورد.', 1; END;
    BEGIN TRY
        SAVE TRANSACTION step3;
        UPDATE dbo.Complaint SET Priority = N'فوری'
        WHERE FollowUpStatus = N'باز' AND Priority = N'مهم' AND RegisterDate < DATEADD(DAY, -7, SYSDATETIME());
        SET @n = @@ROWCOUNT;
        INSERT @log VALUES (N'فوری کردن شکایات قدیمی', @n, N'موفق');
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = 1 ROLLBACK TRANSACTION step3;
        INSERT @log VALUES (N'فوری کردن شکایات قدیمی', 0, ERROR_MESSAGE());
    END CATCH;
    IF XACT_STATE() = 1 COMMIT; ELSE IF XACT_STATE() = -1 ROLLBACK;
    SELECT Step, Affected, Result FROM @log;
END;
GO

-- Dispatch many parcels at once. The list is checked set-based into a table of type
-- dbo.ParcelIdList; valid parcels are dispatched in one statement (multi-row triggers run once).
CREATE OR ALTER PROCEDURE dbo.usp_BulkDispatchParcels @ParcelIDs NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @list dbo.ParcelIdList;
    INSERT @list (ParcelID)
    SELECT DISTINCT LTRIM(RTRIM(value)) FROM STRING_SPLIT(@ParcelIDs, N',') WHERE LTRIM(RTRIM(value)) <> N'';
    IF NOT EXISTS (SELECT 1 FROM @list) THROW 50545, N'هیچ کد رهگیری وارد نشده است.', 1;
    DECLARE @report TABLE (ParcelID VARCHAR(24), Result NVARCHAR(100));
    INSERT @report
    SELECT l.ParcelID, CASE WHEN p.ParcelID IS NULL THEN N'یافت نشد'
                            WHEN p.Status <> N'ثبت‌شده' THEN N'رد شد: وضعیت ' + p.Status
                            ELSE N'ارسال شد' END
    FROM @list l LEFT JOIN dbo.Parcel p ON p.ParcelID = l.ParcelID;
    BEGIN TRY
        BEGIN TRAN;
        UPDATE p SET Status = N'در حال ارسال'
        FROM dbo.Parcel p JOIN @report r ON r.ParcelID = p.ParcelID WHERE r.Result = N'ارسال شد';
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH;
    SELECT ParcelID, Result FROM @report ORDER BY ParcelID;
END;
GO

-- Can a parcel move to a status? OUTPUT parameters for callers, one row for the UI.
CREATE OR ALTER PROCEDURE dbo.usp_ValidateParcelTransition
    @ParcelID VARCHAR(24), @NewStatus NVARCHAR(15), @IsValid BIT = NULL OUTPUT, @Reason NVARCHAR(200) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Current NVARCHAR(15) = (SELECT Status FROM dbo.Parcel WHERE ParcelID = @ParcelID);
    SELECT @IsValid = CASE WHEN @Current IS NULL THEN 0 ELSE dbo.fn_IsValidParcelTransition(@Current, @NewStatus) END,
           @Reason = CASE WHEN @Current IS NULL THEN N'مرسوله یافت نشد.'
                          WHEN @Current = @NewStatus THEN N'مرسوله هم‌اکنون در همین وضعیت است.'
                          WHEN dbo.fn_IsValidParcelTransition(@Current, @NewStatus) = 1 THEN N'تغییر وضعیت مجاز است.'
                          WHEN @Current IN (N'تحویل‌شده', N'برگشتی') THEN N'وضعیت «' + @Current + N'» پایانی است.'
                          ELSE N'از «' + @Current + N'» فقط به وضعیت بعدی گردش کار می‌توان رفت.' END;
    SELECT @ParcelID AS ParcelID, @Current AS CurrentStatus, @NewStatus AS NewStatus, @IsValid AS IsValid, @Reason AS Reason;
END;
GO

/* =====================================================================
   E. CALCULATIONS
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.usp_CalculateParcelCost
    @Weight dbo.WeightKgType, @ServiceType dbo.ServiceKindType, @Priority NVARCHAR(10) = N'عادی',
    @DeclaredValue DECIMAL(15,0) = 0, @Cost DECIMAL(15,0) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    IF @Weight <= 0 THROW 50550, N'وزن باید بیشتر از صفر باشد.', 1;
    SET @Cost = dbo.fn_ParcelPostage(@Weight, @ServiceType, ISNULL(@Priority, N'عادی'), ISNULL(@DeclaredValue, 0));
    IF @Cost IS NULL THROW 50551, N'نوع سرویس نامعتبر است.', 1;
    SELECT @Weight AS Weight, @ServiceType AS ServiceType, ISNULL(@Priority, N'عادی') AS Priority, @Cost AS Postage,
           dbo.fn_ParcelSLADays(@ServiceType, ISNULL(@Priority, N'عادی')) AS SLADays;
END;
GO

-- Postage of an existing parcel, line by line.
CREATE OR ALTER PROCEDURE dbo.usp_ParcelCostBreakdown @ParcelID VARCHAR(24)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @W DECIMAL(8,3), @S NVARCHAR(10), @P NVARCHAR(10), @V DECIMAL(15,0);
    SELECT @W = Weight, @S = ServiceType, @P = Priority, @V = DeclaredValue FROM dbo.Parcel WHERE ParcelID = @ParcelID;
    IF @W IS NULL THROW 50552, N'مرسوله یافت نشد.', 1;
    DECLARE @Base DECIMAL(15,0) = dbo.fn_ParcelPostage(0.5, @S, N'عادی', 0);
    DECLARE @WeightPart DECIMAL(15,0) = dbo.fn_ParcelPostage(@W, @S, N'عادی', 0) - @Base;
    DECLARE @Total DECIMAL(15,0) = dbo.fn_ParcelPostage(@W, @S, @P, @V);
    DECLARE @Insurance DECIMAL(15,0) = CASE WHEN @S IN (N'سفارشی', N'پیشتاز', N'ویژه') THEN ROUND(@V * 0.005, -3) ELSE 0 END;
    SELECT N'هزینه پایه سرویس ' + @S AS Item, @Base AS Amount
    UNION ALL SELECT N'اضافه وزن (' + CAST(@W AS NVARCHAR(20)) + N' کیلوگرم)', @WeightPart
    UNION ALL SELECT N'اضافه‌بهای فوری (۳۰٪)', CASE WHEN @P = N'فوری' THEN @Total - @Insurance - @Base - @WeightPart ELSE 0 END
    UNION ALL SELECT N'بیمه (۰٫۵٪ ارزش اظهارشده)', @Insurance
    UNION ALL SELECT N'جمع کل', @Total;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_PaymentInstallmentPlan @ContractNo INT, @Installments INT = 4
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Rental WHERE ContractNo = @ContractNo) THROW 50553, N'قرارداد یافت نشد.', 1;
    SELECT * FROM dbo.fn_RentalPaymentSchedule(@ContractNo, @Installments) ORDER BY InstallmentNo;
END;
GO

-- Statement of account: every successful payment with a running balance (window SUM).
CREATE OR ALTER PROCEDURE dbo.usp_CustomerBalanceStatement @CustomerID INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT r.ContractNo, r.ContractAmount, p.PayDate, p.TrackingCode, p.Method, p.Amount,
           SUM(p.Amount) OVER (PARTITION BY r.ContractNo ORDER BY p.PayDate, p.TrackingCode ROWS UNBOUNDED PRECEDING) AS PaidToDate,
           r.ContractAmount - SUM(p.Amount) OVER (PARTITION BY r.ContractNo ORDER BY p.PayDate, p.TrackingCode ROWS UNBOUNDED PRECEDING) AS BalanceAfter
    FROM dbo.Rental r
    JOIN dbo.Payment p ON p.ContractNo = r.ContractNo AND p.PayStatus = N'موفق'
    WHERE r.CustomerID = @CustomerID
    ORDER BY r.ContractNo, p.PayDate;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_GetParcelNextActions @ParcelID VARCHAR(24)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Current NVARCHAR(15) = (SELECT Status FROM dbo.Parcel WHERE ParcelID = @ParcelID);
    IF @Current IS NULL THROW 50554, N'مرسوله یافت نشد.', 1;
    SELECT @Current AS CurrentStatus, s.NextStatus,
           CASE s.NextStatus WHEN N'در حال ارسال' THEN N'usp_DispatchParcel' WHEN N'تحویل‌شده' THEN N'usp_ProcessDelivery'
                             WHEN N'برگشتی' THEN N'usp_ReturnParcel' END AS ProcedureName
    FROM (VALUES (N'در حال ارسال'), (N'تحویل‌شده'), (N'برگشتی')) s(NextStatus)
    WHERE dbo.fn_IsValidParcelTransition(@Current, s.NextStatus) = 1 AND s.NextStatus <> @Current;
END;
GO

/* =====================================================================
   F. TRACKING AND SEARCH
   ===================================================================== */
-- Full tracking: parcel summary + timeline (two result sets).
CREATE OR ALTER PROCEDURE dbo.usp_TrackParcelFull @ParcelID VARCHAR(24)
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Parcel WHERE ParcelID = @ParcelID) THROW 50560, N'مرسوله‌ای با این کد رهگیری یافت نشد.', 1;
    SELECT ParcelID, ParcelKind, Status, ServiceType, Priority, SenderName, ReceiverName, ReceiverCity, Postage, RegisterDate,
           DeliveryTime, DeliveryHours, dbo.fn_ParcelSLADays(ServiceType, Priority) AS SLADays
    FROM dbo.v_ParcelFullDetails WHERE ParcelID = @ParcelID;
    SELECT EventNo, EventAt, Status, Location, MinutesSincePrevious FROM dbo.v_TrackingTimeline WHERE ParcelID = @ParcelID ORDER BY EventNo;
END;
GO

-- Customer search with optional filters and paging (OFFSET/FETCH); total count as OUTPUT.
CREATE OR ALTER PROCEDURE dbo.usp_SearchCustomers
    @Name NVARCHAR(100) = NULL, @CustomerType NVARCHAR(10) = NULL, @Phone VARCHAR(15) = NULL, @NationalID VARCHAR(11) = NULL,
    @PageNumber INT = 1, @PageSize INT = 20, @TotalRows INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @PageNumber = CASE WHEN @PageNumber < 1 OR @PageNumber IS NULL THEN 1 ELSE @PageNumber END;
    SET @PageSize = CASE WHEN @PageSize NOT BETWEEN 1 AND 100 OR @PageSize IS NULL THEN 20 ELSE @PageSize END;
    SELECT c.CustomerID, c.Name, c.CustomerType, c.Email, d.NationalID, d.NationalCompanyID,
           (SELECT TOP (1) Phone FROM dbo.Customer_Phone ph WHERE ph.CustomerID = c.CustomerID ORDER BY Phone) AS Phone
    INTO #found
    FROM dbo.Customer c
    JOIN dbo.v_CustomerDetails d ON d.CustomerID = c.CustomerID
    WHERE (@Name IS NULL OR c.Name LIKE N'%' + @Name + N'%')
      AND (@CustomerType IS NULL OR c.CustomerType = @CustomerType)
      AND (@Phone IS NULL OR EXISTS (SELECT 1 FROM dbo.Customer_Phone ph WHERE ph.CustomerID = c.CustomerID AND ph.Phone LIKE @Phone + '%'))
      AND (@NationalID IS NULL OR d.NationalID = @NationalID OR d.NationalCompanyID = @NationalID);
    SET @TotalRows = @@ROWCOUNT;
    SELECT * FROM #found ORDER BY Name OFFSET (@PageNumber - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_SearchRentals
    @CustomerName NVARCHAR(100) = NULL, @OfficeID INT = NULL, @Status NVARCHAR(15) = NULL,
    @EndBefore DATE = NULL, @OnlyUnpaid BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SELECT r.ContractNo, c.Name AS CustomerName, o.OfficeName, r.BoxNo, r.StartDate, r.EndDate, r.ContractStatus,
           b.ContractAmount, b.Paid, b.Balance
    FROM dbo.Rental r
    JOIN dbo.Customer c        ON c.CustomerID = r.CustomerID
    JOIN dbo.PostOffice o      ON o.OfficeID = r.OfficeID
    JOIN dbo.v_RentalBalance b ON b.ContractNo = r.ContractNo
    WHERE (@CustomerName IS NULL OR c.Name LIKE N'%' + @CustomerName + N'%')
      AND (@OfficeID IS NULL OR r.OfficeID = @OfficeID)
      AND (@Status IS NULL OR r.ContractStatus = @Status)
      AND (@EndBefore IS NULL OR r.EndDate <= @EndBefore)
      AND (ISNULL(@OnlyUnpaid, 0) = 0 OR b.Balance > 0)
    ORDER BY r.EndDate
    OPTION (RECOMPILE);
END;
GO

-- History of a record from the audit log; status changes extracted from the JSON (JSON_VALUE).
CREATE OR ALTER PROCEDURE dbo.usp_AuditTrail @TableName SYSNAME, @RecordKey NVARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT AuditID, ChangedAt, ChangedBy,
           CASE Action WHEN 'I' THEN N'درج' WHEN 'U' THEN N'ویرایش' ELSE N'حذف' END AS ActionName,
           COALESCE(JSON_VALUE(OldData, '$.Status'), JSON_VALUE(OldData, '$.ContractStatus'),
                    JSON_VALUE(OldData, '$.PayStatus'), JSON_VALUE(OldData, '$.FollowUpStatus')) AS OldStatus,
           COALESCE(JSON_VALUE(NewData, '$.Status'), JSON_VALUE(NewData, '$.ContractStatus'),
                    JSON_VALUE(NewData, '$.PayStatus'), JSON_VALUE(NewData, '$.FollowUpStatus')) AS NewStatus,
           OldData, NewData
    FROM dbo.AuditLog
    WHERE TableName = @TableName AND RecordKey = @RecordKey
    ORDER BY AuditID;
END;
GO

/* =====================================================================
   G. REPORTS AND ANALYTICS
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.usp_OfficeRevenueByDateRange @FromDate DATE, @ToDate DATE, @GrandTotal DECIMAL(19,0) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    IF @ToDate < @FromDate THROW 50570, N'تاریخ پایان باید بعد از تاریخ شروع باشد.', 1;
    SELECT o.OfficeID, o.OfficeName, dbo.fn_OfficeRevenue(o.OfficeID, @FromDate, @ToDate) AS Revenue
    INTO #rev FROM dbo.PostOffice o;
    SELECT @GrandTotal = SUM(Revenue) FROM #rev;
    SELECT OfficeID, OfficeName, Revenue,
           CAST(100.0 * Revenue / NULLIF(@GrandTotal, 0) AS DECIMAL(5,1)) AS SharePercent,
           RANK() OVER (ORDER BY Revenue DESC) AS RevenueRank
    FROM #rev ORDER BY Revenue DESC;
END;
GO

-- Employee performance by role in a period: clerks by contracts, mailmen by deliveries.
CREATE OR ALTER PROCEDURE dbo.usp_EmployeePerformance @FromDate DATE = NULL, @ToDate DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET @FromDate = ISNULL(@FromDate, DATEADD(YEAR, -1, CAST(GETDATE() AS DATE)));
    SET @ToDate = ISNULL(@ToDate, CAST(GETDATE() AS DATE));
    WITH work AS (
        SELECT c.EmpID, N'متصدی' AS RoleName, COUNT(r.ContractNo) AS Tasks, ISNULL(SUM(r.ContractAmount), 0) AS Value, CAST(NULL AS DECIMAL(10,1)) AS AvgHours
        FROM dbo.Clerk c LEFT JOIN dbo.Rental r ON r.ClerkID = c.EmpID AND r.RegisterDate BETWEEN @FromDate AND @ToDate
        GROUP BY c.EmpID
        UNION ALL
        SELECT m.EmpID, N'نامه‌رسان', COUNT(p.ParcelID), ISNULL(SUM(dbo.fn_ParcelPostage(p.Weight, p.ServiceType, p.Priority, p.DeclaredValue)), 0),
               CAST(AVG(dbo.fn_DeliveryHours(p.RegisterDate, p.DeliveryTime)) AS DECIMAL(10,1))
        FROM dbo.Mailman m LEFT JOIN dbo.Parcel p ON p.MailmanID = m.EmpID AND p.Status = N'تحویل‌شده'
             AND CAST(p.DeliveryTime AS DATE) BETWEEN @FromDate AND @ToDate
        GROUP BY m.EmpID
    )
    SELECT w.EmpID, e.FirstName + N' ' + e.LastName AS FullName, o.OfficeName, w.RoleName, w.Tasks, w.Value, w.AvgHours,
           RANK() OVER (PARTITION BY w.RoleName ORDER BY w.Tasks DESC) AS RankInRole,
           CAST(100.0 * w.Tasks / NULLIF(AVG(w.Tasks * 1.0) OVER (PARTITION BY w.RoleName), 0) AS DECIMAL(6,1)) AS PercentOfRoleAverage
    FROM work w JOIN dbo.Employee e ON e.EmpID = w.EmpID JOIN dbo.PostOffice o ON o.OfficeID = e.OfficeID
    ORDER BY w.RoleName, RankInRole;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_DelayedParcels @ServiceType NVARCHAR(10) = NULL, @MinDaysOverdue INT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SELECT * FROM dbo.v_DelayedParcels
    WHERE (@ServiceType IS NULL OR ServiceType = @ServiceType) AND DaysOverdue >= ISNULL(@MinDaysOverdue, 0)
    ORDER BY DaysOverdue DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_AverageDeliveryTime @GroupBy NVARCHAR(20) = N'service'
AS
BEGIN
    SET NOCOUNT ON;
    IF @GroupBy NOT IN (N'service', N'mailman', N'office', N'priority')
        THROW 50571, N'گروه‌بندی باید service، mailman، office یا priority باشد.', 1;
    SELECT CASE @GroupBy WHEN N'service' THEN ServiceType WHEN N'mailman' THEN MailmanName
                         WHEN N'office' THEN DeliveryOffice ELSE Priority END AS GroupName,
           COUNT(*) AS Delivered, CAST(AVG(DeliveryHours) AS DECIMAL(10,1)) AS AvgHours,
           MIN(DeliveryHours) AS FastestHours, MAX(DeliveryHours) AS SlowestHours,
           SUM(CASE WHEN SLAResult = N'به‌موقع' THEN 1 ELSE 0 END) AS OnTime
    FROM dbo.v_DeliveredParcels
    GROUP BY CASE @GroupBy WHEN N'service' THEN ServiceType WHEN N'mailman' THEN MailmanName
                           WHEN N'office' THEN DeliveryOffice ELSE Priority END
    ORDER BY AvgHours;
END;
GO

-- Shipment volume per day / month / year in a range.
CREATE OR ALTER PROCEDURE dbo.usp_ParcelVolumeReport @Period NVARCHAR(10) = N'month', @FromDate DATE = NULL, @ToDate DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @Period NOT IN (N'day', N'month', N'year') THROW 50572, N'دوره باید day، month یا year باشد.', 1;
    SELECT CASE @Period WHEN N'day' THEN CONVERT(CHAR(10), SendDate, 23) WHEN N'month' THEN CONVERT(CHAR(7), SendDate, 23)
                        ELSE CAST(YEAR(SendDate) AS CHAR(4)) END AS PeriodLabel,
           COUNT(*) AS ParcelCount,
           SUM(CASE WHEN Status = N'تحویل‌شده' THEN 1 ELSE 0 END) AS Delivered,
           SUM(CASE WHEN Status = N'برگشتی' THEN 1 ELSE 0 END) AS Returned,
           CAST(SUM(Weight) AS DECIMAL(12,3)) AS TotalWeight,
           SUM(Postage) AS Postage
    FROM dbo.fn_ParcelsByStatus(NULL, @FromDate, @ToDate)
    GROUP BY CASE @Period WHEN N'day' THEN CONVERT(CHAR(10), SendDate, 23) WHEN N'month' THEN CONVERT(CHAR(7), SendDate, 23)
                          ELSE CAST(YEAR(SendDate) AS CHAR(4)) END
    ORDER BY PeriodLabel;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_FrequentCustomers @MinParcels INT = 1, @TopN INT = 10
AS
BEGIN
    SET NOCOUNT ON;
    SELECT TOP (@TopN) h.CustomerID, h.Name, h.CustomerType, h.TotalParcels, h.Delivered, h.TotalPostage, h.LastSendDate,
           DENSE_RANK() OVER (ORDER BY h.TotalParcels DESC) AS ParcelRank
    FROM dbo.v_CustomerParcelHistory h
    WHERE h.TotalParcels >= ISNULL(@MinParcels, 1)
    ORDER BY h.TotalParcels DESC, h.TotalPostage DESC;
END;
GO

-- Composite ranking of offices: revenue, occupancy and deliveries each scored 0–100, weighted.
CREATE OR ALTER PROCEDURE dbo.usp_RankOffices @RevenueWeight DECIMAL(5,2) = 0.5, @OccupancyWeight DECIMAL(5,2) = 0.3, @DeliveryWeight DECIMAL(5,2) = 0.2
AS
BEGIN
    SET NOCOUNT ON;
    WITH base AS (
        SELECT p.OfficeID, p.OfficeName, p.Revenue, p.Deliveries, ISNULL(o.OccupancyPercent, 0) AS Occupancy
        FROM dbo.v_OfficePerformance p JOIN dbo.v_OfficeBoxOccupancy o ON o.OfficeID = p.OfficeID
    ), scored AS (
        SELECT *, 100.0 * Revenue / NULLIF(MAX(Revenue) OVER (), 0) AS RevenueScore,
                  100.0 * Deliveries / NULLIF(MAX(Deliveries) OVER (), 0) AS DeliveryScore
        FROM base
    )
    SELECT OfficeID, OfficeName, Revenue, Occupancy, Deliveries,
           CAST(ISNULL(RevenueScore, 0) * @RevenueWeight + Occupancy * @OccupancyWeight + ISNULL(DeliveryScore, 0) * @DeliveryWeight AS DECIMAL(6,1)) AS Score,
           RANK() OVER (ORDER BY ISNULL(RevenueScore, 0) * @RevenueWeight + Occupancy * @OccupancyWeight + ISNULL(DeliveryScore, 0) * @DeliveryWeight DESC) AS OfficeRank
    FROM scored ORDER BY OfficeRank;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_PaymentStatistics @FromDate DATE = NULL, @ToDate DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.Method, p.PayStatus, COUNT(*) AS PaymentCount, SUM(p.Amount) AS TotalAmount,
           CAST(AVG(p.Amount) AS DECIMAL(19,0)) AS AvgAmount, MAX(p.Amount) AS MaxAmount,
           CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER () AS DECIMAL(5,1)) AS SharePercent
    FROM dbo.Payment p
    WHERE (@FromDate IS NULL OR p.PayDate >= @FromDate) AND (@ToDate IS NULL OR p.PayDate < DATEADD(DAY, 1, CAST(@ToDate AS DATETIME2)))
    GROUP BY GROUPING SETS ((p.Method, p.PayStatus), (p.Method), ())
    ORDER BY GROUPING(p.Method), p.Method, GROUPING(p.PayStatus), p.PayStatus;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_UnpaidRentals @MinBalance DECIMAL(15,0) = 1, @TotalOutstanding DECIMAL(19,0) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @TotalOutstanding = ISNULL(SUM(Balance), 0) FROM dbo.v_UnpaidRentals WHERE Balance >= @MinBalance;
    SELECT *, CASE WHEN DaysToEnd < 0 THEN N'سررسید گذشته' WHEN DaysToEnd <= 30 THEN N'نزدیک سررسید' ELSE N'عادی' END AS Urgency
    FROM dbo.v_UnpaidRentals WHERE Balance >= @MinBalance ORDER BY DaysToEnd;
END;
GO

-- Two offices side by side (metrics as rows; built from the multi-statement function).
CREATE OR ALTER PROCEDURE dbo.usp_CompareOffices @OfficeA INT, @OfficeB INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT a.Metric, a.MetricValue AS OfficeA, b.MetricValue AS OfficeB, b.MetricValue - a.MetricValue AS Difference
    FROM dbo.fn_OfficeStatistics(@OfficeA) a JOIN dbo.fn_OfficeStatistics(@OfficeB) b ON b.SortOrder = a.SortOrder
    ORDER BY a.SortOrder;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ParcelTrend @Months INT = 12
AS
BEGIN
    SET NOCOUNT ON;
    SELECT MonthStart, ParcelCount, Delivered, PreviousMonth, Change,
           CAST(100.0 * Change / NULLIF(PreviousMonth, 0) AS DECIMAL(8,1)) AS GrowthPercent,
           CAST(AVG(ParcelCount * 1.0) OVER (ORDER BY MonthStart ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS DECIMAL(10,1)) AS MovingAvg3
    FROM dbo.v_MonthlyParcelStats
    WHERE MonthStart >= DATEADD(MONTH, -@Months, DATEFROMPARTS(YEAR(GETDATE()), MONTH(GETDATE()), 1))
    ORDER BY MonthStart;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_DeliverySuccessRate @FromDate DATE = NULL, @ToDate DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT ServiceType,
           SUM(CASE WHEN Status = N'تحویل‌شده' THEN 1 ELSE 0 END) AS Delivered,
           SUM(CASE WHEN Status = N'برگشتی' THEN 1 ELSE 0 END) AS Returned,
           SUM(CASE WHEN Status IN (N'ثبت‌شده', N'در حال ارسال') THEN 1 ELSE 0 END) AS OpenCount,
           CAST(100.0 * SUM(CASE WHEN Status = N'تحویل‌شده' THEN 1 ELSE 0 END)
                / NULLIF(SUM(CASE WHEN Status IN (N'تحویل‌شده', N'برگشتی') THEN 1 ELSE 0 END), 0) AS DECIMAL(5,1)) AS SuccessRate
    FROM dbo.fn_ParcelsByStatus(NULL, @FromDate, @ToDate)
    GROUP BY ROLLUP (ServiceType)
    ORDER BY GROUPING(ServiceType), ServiceType;
END;
GO

-- Everything about one customer (four result sets).
CREATE OR ALTER PROCEDURE dbo.usp_CustomerActivityReport @CustomerID INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Customer WHERE CustomerID = @CustomerID) THROW 50573, N'مشتری یافت نشد.', 1;
    SELECT * FROM dbo.v_CustomerActivity WHERE CustomerID = @CustomerID;
    SELECT * FROM dbo.fn_CustomerRentals(@CustomerID) ORDER BY StartDate DESC;
    SELECT * FROM dbo.fn_CustomerParcels(@CustomerID) ORDER BY RegisterDate DESC;
    SELECT ComplaintID, Subject, Priority, FollowUpStatus, RegisterDate FROM dbo.Complaint WHERE CustomerID = @CustomerID ORDER BY RegisterDate DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ParcelStatusDistribution
AS
BEGIN
    SET NOCOUNT ON;
    SELECT Status, COUNT(*) AS ParcelCount,
           CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER () AS DECIMAL(5,1)) AS SharePercent,
           CAST(AVG(Weight) AS DECIMAL(10,3)) AS AvgWeight
    FROM dbo.Parcel GROUP BY Status ORDER BY ParcelCount DESC;
END;
GO

-- Financial summary of a year: one row per month in a temp table, then totals.
CREATE OR ALTER PROCEDURE dbo.usp_FinancialSummary @Year INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET @Year = ISNULL(@Year, YEAR(GETDATE()));
    CREATE TABLE #months (MonthNo INT PRIMARY KEY, Collected DECIMAL(19,0) NOT NULL DEFAULT 0, Failed DECIMAL(19,0) NOT NULL DEFAULT 0,
                          NewContracts INT NOT NULL DEFAULT 0, ContractValue DECIMAL(19,0) NOT NULL DEFAULT 0);
    INSERT #months (MonthNo) SELECT TOP (12) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) FROM sys.all_objects;
    UPDATE m SET Collected = ISNULL(x.Collected, 0), Failed = ISNULL(x.Failed, 0)
    FROM #months m
    LEFT JOIN (SELECT MONTH(PayDate) AS MonthNo,
                      SUM(CASE WHEN PayStatus = N'موفق' THEN Amount ELSE 0 END) AS Collected,
                      SUM(CASE WHEN PayStatus = N'ناموفق' THEN Amount ELSE 0 END) AS Failed
               FROM dbo.Payment WHERE YEAR(PayDate) = @Year GROUP BY MONTH(PayDate)) x ON x.MonthNo = m.MonthNo;
    UPDATE m SET NewContracts = ISNULL(x.Cnt, 0), ContractValue = ISNULL(x.Val, 0)
    FROM #months m
    LEFT JOIN (SELECT MONTH(RegisterDate) AS MonthNo, COUNT(*) AS Cnt, SUM(ContractAmount) AS Val
               FROM dbo.Rental WHERE YEAR(RegisterDate) = @Year AND ContractStatus <> N'لغوشده' GROUP BY MONTH(RegisterDate)) x ON x.MonthNo = m.MonthNo;
    SELECT MonthNo, Collected, Failed, NewContracts, ContractValue,
           SUM(Collected) OVER (ORDER BY MonthNo ROWS UNBOUNDED PRECEDING) AS CollectedToDate
    FROM #months ORDER BY MonthNo;
    SELECT @Year AS ReportYear, SUM(Collected) AS TotalCollected, SUM(Failed) AS TotalFailed, SUM(NewContracts) AS NewContracts,
           (SELECT ISNULL(SUM(Balance), 0) FROM dbo.v_UnpaidRentals) AS OutstandingNow,
           CAST(100.0 * SUM(Collected) / NULLIF(SUM(ContractValue), 0) AS DECIMAL(6,1)) AS CollectionRatio
    FROM #months;
END;
GO

-- Dashboard figures as OUTPUT parameters (for callers) and one row (for the UI).
CREATE OR ALTER PROCEDURE dbo.usp_DashboardStats
    @Parcels INT = NULL OUTPUT, @Revenue DECIMAL(19,0) = NULL OUTPUT, @OpenComplaints INT = NULL OUTPUT, @DelayedParcels INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @Parcels = Parcels, @Revenue = Revenue, @OpenComplaints = OpenComplaints, @DelayedParcels = DelayedParcels
    FROM dbo.v_ManagementDashboard;
    SELECT * FROM dbo.v_ManagementDashboard;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ComplaintStatistics
AS
BEGIN
    SET NOCOUNT ON;
    SELECT Channel, Priority, Total, OpenCount, InReview, Closed, AvgResponseHours,
           CAST(100.0 * Closed / NULLIF(Total, 0) AS DECIMAL(5,1)) AS ClosedPercent
    FROM dbo.v_ComplaintStatistics ORDER BY Total DESC;
    SELECT ComplaintID, Subject, Priority, CustomerName, AgeDays FROM dbo.v_ComplaintDetails
    WHERE FollowUpStatus <> N'بسته' ORDER BY AgeDays DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_RentalRenewalCandidates @Days INT = 30
AS
BEGIN
    SET NOCOUNT ON;
    SELECT r.ContractNo, c.Name AS CustomerName, c.Email,
           (SELECT TOP (1) Phone FROM dbo.Customer_Phone ph WHERE ph.CustomerID = c.CustomerID ORDER BY Phone) AS Phone,
           o.OfficeName, r.BoxNo, r.EndDate, DATEDIFF(DAY, CAST(GETDATE() AS DATE), r.EndDate) AS DaysLeft,
           dbo.fn_RentalBalance(r.ContractNo) AS Balance,
           CASE WHEN dbo.fn_RentalBalance(r.ContractNo) > 0 THEN N'ابتدا تسویه' ELSE N'آماده تمدید' END AS Recommendation
    FROM dbo.Rental r JOIN dbo.Customer c ON c.CustomerID = r.CustomerID JOIN dbo.PostOffice o ON o.OfficeID = r.OfficeID
    WHERE r.ContractStatus = N'فعال' AND r.EndDate <= DATEADD(DAY, @Days, CAST(GETDATE() AS DATE))
    ORDER BY r.EndDate;
END;
GO

-- Mailman workload over the last N days compared with the team average.
CREATE OR ALTER PROCEDURE dbo.usp_MailmanWorkload @Days INT = 30
AS
BEGIN
    SET NOCOUNT ON;
    WITH w AS (
        SELECT m.EmpID, e.FirstName + N' ' + e.LastName AS MailmanName, m.DeliveryArea,
               COUNT(p.ParcelID) AS Deliveries, CAST(ISNULL(SUM(p.Weight), 0) AS DECIMAL(12,3)) AS TotalWeight
        FROM dbo.Mailman m JOIN dbo.Employee e ON e.EmpID = m.EmpID
        LEFT JOIN dbo.Parcel p ON p.MailmanID = m.EmpID AND p.DeliveryTime >= DATEADD(DAY, -@Days, SYSDATETIME())
        GROUP BY m.EmpID, e.FirstName, e.LastName, m.DeliveryArea
    )
    SELECT *, CAST(AVG(Deliveries * 1.0) OVER () AS DECIMAL(10,1)) AS TeamAverage,
           CASE WHEN Deliveries > 1.5 * AVG(Deliveries * 1.0) OVER () THEN N'پرکار'
                WHEN Deliveries < 0.5 * AVG(Deliveries * 1.0) OVER () THEN N'کم‌کار' ELSE N'متعادل' END AS LoadLevel
    FROM w ORDER BY Deliveries DESC;
END;
GO

-- Fleet alerts: insurance, mailman licence and service mileage.
CREATE OR ALTER PROCEDURE dbo.usp_FleetStatusReport @AlertDays INT = 30, @ServiceKm INT = 10000
AS
BEGIN
    SET NOCOUNT ON;
    SELECT f.PlateNo, f.Model, f.Status, f.MailmanName, f.InsuranceDaysLeft, f.KmSinceAssignment,
           DATEDIFF(DAY, CAST(GETDATE() AS DATE), m.LicenseExpiry) AS LicenseDaysLeft,
           CONCAT_WS(N' | ',
               CASE WHEN f.InsuranceDaysLeft < 0 THEN N'بیمه منقضی' WHEN f.InsuranceDaysLeft <= @AlertDays THEN N'تمدید بیمه' END,
               CASE WHEN DATEDIFF(DAY, CAST(GETDATE() AS DATE), m.LicenseExpiry) <= @AlertDays THEN N'تمدید گواهینامه' END,
               CASE WHEN f.KmSinceAssignment >= @ServiceKm THEN N'نیاز به سرویس' END) AS Alerts
    FROM dbo.v_VehicleFleetStatus f LEFT JOIN dbo.Mailman m ON m.PlateNo = f.PlateNo
    ORDER BY f.InsuranceDaysLeft;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_TariffComparison
AS
BEGIN
    SET NOCOUNT ON;
    SELECT t.TariffID, t.Title, t.BoxSize, t.Validity, t.AnnualFee, t.DiscountedAnnualFee, t.FirstYearTotal, t.BoxCount,
           (SELECT COUNT(*) FROM dbo.Rental r JOIN dbo.POBox b ON b.OfficeID = r.OfficeID AND b.BoxNo = r.BoxNo
             WHERE b.TariffID = t.TariffID AND r.ContractStatus = N'فعال') AS ActiveRentals,
           (SELECT ISNULL(SUM(p.Amount), 0) FROM dbo.Payment p JOIN dbo.Rental r ON r.ContractNo = p.ContractNo
             JOIN dbo.POBox b ON b.OfficeID = r.OfficeID AND b.BoxNo = r.BoxNo
             WHERE b.TariffID = t.TariffID AND p.PayStatus = N'موفق') AS Revenue
    FROM dbo.v_TariffEffectiveFee t ORDER BY t.BoxSize, t.TariffID;
END;
GO

-- RFM segmentation: recency, frequency and monetary scores with NTILE.
CREATE OR ALTER PROCEDURE dbo.usp_CustomerSegmentation
AS
BEGIN
    SET NOCOUNT ON;
    WITH rfm AS (
        SELECT CustomerID, Name, CustomerType,
               DATEDIFF(DAY, ISNULL(LastActivity, JoinDate), SYSDATETIME()) AS RecencyDays,
               RentalCount + ParcelCount AS Frequency, TotalPaid AS Monetary
        FROM dbo.v_CustomerActivity
    ), scored AS (
        SELECT *, NTILE(3) OVER (ORDER BY RecencyDays DESC) AS R, NTILE(3) OVER (ORDER BY Frequency) AS F, NTILE(3) OVER (ORDER BY Monetary) AS M
        FROM rfm
    )
    SELECT CustomerID, Name, CustomerType, RecencyDays, Frequency, Monetary, R, F, M,
           CASE WHEN R + F + M >= 8 THEN N'وفادار' WHEN R + F + M >= 6 THEN N'فعال'
                WHEN R = 1 THEN N'در معرض ریزش' ELSE N'کم‌فعالیت' END AS Segment
    FROM scored ORDER BY R + F + M DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_OfficeCapacityReport
AS
BEGIN
    SET NOCOUNT ON;
    SELECT o.OfficeID, o.OfficeName, o.BoxCapacity, x.TotalBoxes, o.BoxCapacity - x.TotalBoxes AS FreeSlots,
           x.FreeBoxes, x.RentedBoxes, x.BrokenBoxes, x.OccupancyPercent,
           CASE WHEN x.OccupancyPercent >= 80 AND o.BoxCapacity - x.TotalBoxes > 0 THEN N'نصب صندوق جدید'
                WHEN x.OccupancyPercent >= 80 THEN N'افزایش ظرفیت'
                WHEN x.BrokenBoxes > 0 THEN N'تعمیر صندوق‌های خراب' ELSE N'—' END AS Recommendation
    FROM dbo.PostOffice o JOIN dbo.v_OfficeBoxOccupancy x ON x.OfficeID = o.OfficeID
    ORDER BY x.OccupancyPercent DESC;
END;
GO

-- Province / region figures with subtotals (ROLLUP).
CREATE OR ALTER PROCEDURE dbo.usp_RegionPerformance
AS
BEGIN
    SET NOCOUNT ON;
    SELECT CASE WHEN GROUPING(r.ProvinceName) = 1 THEN N'کل کشور' ELSE r.ProvinceName END AS ProvinceName,
           CASE WHEN GROUPING(r.RegionName) = 1 AND GROUPING(r.ProvinceName) = 0 THEN N'جمع استان'
                WHEN GROUPING(r.RegionName) = 1 THEN N'—' ELSE r.RegionName END AS RegionName,
           COUNT(DISTINCT o.OfficeID) AS Offices,
           SUM(ISNULL(p.Revenue, 0)) AS Revenue,
           SUM(ISNULL(p.Deliveries, 0)) AS Deliveries
    FROM dbo.Region r
    LEFT JOIN dbo.PostOffice o ON o.RegionID = r.RegionID
    LEFT JOIN dbo.v_OfficePerformance p ON p.OfficeID = o.OfficeID
    GROUP BY ROLLUP (r.ProvinceName, r.RegionName)
    ORDER BY GROUPING(r.ProvinceName), r.ProvinceName, GROUPING(r.RegionName), r.RegionName;
END;
GO

-- Revenue per office (rows) and month (columns) for a year: dynamic PIVOT with sp_executesql.
CREATE OR ALTER PROCEDURE dbo.usp_MonthlyRevenuePivot @Year INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET @Year = ISNULL(@Year, YEAR(GETDATE()));
    DECLARE @cols NVARCHAR(MAX) = N'', @select NVARCHAR(MAX) = N'', @sql NVARCHAR(MAX);
    SELECT @cols = @cols + CASE WHEN @cols = N'' THEN N'' ELSE N',' END + QUOTENAME(m),
           @select = @select + N', ISNULL(' + QUOTENAME(m) + N', 0) AS ' + QUOTENAME(N'M' + m)
    FROM (SELECT DISTINCT RIGHT('0' + CAST(MONTH(PayDate) AS VARCHAR(2)), 2) AS m
          FROM dbo.Payment WHERE YEAR(PayDate) = @Year AND PayStatus = N'موفق') x
    ORDER BY m;
    IF @cols = N''
    BEGIN
        SELECT @Year AS ReportYear, N'در این سال پرداخت موفقی ثبت نشده است.' AS Message;
        RETURN;
    END;
    SET @sql = N'SELECT OfficeName' + @select + N'
        FROM (SELECT o.OfficeName, RIGHT(''0'' + CAST(MONTH(p.PayDate) AS VARCHAR(2)), 2) AS m, p.Amount
              FROM dbo.Payment p JOIN dbo.Rental r ON r.ContractNo = p.ContractNo JOIN dbo.PostOffice o ON o.OfficeID = r.OfficeID
              WHERE YEAR(p.PayDate) = @Year AND p.PayStatus = N''موفق'') s
        PIVOT (SUM(Amount) FOR m IN (' + @cols + N')) pv ORDER BY OfficeName;';
    EXEC sp_executesql @sql, N'@Year INT', @Year = @Year;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_SalaryStatistics @OfficeID INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT o.OfficeName, e.Position, COUNT(*) AS Headcount, CAST(AVG(e.Salary) AS DECIMAL(19,0)) AS AvgSalary,
           MIN(e.Salary) AS MinSalary, MAX(e.Salary) AS MaxSalary, CAST(STDEV(e.Salary) AS DECIMAL(19,0)) AS StdDev,
           SUM(e.Salary) + ISNULL(SUM(m.ManagementBonus), 0) AS MonthlyCost
    FROM dbo.Employee e JOIN dbo.PostOffice o ON o.OfficeID = e.OfficeID LEFT JOIN dbo.Manager m ON m.EmpID = e.EmpID
    WHERE @OfficeID IS NULL OR e.OfficeID = @OfficeID
    GROUP BY ROLLUP (o.OfficeName, e.Position)
    ORDER BY GROUPING(o.OfficeName), o.OfficeName, GROUPING(e.Position), e.Position;
END;
GO

-- Span of control: direct and total (indirect) reports of every supervisor (multi-statement TVF).
CREATE OR ALTER PROCEDURE dbo.usp_SupervisorSpanOfControl
AS
BEGIN
    SET NOCOUNT ON;
    SELECT s.EmpID, s.FirstName + N' ' + s.LastName AS SupervisorName, s.Position,
           (SELECT COUNT(*) FROM dbo.Employee e WHERE e.SupervisorID = s.EmpID) AS DirectReports,
           (SELECT COUNT(*) FROM dbo.fn_EmployeeSubordinates(s.EmpID)) AS TotalReports,
           (SELECT MAX(Depth) FROM dbo.fn_EmployeeSubordinates(s.EmpID)) AS Levels
    FROM dbo.Employee s
    WHERE EXISTS (SELECT 1 FROM dbo.Employee e WHERE e.SupervisorID = s.EmpID)
    ORDER BY TotalReports DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ParcelWeightDistribution
AS
BEGIN
    SET NOCOUNT ON;
    SELECT b.Bucket, COUNT(p.ParcelID) AS ParcelCount, CAST(ISNULL(AVG(p.Weight), 0) AS DECIMAL(10,3)) AS AvgWeight
    FROM (VALUES (1, N'تا ۱۰۰ گرم', 0, 0.1), (2, N'۱۰۰ گرم تا ۱ کیلو', 0.1, 1), (3, N'۱ تا ۵ کیلو', 1, 5),
                 (4, N'۵ تا ۱۰ کیلو', 5, 10), (5, N'بیش از ۱۰ کیلو', 10, 100000)) b(SortOrder, Bucket, MinW, MaxW)
    LEFT JOIN dbo.Parcel p ON p.Weight > b.MinW AND p.Weight <= b.MaxW
    GROUP BY b.SortOrder, b.Bucket ORDER BY b.SortOrder;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_TopRoutes @TopN INT = 10
AS
BEGIN
    SET NOCOUNT ON;
    SELECT TOP (@TopN) SenderCity, ReceiverCity, ParcelCount, Delivered, AvgDeliveryHours,
           RANK() OVER (ORDER BY ParcelCount DESC) AS RouteRank
    FROM dbo.v_ParcelRoutes ORDER BY ParcelCount DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ParcelSLACompliance
AS
BEGIN
    SET NOCOUNT ON;
    SELECT ServiceType, Priority, COUNT(*) AS Delivered,
           SUM(CASE WHEN SLAResult = N'به‌موقع' THEN 1 ELSE 0 END) AS OnTime,
           CAST(100.0 * SUM(CASE WHEN SLAResult = N'به‌موقع' THEN 1 ELSE 0 END) / COUNT(*) AS DECIMAL(5,1)) AS CompliancePercent,
           MAX(SLADays) AS SLADays, CAST(AVG(DeliveryHours) AS DECIMAL(10,1)) AS AvgHours
    FROM dbo.v_DeliveredParcels GROUP BY ServiceType, Priority ORDER BY CompliancePercent;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_KeyInventory @OfficeID INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT * FROM dbo.v_KeyStatusSummary WHERE @OfficeID IS NULL OR OfficeID = @OfficeID;
    SELECT k.OfficeID, k.BoxNo, k.KeyNo, k.SerialNo, k.KeyType, k.Status, k.IssueDate
    FROM dbo.BoxKey k WHERE k.Status = N'مفقود' AND (@OfficeID IS NULL OR k.OfficeID = @OfficeID);
END;
GO

-- What happened in one office on one day.
CREATE OR ALTER PROCEDURE dbo.usp_OfficeDailyReport @OfficeID INT, @ReportDate DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET @ReportDate = ISNULL(@ReportDate, CAST(GETDATE() AS DATE));
    SELECT (SELECT OfficeName FROM dbo.PostOffice WHERE OfficeID = @OfficeID) AS OfficeName, @ReportDate AS ReportDate,
           (SELECT COUNT(*) FROM dbo.Rental WHERE OfficeID = @OfficeID AND RegisterDate = @ReportDate) AS NewContracts,
           (SELECT ISNULL(SUM(p.Amount), 0) FROM dbo.Payment p JOIN dbo.Rental r ON r.ContractNo = p.ContractNo
             WHERE r.OfficeID = @OfficeID AND CAST(p.PayDate AS DATE) = @ReportDate AND p.PayStatus = N'موفق') AS Collected,
           (SELECT COUNT(*) FROM dbo.Parcel WHERE OfficeID = @OfficeID AND CAST(DeliveryTime AS DATE) = @ReportDate) AS Deliveries,
           (SELECT COUNT(*) FROM dbo.BoxKey WHERE OfficeID = @OfficeID AND IssueDate = @ReportDate) AS KeysIssued;
END;
GO

-- Data quality: finds inconsistencies that constraints alone would not catch (or older data).
CREATE OR ALTER PROCEDURE dbo.usp_DataQualityCheck
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @issues TABLE (CheckName NVARCHAR(200), RecordKey NVARCHAR(100), Detail NVARCHAR(400));
    INSERT @issues SELECT N'مشتری بدون زیرنوع', CAST(c.CustomerID AS NVARCHAR(20)), c.Name
    FROM dbo.Customer c WHERE NOT EXISTS (SELECT 1 FROM dbo.IndividualCustomer i WHERE i.CustomerID = c.CustomerID)
                          AND NOT EXISTS (SELECT 1 FROM dbo.OrganizationCustomer o WHERE o.CustomerID = c.CustomerID);
    INSERT @issues SELECT N'مرسوله بدون نوع (نامه/بسته)', p.ParcelID, p.ReceiverName
    FROM dbo.Parcel p WHERE NOT EXISTS (SELECT 1 FROM dbo.Letter l WHERE l.ParcelID = p.ParcelID)
                        AND NOT EXISTS (SELECT 1 FROM dbo.Package k WHERE k.ParcelID = p.ParcelID);
    INSERT @issues SELECT N'مرسوله بدون رویداد رهگیری', p.ParcelID, p.Status
    FROM dbo.Parcel p WHERE NOT EXISTS (SELECT 1 FROM dbo.TrackingEvent t WHERE t.ParcelID = p.ParcelID);
    INSERT @issues SELECT N'وضعیت صندوق ناسازگار با قرارداد', CONCAT(b.OfficeID, N'-', b.BoxNo), b.Status
    FROM dbo.POBox b
    WHERE b.Status <> N'خراب'
      AND (CASE WHEN b.Status = N'اجاره‌شده' THEN 1 ELSE 0 END)
       <> (CASE WHEN EXISTS (SELECT 1 FROM dbo.Rental r WHERE r.OfficeID = b.OfficeID AND r.BoxNo = b.BoxNo AND r.ContractStatus = N'فعال') THEN 1 ELSE 0 END);
    INSERT @issues SELECT N'قرارداد فعال سررسیدگذشته', CAST(ContractNo AS NVARCHAR(20)), CONVERT(NVARCHAR(10), EndDate, 23)
    FROM dbo.v_OverdueRentals;
    INSERT @issues SELECT N'کلید نزد مشتری بدون قرارداد فعال', CONCAT(k.OfficeID, N'-', k.BoxNo, N'-', k.KeyNo), k.SerialNo
    FROM dbo.BoxKey k WHERE k.Status = N'نزد مشتری'
      AND NOT EXISTS (SELECT 1 FROM dbo.Rental r WHERE r.OfficeID = k.OfficeID AND r.BoxNo = k.BoxNo AND r.ContractStatus = N'فعال');
    INSERT @issues SELECT N'اداره بدون مدیر', CAST(OfficeID AS NVARCHAR(20)), OfficeName FROM dbo.PostOffice WHERE ManagerID IS NULL;
    INSERT @issues SELECT N'خودروی فعال با بیمه منقضی', PlateNo, CONVERT(NVARCHAR(10), InsuranceExpiry, 23)
    FROM dbo.Vehicle WHERE Status = N'فعال' AND InsuranceExpiry < CAST(GETDATE() AS DATE);
    SELECT CheckName, COUNT(*) AS Issues FROM @issues GROUP BY CheckName ORDER BY Issues DESC;
    SELECT CheckName, RecordKey, Detail FROM @issues ORDER BY CheckName, RecordKey;
END;
GO

-- Object inventory from the system catalog (for the compliance report).
CREATE OR ALTER PROCEDURE dbo.usp_DatabaseObjectInventory
AS
BEGIN
    SET NOCOUNT ON;
    SELECT N'Tables' AS ObjectType, COUNT(*) AS ObjectCount FROM sys.tables WHERE is_ms_shipped = 0
    UNION ALL SELECT N'Views', COUNT(*) FROM sys.views WHERE is_ms_shipped = 0
    UNION ALL SELECT N'Stored procedures', COUNT(*) FROM sys.procedures WHERE is_ms_shipped = 0
    UNION ALL SELECT N'Scalar functions', COUNT(*) FROM sys.objects WHERE type = 'FN'
    UNION ALL SELECT N'Inline table-valued functions', COUNT(*) FROM sys.objects WHERE type = 'IF'
    UNION ALL SELECT N'Multi-statement table-valued functions', COUNT(*) FROM sys.objects WHERE type = 'TF'
    UNION ALL SELECT N'Triggers (AFTER)', COUNT(*) FROM sys.triggers WHERE parent_class = 1 AND is_instead_of_trigger = 0
    UNION ALL SELECT N'Triggers (INSTEAD OF)', COUNT(*) FROM sys.triggers WHERE parent_class = 1 AND is_instead_of_trigger = 1
    UNION ALL SELECT N'User-defined types (alias)', COUNT(*) FROM sys.types WHERE is_user_defined = 1 AND is_table_type = 0
    UNION ALL SELECT N'User-defined table types', COUNT(*) FROM sys.types WHERE is_user_defined = 1 AND is_table_type = 1
    UNION ALL SELECT N'Rules', COUNT(*) FROM sys.objects WHERE type = 'R'
    UNION ALL SELECT N'Columns bound to a rule', COUNT(*) FROM sys.columns c JOIN sys.tables t ON t.object_id = c.object_id WHERE c.rule_object_id <> 0
    UNION ALL SELECT N'Columns using an alias type', COUNT(*) FROM sys.columns c JOIN sys.tables t ON t.object_id = c.object_id
              JOIN sys.types ty ON ty.user_type_id = c.user_type_id WHERE ty.is_user_defined = 1
    UNION ALL SELECT N'Primary keys', COUNT(*) FROM sys.key_constraints WHERE type = 'PK'
    UNION ALL SELECT N'Unique constraints', COUNT(*) FROM sys.key_constraints WHERE type = 'UQ'
    UNION ALL SELECT N'Foreign keys', COUNT(*) FROM sys.foreign_keys
    UNION ALL SELECT N'Check constraints', COUNT(*) FROM sys.check_constraints
    UNION ALL SELECT N'Default constraints', COUNT(*) FROM sys.default_constraints
    UNION ALL SELECT N'Indexes (non-PK)', COUNT(*) FROM sys.indexes i JOIN sys.tables t ON t.object_id = i.object_id
              WHERE i.is_primary_key = 0 AND i.type > 0
    UNION ALL SELECT N'Sequences', COUNT(*) FROM sys.sequences;
END;
GO

SET NOEXEC OFF;
GO
PRINT N'sql/05_procedures.sql applied.';
GO
