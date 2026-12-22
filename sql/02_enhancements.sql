-- PostOfficeDB enhancements. SQL Server 2016 SP1+.
-- Run after sql/01_schema.sql. Safe to run more than once: it only creates what is
-- missing (CREATE OR ALTER / IF NOT EXISTS) and never drops tables or deletes data.
USE PostOfficeDB;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
-- Required for filtered indexes (also correct for any client, not only SSMS).
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
GO
IF OBJECT_ID(N'dbo.Rental', N'U') IS NULL
BEGIN
    RAISERROR(N'ابتدا فایل sql/01_schema.sql را اجرا کنید.', 16, 1);
    SET NOEXEC ON;
END;
GO

/* =====================================================================
   1. Indexes on foreign keys and frequent filters
   SQL Server does not index foreign keys automatically. These support the
   joins used by views/reports and the filters used by the UI.
   ===================================================================== */
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Rental_CustomerID' AND object_id = OBJECT_ID(N'dbo.Rental'))
    CREATE INDEX IX_Rental_CustomerID ON dbo.Rental (CustomerID) INCLUDE (ContractStatus, StartDate, EndDate);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Rental_ClerkID' AND object_id = OBJECT_ID(N'dbo.Rental'))
    CREATE INDEX IX_Rental_ClerkID ON dbo.Rental (ClerkID);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Payment_ContractNo' AND object_id = OBJECT_ID(N'dbo.Payment'))
    CREATE INDEX IX_Payment_ContractNo ON dbo.Payment (ContractNo) INCLUDE (Amount, PayStatus, PayDate);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Parcel_SenderID' AND object_id = OBJECT_ID(N'dbo.Parcel'))
    CREATE INDEX IX_Parcel_SenderID ON dbo.Parcel (SenderID) INCLUDE (Status, SendDate);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Parcel_Status' AND object_id = OBJECT_ID(N'dbo.Parcel'))
    CREATE INDEX IX_Parcel_Status ON dbo.Parcel (Status, SendDate);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Parcel_MailmanID' AND object_id = OBJECT_ID(N'dbo.Parcel'))
    CREATE INDEX IX_Parcel_MailmanID ON dbo.Parcel (MailmanID) INCLUDE (DeliveryTime, RegisterDate) WHERE MailmanID IS NOT NULL;
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Employee_OfficeID' AND object_id = OBJECT_ID(N'dbo.Employee'))
    CREATE INDEX IX_Employee_OfficeID ON dbo.Employee (OfficeID);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Employee_SupervisorID' AND object_id = OBJECT_ID(N'dbo.Employee'))
    CREATE INDEX IX_Employee_SupervisorID ON dbo.Employee (SupervisorID) WHERE SupervisorID IS NOT NULL;
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Complaint_CustomerID' AND object_id = OBJECT_ID(N'dbo.Complaint'))
    CREATE INDEX IX_Complaint_CustomerID ON dbo.Complaint (CustomerID);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Complaint_Open' AND object_id = OBJECT_ID(N'dbo.Complaint'))
    CREATE INDEX IX_Complaint_Open ON dbo.Complaint (Priority, RegisterDate) WHERE FollowUpStatus <> N'بسته';
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_POBox_TariffID' AND object_id = OBJECT_ID(N'dbo.POBox'))
    CREATE INDEX IX_POBox_TariffID ON dbo.POBox (TariffID);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Mailman_PlateNo' AND object_id = OBJECT_ID(N'dbo.Mailman'))
    CREATE INDEX IX_Mailman_PlateNo ON dbo.Mailman (PlateNo) WHERE PlateNo IS NOT NULL;
GO

/* =====================================================================
   2. Sequences for readable generated codes (parcel and payment tracking)
   ===================================================================== */
IF OBJECT_ID(N'dbo.seq_ParcelNo', N'SO') IS NULL
    CREATE SEQUENCE dbo.seq_ParcelNo AS INT START WITH 1 INCREMENT BY 1 CACHE 20;
IF OBJECT_ID(N'dbo.seq_PaymentNo', N'SO') IS NULL
    CREATE SEQUENCE dbo.seq_PaymentNo AS INT START WITH 1 INCREMENT BY 1 CACHE 20;
GO

/* =====================================================================
   3. Audit log: every change to contracts, payments, parcels and complaints
   is stored as JSON (old row and new row) by AFTER triggers.
   ===================================================================== */
IF OBJECT_ID(N'dbo.AuditLog', N'U') IS NULL
CREATE TABLE dbo.AuditLog (
    AuditID    BIGINT IDENTITY(1,1) NOT NULL,
    TableName  NVARCHAR(128) NOT NULL,
    Action     CHAR(1)       NOT NULL,
    RecordKey  NVARCHAR(100) NOT NULL,
    OldData    NVARCHAR(MAX) NULL,
    NewData    NVARCHAR(MAX) NULL,
    ChangedAt  DATETIME2(0)  NOT NULL CONSTRAINT DF_AuditLog_ChangedAt DEFAULT SYSDATETIME(),
    ChangedBy  NVARCHAR(128) NOT NULL CONSTRAINT DF_AuditLog_ChangedBy DEFAULT SUSER_SNAME(),
    CONSTRAINT PK_AuditLog        PRIMARY KEY (AuditID),
    CONSTRAINT CK_AuditLog_Action CHECK (Action IN ('I', 'U', 'D')),
    CONSTRAINT CK_AuditLog_Json   CHECK ((OldData IS NULL OR ISJSON(OldData) = 1) AND (NewData IS NULL OR ISJSON(NewData) = 1))
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_AuditLog_Record' AND object_id = OBJECT_ID(N'dbo.AuditLog'))
    CREATE INDEX IX_AuditLog_Record ON dbo.AuditLog (TableName, RecordKey, ChangedAt);
GO

CREATE OR ALTER TRIGGER dbo.tr_Rental_Audit ON dbo.Rental AFTER INSERT, UPDATE, DELETE AS
BEGIN
    SET NOCOUNT ON;
    INSERT dbo.AuditLog (TableName, Action, RecordKey, OldData, NewData)
    SELECT N'Rental',
           CASE WHEN d.ContractNo IS NULL THEN 'I' WHEN i.ContractNo IS NULL THEN 'D' ELSE 'U' END,
           CAST(COALESCE(i.ContractNo, d.ContractNo) AS NVARCHAR(100)),
           (SELECT x.* FROM deleted x WHERE x.ContractNo = d.ContractNo FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           (SELECT x.* FROM inserted x WHERE x.ContractNo = i.ContractNo FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM inserted i
    FULL OUTER JOIN deleted d ON d.ContractNo = i.ContractNo;
END;
GO

CREATE OR ALTER TRIGGER dbo.tr_Payment_Audit ON dbo.Payment AFTER INSERT, UPDATE, DELETE AS
BEGIN
    SET NOCOUNT ON;
    INSERT dbo.AuditLog (TableName, Action, RecordKey, OldData, NewData)
    SELECT N'Payment',
           CASE WHEN d.TrackingCode IS NULL THEN 'I' WHEN i.TrackingCode IS NULL THEN 'D' ELSE 'U' END,
           CAST(COALESCE(i.TrackingCode, d.TrackingCode) AS NVARCHAR(100)),
           (SELECT x.* FROM deleted x WHERE x.TrackingCode = d.TrackingCode FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           (SELECT x.* FROM inserted x WHERE x.TrackingCode = i.TrackingCode FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM inserted i
    FULL OUTER JOIN deleted d ON d.TrackingCode = i.TrackingCode;
END;
GO

CREATE OR ALTER TRIGGER dbo.tr_Parcel_Audit ON dbo.Parcel AFTER INSERT, UPDATE, DELETE AS
BEGIN
    SET NOCOUNT ON;
    INSERT dbo.AuditLog (TableName, Action, RecordKey, OldData, NewData)
    SELECT N'Parcel',
           CASE WHEN d.ParcelID IS NULL THEN 'I' WHEN i.ParcelID IS NULL THEN 'D' ELSE 'U' END,
           CAST(COALESCE(i.ParcelID, d.ParcelID) AS NVARCHAR(100)),
           (SELECT x.* FROM deleted x WHERE x.ParcelID = d.ParcelID FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           (SELECT x.* FROM inserted x WHERE x.ParcelID = i.ParcelID FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM inserted i
    FULL OUTER JOIN deleted d ON d.ParcelID = i.ParcelID;
END;
GO

CREATE OR ALTER TRIGGER dbo.tr_Complaint_Audit ON dbo.Complaint AFTER INSERT, UPDATE, DELETE AS
BEGIN
    SET NOCOUNT ON;
    INSERT dbo.AuditLog (TableName, Action, RecordKey, OldData, NewData)
    SELECT N'Complaint',
           CASE WHEN d.ComplaintID IS NULL THEN 'I' WHEN i.ComplaintID IS NULL THEN 'D' ELSE 'U' END,
           CAST(COALESCE(i.ComplaintID, d.ComplaintID) AS NVARCHAR(100)),
           (SELECT x.* FROM deleted x WHERE x.ComplaintID = d.ComplaintID FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           (SELECT x.* FROM inserted x WHERE x.ComplaintID = i.ComplaintID FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM inserted i
    FULL OUTER JOIN deleted d ON d.ComplaintID = i.ComplaintID;
END;
GO

CREATE OR ALTER VIEW dbo.v_AuditLog AS
SELECT AuditID, TableName,
       CASE Action WHEN 'I' THEN N'درج' WHEN 'U' THEN N'ویرایش' ELSE N'حذف' END AS ActionName,
       RecordKey, ChangedAt, ChangedBy, OldData, NewData
FROM dbo.AuditLog;
GO

/* =====================================================================
   4. Disjoint specialization of Parcel: a parcel is a Letter OR a Package.
   (Customer subtypes are already disjoint through CustomerType.)
   ===================================================================== */
CREATE OR ALTER TRIGGER dbo.tr_Letter_Disjoint ON dbo.Letter AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.Parcel p ON p.ParcelID = i.ParcelID WHERE p.Weight > 2)
        THROW 50122, N'وزن نامه نمی‌تواند بیشتر از ۲ کیلوگرم باشد؛ آن را به‌عنوان «بسته» ثبت کنید.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.Package p ON p.ParcelID = i.ParcelID)
        THROW 50120, N'این مرسوله قبلاً به‌عنوان «بسته» ثبت شده است؛ یک مرسوله نمی‌تواند هم نامه و هم بسته باشد.', 1;
END;
GO
CREATE OR ALTER TRIGGER dbo.tr_Package_Disjoint ON dbo.Package AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.Letter l ON l.ParcelID = i.ParcelID)
        THROW 50121, N'این مرسوله قبلاً به‌عنوان «نامه» ثبت شده است؛ یک مرسوله نمی‌تواند هم نامه و هم بسته باشد.', 1;
END;
GO

/* =====================================================================
   5. Parcel tracking
   - tr_Parcel_Tracking writes a TrackingEvent automatically when a parcel is
     registered and whenever its Status changes.
   - usp_AddTrackingEvent records a manual event (e.g. «رسید به مرکز مبادلات»).
   EventNo is MAX+1 per parcel. Event time is "now", but never earlier than or
   equal to the parcel's last event, so UQ_TrackingEvent_Time never collides.
   ===================================================================== */
CREATE OR ALTER TRIGGER dbo.tr_Parcel_Tracking ON dbo.Parcel AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Now DATETIME2(0) = SYSDATETIME();
    WITH changed AS (
        SELECT i.ParcelID, i.Status, i.OfficeID, i.ReceivedBy
        FROM inserted i
        LEFT JOIN deleted d ON d.ParcelID = i.ParcelID
        WHERE d.ParcelID IS NULL OR d.Status <> i.Status
    ), nextEvent AS (
        SELECT c.ParcelID, c.Status, c.OfficeID, c.ReceivedBy,
               ISNULL(t.MaxNo, 0) + 1 AS NextNo,
               CASE WHEN t.LastAt >= @Now THEN DATEADD(SECOND, 1, t.LastAt) ELSE @Now END AS EventAt
        FROM changed c
        OUTER APPLY (
            SELECT MAX(e.EventNo) AS MaxNo,
                   MAX(DATEADD(SECOND, DATEDIFF(SECOND, CAST('00:00:00' AS TIME(0)), e.EventTime), CAST(e.EventDate AS DATETIME2(0)))) AS LastAt
            FROM dbo.TrackingEvent e
            WHERE e.ParcelID = c.ParcelID
        ) t
    )
    INSERT dbo.TrackingEvent (ParcelID, EventNo, EventDate, EventTime, Status, Location, Description)
    SELECT n.ParcelID, n.NextNo, CAST(n.EventAt AS DATE), CAST(n.EventAt AS TIME(0)),
           CASE n.Status
                WHEN N'ثبت‌شده'     THEN N'مرسوله ثبت شد'
                WHEN N'در حال ارسال' THEN N'مرسوله ارسال شد و در مسیر است'
                WHEN N'تحویل‌شده'   THEN N'مرسوله تحویل شد'
                WHEN N'برگشتی'      THEN N'مرسوله به فرستنده برگشت داده شد'
                ELSE n.Status END,
           o.OfficeName,
           CASE WHEN n.Status = N'تحویل‌شده' THEN N'تحویل‌گیرنده: ' + ISNULL(n.ReceivedBy, N'—')
                ELSE N'ثبت خودکار توسط سیستم' END
    FROM nextEvent n
    LEFT JOIN dbo.PostOffice o ON o.OfficeID = n.OfficeID;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_AddTrackingEvent
    @ParcelID    VARCHAR(24),
    @Status      NVARCHAR(50),
    @Location    NVARCHAR(100) = NULL,
    @Description NVARCHAR(500) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF NULLIF(LTRIM(RTRIM(@Status)), N'') IS NULL
        THROW 50130, N'متن وضعیت رویداد الزامی است.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Parcel WHERE ParcelID = @ParcelID)
        THROW 50131, N'مرسوله‌ای با این کد رهگیری یافت نشد.', 1;

    DECLARE @Now DATETIME2(0) = SYSDATETIME(), @LastAt DATETIME2(0), @NextNo INT;
    BEGIN TRAN;
        -- Lock the parcel's events so two clerks cannot take the same EventNo.
        SELECT @NextNo = ISNULL(MAX(EventNo), 0) + 1,
               @LastAt = MAX(DATEADD(SECOND, DATEDIFF(SECOND, CAST('00:00:00' AS TIME(0)), EventTime), CAST(EventDate AS DATETIME2(0))))
        FROM dbo.TrackingEvent WITH (UPDLOCK, HOLDLOCK)
        WHERE ParcelID = @ParcelID;
        IF @LastAt >= @Now SET @Now = DATEADD(SECOND, 1, @LastAt);
        INSERT dbo.TrackingEvent (ParcelID, EventNo, EventDate, EventTime, Status, Location, Description)
        VALUES (@ParcelID, @NextNo, CAST(@Now AS DATE), CAST(@Now AS TIME(0)), @Status, @Location, @Description);
    COMMIT;
    SELECT @ParcelID AS ParcelID, @NextNo AS EventNo, @Now AS EventAt;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_TrackParcel
    @ParcelID VARCHAR(24)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT EventNo, EventDate, EventTime, Status, Location, Description
    FROM dbo.TrackingEvent
    WHERE ParcelID = @ParcelID
    ORDER BY EventNo;
END;
GO

/* =====================================================================
   6. Atomic business operations (one transaction each)
   ===================================================================== */
-- A customer and its subtype row are inserted together or not at all.
CREATE OR ALTER PROCEDURE dbo.usp_CreateIndividualCustomer
    @Name       NVARCHAR(150),
    @NationalID CHAR(10),
    @Phone      VARCHAR(15)  = NULL,
    @Email      VARCHAR(100) = NULL,
    @PostalCode CHAR(10)     = NULL,
    @BirthDate  DATE         = NULL,
    @Gender     NVARCHAR(3)  = NULL,
    @FatherName NVARCHAR(50) = NULL,
    @Occupation NVARCHAR(50) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRAN;
            INSERT dbo.Customer (Name, CustomerType, Email, PostalCode)
            VALUES (@Name, N'حقیقی', @Email, @PostalCode);
            DECLARE @CustomerID INT = CAST(SCOPE_IDENTITY() AS INT);
            INSERT dbo.IndividualCustomer (CustomerID, NationalID, BirthDate, Gender, FatherName, Occupation)
            VALUES (@CustomerID, @NationalID, @BirthDate, @Gender, @FatherName, @Occupation);
            IF NULLIF(@Phone, '') IS NOT NULL
                INSERT dbo.Customer_Phone (CustomerID, Phone) VALUES (@CustomerID, @Phone);
        COMMIT;
        SELECT @CustomerID AS CustomerID, @Name AS Name, N'حقیقی' AS CustomerType;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_CreateOrganizationCustomer
    @CompanyName       NVARCHAR(150),
    @RegNo             VARCHAR(20),
    @NationalCompanyID CHAR(11),
    @EconomicCode      VARCHAR(14),
    @Representative    NVARCHAR(100) = NULL,
    @ActivityType      NVARCHAR(50)  = NULL,
    @Phone             VARCHAR(15)   = NULL,
    @Email             VARCHAR(100)  = NULL,
    @PostalCode        CHAR(10)      = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRAN;
            INSERT dbo.Customer (Name, CustomerType, Email, PostalCode)
            VALUES (@CompanyName, N'حقوقی', @Email, @PostalCode);
            DECLARE @CustomerID INT = CAST(SCOPE_IDENTITY() AS INT);
            INSERT dbo.OrganizationCustomer (CustomerID, RegNo, CompanyName, NationalCompanyID, EconomicCode, Representative, ActivityType)
            VALUES (@CustomerID, @RegNo, @CompanyName, @NationalCompanyID, @EconomicCode, @Representative, @ActivityType);
            IF NULLIF(@Phone, '') IS NOT NULL
                INSERT dbo.Customer_Phone (CustomerID, Phone) VALUES (@CustomerID, @Phone);
        COMMIT;
        SELECT @CustomerID AS CustomerID, @CompanyName AS Name, N'حقوقی' AS CustomerType;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO

-- A parcel and its Letter/Package row together; tracking code generated from a SEQUENCE.
CREATE OR ALTER PROCEDURE dbo.usp_RegisterParcel
    @SenderID           INT,
    @ParcelKind         NVARCHAR(10),
    @ReceiverName       NVARCHAR(100),
    @Weight             DECIMAL(8,3),
    @ReceiverPhone      VARCHAR(15)   = NULL,
    @ReceiverPostalCode CHAR(10)      = NULL,
    @DeclaredValue      DECIMAL(15,0) = NULL,
    @Priority           NVARCHAR(10)  = NULL,
    @ServiceType        NVARCHAR(10)  = NULL,
    @LetterType         NVARCHAR(10)  = NULL,
    @PageCount          SMALLINT      = NULL,
    @EnvelopeSize       NVARCHAR(10)  = NULL,
    @Content            NVARCHAR(200) = NULL,
    @Length             DECIMAL(7,2)  = NULL,
    @Width              DECIMAL(7,2)  = NULL,
    @Height             DECIMAL(7,2)  = NULL,
    @IsFragile          BIT           = NULL,
    @PackagingType      NVARCHAR(30)  = NULL,
    @ParcelID           VARCHAR(24)   = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF @ParcelKind IS NULL OR @ParcelKind NOT IN (N'نامه', N'بسته')
        THROW 50140, N'نوع مرسوله باید «نامه» یا «بسته» باشد.', 1;
    IF @ParcelKind = N'بسته' AND (@Length IS NULL OR @Width IS NULL OR @Height IS NULL)
        THROW 50141, N'برای بسته، طول، عرض و ارتفاع الزامی است.', 1;

    BEGIN TRY
        BEGIN TRAN;
            IF NULLIF(@ParcelID, '') IS NULL
            BEGIN
                DECLARE @Seq INT;
                SET @ParcelID = NULL;
                WHILE @ParcelID IS NULL OR EXISTS (SELECT 1 FROM dbo.Parcel WHERE ParcelID = @ParcelID)
                BEGIN
                    SET @Seq = NEXT VALUE FOR dbo.seq_ParcelNo;
                    SET @ParcelID = 'IR' + CONVERT(CHAR(6), GETDATE(), 12) + RIGHT('000000' + CAST(@Seq AS VARCHAR(10)), 6);
                END;
            END;
            INSERT dbo.Parcel (ParcelID, Weight, ReceiverName, ReceiverPhone, ReceiverPostalCode,
                               DeclaredValue, Priority, ServiceType, SenderID)
            VALUES (@ParcelID, @Weight, @ReceiverName, @ReceiverPhone, @ReceiverPostalCode,
                    ISNULL(@DeclaredValue, 0), ISNULL(@Priority, N'عادی'), ISNULL(@ServiceType, N'عادی'), @SenderID);
            IF @ParcelKind = N'نامه'
                INSERT dbo.Letter (ParcelID, LetterType, PageCount, EnvelopeSize)
                VALUES (@ParcelID, ISNULL(@LetterType, N'عادی'), @PageCount, @EnvelopeSize);
            ELSE
                INSERT dbo.Package (ParcelID, Content, Length, Width, Height, IsFragile, PackagingType)
                VALUES (@ParcelID, @Content, @Length, @Width, @Height, ISNULL(@IsFragile, 0), @PackagingType);
        COMMIT;
        SELECT @ParcelID AS ParcelID, @ParcelKind AS ParcelKind;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO

-- Same parameters as before; @Amount may now be left empty: it is then
-- computed from the box tariff (discounted annual fee per started year + deposit).
CREATE OR ALTER PROCEDURE dbo.usp_CreateRental
    @CustomerID INT,
    @OfficeID   INT,
    @BoxNo      INT,
    @StartDate  DATE,
    @EndDate    DATE,
    @Amount     DECIMAL(15,0) = NULL,
    @ClerkID    INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @BoxStatus NVARCHAR(15);
    SELECT @BoxStatus = Status FROM dbo.POBox WHERE OfficeID = @OfficeID AND BoxNo = @BoxNo;
    IF @BoxStatus IS NULL
        THROW 50150, N'صندوقی با این شماره در این اداره وجود ندارد.', 1;
    IF @BoxStatus = N'خراب'
        THROW 50151, N'این صندوق خراب است و قابل اجاره نیست.', 1;
    IF @BoxStatus = N'اجاره‌شده'
        THROW 50152, N'این صندوق در حال حاضر قرارداد فعال دارد.', 1;
    IF @EndDate <= @StartDate
        THROW 50153, N'تاریخ پایان باید بعد از تاریخ شروع باشد.', 1;

    IF @Amount IS NULL
        SELECT @Amount = ROUND(t.AnnualFee * (1 - t.DiscountPercent / 100.0)
                               * CEILING(DATEDIFF(DAY, @StartDate, @EndDate) / 365.0) + t.Deposit, 0)
        FROM dbo.POBox b
        JOIN dbo.Tariff t ON t.TariffID = b.TariffID
        WHERE b.OfficeID = @OfficeID AND b.BoxNo = @BoxNo;

    INSERT dbo.Rental (CustomerID, OfficeID, BoxNo, StartDate, EndDate, ContractAmount, ClerkID)
    VALUES (@CustomerID, @OfficeID, @BoxNo, @StartDate, @EndDate, @Amount, @ClerkID);
    -- SCOPE_IDENTITY, not @@IDENTITY: the audit trigger inserts into AuditLog (another identity).
    SELECT CAST(SCOPE_IDENTITY() AS INT) AS ContractNo, @Amount AS ContractAmount;
END;
GO

-- Same parameters as before; @TrackingCode may be left empty (generated) and the
-- installment number is assigned automatically. Rejects cancelled contracts and
-- overpayment with a clear message (the trigger still guarantees it).
CREATE OR ALTER PROCEDURE dbo.usp_RegisterPayment
    @TrackingCode  VARCHAR(30)   = NULL,
    @ContractNo    INT,
    @Amount        DECIMAL(15,0),
    @Method        NVARCHAR(10),
    @Bank          NVARCHAR(50)  = NULL,
    @TransactionNo VARCHAR(30)   = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @Status NVARCHAR(15), @Balance DECIMAL(38,0), @Installment TINYINT, @Msg NVARCHAR(300), @Seq INT;
    BEGIN TRAN;
        SELECT @Status = ContractStatus FROM dbo.Rental WITH (UPDLOCK, HOLDLOCK) WHERE ContractNo = @ContractNo;
        IF @Status IS NULL
            THROW 50160, N'قراردادی با این شماره یافت نشد.', 1;
        IF @Status = N'لغوشده'
            THROW 50161, N'برای قرارداد لغوشده نمی‌توان پرداخت ثبت کرد.', 1;
        SELECT @Balance = Balance FROM dbo.v_RentalBalance WHERE ContractNo = @ContractNo;
        IF @Amount > @Balance
        BEGIN
            SET @Msg = N'مبلغ پرداخت بیشتر از مانده قرارداد است. مانده فعلی: ' + CAST(@Balance AS NVARCHAR(40)) + N' ریال';
            THROW 50162, @Msg, 1;
        END;
        SELECT @Installment = ISNULL(MAX(InstallmentNo), 0) + 1 FROM dbo.Payment WHERE ContractNo = @ContractNo;
        IF NULLIF(@TrackingCode, '') IS NULL
        BEGIN
            SET @TrackingCode = NULL;
            WHILE @TrackingCode IS NULL OR EXISTS (SELECT 1 FROM dbo.Payment WHERE TrackingCode = @TrackingCode)
            BEGIN
                SET @Seq = NEXT VALUE FOR dbo.seq_PaymentNo;
                SET @TrackingCode = 'PAY' + CONVERT(CHAR(6), GETDATE(), 12) + RIGHT('000000' + CAST(@Seq AS VARCHAR(10)), 6);
            END;
        END;
        INSERT dbo.Payment (TrackingCode, ContractNo, Amount, Method, Bank, TransactionNo, InstallmentNo)
        VALUES (@TrackingCode, @ContractNo, @Amount, @Method, @Bank, @TransactionNo, @Installment);
    COMMIT;
    SELECT @TrackingCode AS TrackingCode, @Installment AS InstallmentNo, @Balance - @Amount AS RemainingBalance;
END;
GO

/* =====================================================================
   7. Corrected / new views and reports
   ===================================================================== */
-- Was: offices without payments were missing. Now every office appears (0 revenue).
CREATE OR ALTER VIEW dbo.v_OfficeRevenue AS
SELECT o.OfficeID, o.OfficeName,
       ISNULL(SUM(p.Amount), 0) AS Revenue,
       COUNT(p.TrackingCode)    AS PaymentCount
FROM dbo.PostOffice o
LEFT JOIN dbo.Rental  r ON r.OfficeID = o.OfficeID
LEFT JOIN dbo.Payment p ON p.ContractNo = r.ContractNo AND p.PayStatus = N'موفق'
GROUP BY o.OfficeID, o.OfficeName;
GO

-- PIVOT: box count per status for each office, plus occupancy percent.
CREATE OR ALTER VIEW dbo.v_OfficeBoxOccupancy AS
SELECT o.OfficeID, o.OfficeName, o.BoxCapacity,
       ISNULL(pv.[آزاد], 0)       AS FreeBoxes,
       ISNULL(pv.[اجاره‌شده], 0)  AS RentedBoxes,
       ISNULL(pv.[خراب], 0)       AS BrokenBoxes,
       ISNULL(pv.[آزاد], 0) + ISNULL(pv.[اجاره‌شده], 0) + ISNULL(pv.[خراب], 0) AS TotalBoxes,
       CAST(100.0 * ISNULL(pv.[اجاره‌شده], 0)
            / NULLIF(ISNULL(pv.[آزاد], 0) + ISNULL(pv.[اجاره‌شده], 0) + ISNULL(pv.[خراب], 0), 0) AS DECIMAL(5,1)) AS OccupancyPercent
FROM dbo.PostOffice o
LEFT JOIN (
    SELECT OfficeID, [آزاد], [اجاره‌شده], [خراب]
    FROM (SELECT OfficeID, Status, BoxNo FROM dbo.POBox) src
    PIVOT (COUNT(BoxNo) FOR Status IN ([آزاد], [اجاره‌شده], [خراب])) p
) pv ON pv.OfficeID = o.OfficeID;
GO

-- Window functions: ranking customers by successful payments.
CREATE OR ALTER VIEW dbo.v_CustomerPaymentRanking AS
WITH paid AS (
    SELECT c.CustomerID, c.Name, c.CustomerType,
           COUNT(DISTINCT r.ContractNo) AS ContractCount,
           ISNULL(SUM(p.Amount), 0)     AS TotalPaid
    FROM dbo.Customer c
    LEFT JOIN dbo.Rental  r ON r.CustomerID = c.CustomerID
    LEFT JOIN dbo.Payment p ON p.ContractNo = r.ContractNo AND p.PayStatus = N'موفق'
    GROUP BY c.CustomerID, c.Name, c.CustomerType
)
SELECT CustomerID, Name, CustomerType, ContractCount, TotalPaid,
       RANK()  OVER (ORDER BY TotalPaid DESC)                          AS PaymentRank,
       RANK()  OVER (PARTITION BY CustomerType ORDER BY TotalPaid DESC) AS RankInType,
       CAST(100.0 * TotalPaid / NULLIF(SUM(TotalPaid) OVER (), 0) AS DECIMAL(5,1)) AS SharePercent,
       NTILE(4) OVER (ORDER BY TotalPaid DESC)                         AS Quartile
FROM paid;
GO

-- Window functions: monthly revenue, running total and month-over-month growth.
CREATE OR ALTER VIEW dbo.v_MonthlyRevenue AS
WITH m AS (
    SELECT DATEFROMPARTS(YEAR(PayDate), MONTH(PayDate), 1) AS MonthStart,
           COUNT(*) AS PaymentCount, SUM(Amount) AS Revenue
    FROM dbo.Payment
    WHERE PayStatus = N'موفق'
    GROUP BY DATEFROMPARTS(YEAR(PayDate), MONTH(PayDate), 1)
)
SELECT MonthStart, PaymentCount, Revenue,
       SUM(Revenue) OVER (ORDER BY MonthStart ROWS UNBOUNDED PRECEDING) AS RunningTotal,
       LAG(Revenue) OVER (ORDER BY MonthStart)                         AS PreviousMonth,
       CAST(100.0 * (Revenue - LAG(Revenue) OVER (ORDER BY MonthStart))
            / NULLIF(LAG(Revenue) OVER (ORDER BY MonthStart), 0) AS DECIMAL(9,1)) AS GrowthPercent
FROM m;
GO

-- Mailman performance: delivered parcels and average delivery time.
CREATE OR ALTER VIEW dbo.v_MailmanPerformance AS
SELECT m.EmpID, e.FirstName + N' ' + e.LastName AS MailmanName, m.DeliveryArea, m.PlateNo,
       COUNT(p.ParcelID) AS DeliveredCount,
       CAST(AVG(DATEDIFF(MINUTE, p.RegisterDate, p.DeliveryTime) / 60.0) AS DECIMAL(10,1)) AS AvgDeliveryHours,
       MAX(p.DeliveryTime) AS LastDelivery
FROM dbo.Mailman m
JOIN dbo.Employee e ON e.EmpID = m.EmpID
LEFT JOIN dbo.Parcel p ON p.MailmanID = m.EmpID AND p.Status = N'تحویل‌شده'
GROUP BY m.EmpID, e.FirstName, e.LastName, m.DeliveryArea, m.PlateNo;
GO

-- Conditional aggregation: parcels per service type and status.
CREATE OR ALTER VIEW dbo.v_ParcelStatusSummary AS
SELECT ServiceType,
       COUNT(*) AS Total,
       SUM(CASE WHEN Status = N'ثبت‌شده'     THEN 1 ELSE 0 END) AS Registered,
       SUM(CASE WHEN Status = N'در حال ارسال' THEN 1 ELSE 0 END) AS InTransit,
       SUM(CASE WHEN Status = N'تحویل‌شده'   THEN 1 ELSE 0 END) AS Delivered,
       SUM(CASE WHEN Status = N'برگشتی'      THEN 1 ELSE 0 END) AS Returned,
       CAST(SUM(Weight) AS DECIMAL(12,3)) AS TotalWeight
FROM dbo.Parcel
GROUP BY ServiceType;
GO

-- OUTER APPLY + TOP: each customer's most recent parcel.
CREATE OR ALTER VIEW dbo.v_CustomerLastParcel AS
SELECT c.CustomerID, c.Name, c.CustomerType, lp.ParcelID, lp.SendDate, lp.Status, lp.ReceiverName
FROM dbo.Customer c
OUTER APPLY (
    SELECT TOP (1) p.ParcelID, p.SendDate, p.Status, p.ReceiverName
    FROM dbo.Parcel p
    WHERE p.SenderID = c.CustomerID
    ORDER BY p.RegisterDate DESC
) lp;
GO

-- Inline table-valued function: a customer's contracts with payment balance.
CREATE OR ALTER FUNCTION dbo.fn_CustomerRentals (@CustomerID INT)
RETURNS TABLE
AS RETURN (
    SELECT r.ContractNo, r.OfficeID, o.OfficeName, r.BoxNo, r.StartDate, r.EndDate,
           r.ContractStatus, r.ContractAmount, b.Paid, b.Balance
    FROM dbo.Rental r
    JOIN dbo.PostOffice o      ON o.OfficeID = r.OfficeID
    JOIN dbo.v_RentalBalance b ON b.ContractNo = r.ContractNo
    WHERE r.CustomerID = @CustomerID
);
GO

CREATE OR ALTER PROCEDURE dbo.usp_CustomerRentals
    @CustomerID INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT * FROM dbo.fn_CustomerRentals(@CustomerID) ORDER BY StartDate DESC;
END;
GO

-- ROLLUP: revenue per office and month with subtotals and a grand total.
CREATE OR ALTER PROCEDURE dbo.usp_RevenueReport
    @Year INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    WITH pay AS (
        SELECT o.OfficeName, DATEFROMPARTS(YEAR(p.PayDate), MONTH(p.PayDate), 1) AS MonthStart, p.Amount
        FROM dbo.Payment p
        JOIN dbo.Rental r     ON r.ContractNo = p.ContractNo
        JOIN dbo.PostOffice o ON o.OfficeID = r.OfficeID
        WHERE p.PayStatus = N'موفق' AND (@Year IS NULL OR YEAR(p.PayDate) = @Year)
    )
    SELECT CASE WHEN GROUPING(OfficeName) = 1 THEN N'جمع کل' ELSE OfficeName END AS OfficeName,
           CASE WHEN GROUPING(MonthStart) = 1 THEN N'همه ماه‌ها' ELSE CONVERT(CHAR(7), MonthStart, 126) END AS PayMonth,
           COUNT(*)    AS PaymentCount,
           SUM(Amount) AS Revenue
    FROM pay
    GROUP BY ROLLUP (OfficeName, MonthStart)
    ORDER BY GROUPING(OfficeName), OfficeName, GROUPING(MonthStart), MonthStart;
END;
GO

-- Recursive CTE: the supervision tree, from the top or from one employee.
CREATE OR ALTER PROCEDURE dbo.usp_EmployeeHierarchy
    @RootEmpID INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    WITH tree AS (
        SELECT e.EmpID, e.FirstName + N' ' + e.LastName AS FullName, e.Position, e.OfficeID, 0 AS Level,
               CAST(e.FirstName + N' ' + e.LastName AS NVARCHAR(4000)) AS Path
        FROM dbo.Employee e
        WHERE (@RootEmpID IS NULL AND e.SupervisorID IS NULL) OR e.EmpID = @RootEmpID
        UNION ALL
        SELECT c.EmpID, c.FirstName + N' ' + c.LastName, c.Position, c.OfficeID, t.Level + 1,
               CAST(t.Path + N' › ' + c.FirstName + N' ' + c.LastName AS NVARCHAR(4000))
        FROM dbo.Employee c
        JOIN tree t ON c.SupervisorID = t.EmpID
    )
    SELECT EmpID, REPLICATE(N'— ', Level) + FullName AS Employee, Position, OfficeID, Level, Path
    FROM tree
    ORDER BY Path
    OPTION (MAXRECURSION 100);
END;
GO

-- Catch-all search with optional filters; RECOMPILE gives a plan per filter combination.
CREATE OR ALTER PROCEDURE dbo.usp_SearchParcels
    @Query    NVARCHAR(100) = NULL,
    @Status   NVARCHAR(15)  = NULL,
    @FromDate DATE          = NULL,
    @ToDate   DATE          = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET @Query = NULLIF(LTRIM(RTRIM(@Query)), N'');
    SELECT TOP (200) p.ParcelID, p.SendDate, p.Status, p.ServiceType, p.Priority,
           c.Name AS SenderName, p.ReceiverName, p.ReceiverPhone, p.Weight
    FROM dbo.Parcel p
    JOIN dbo.Customer c ON c.CustomerID = p.SenderID
    WHERE (@Query IS NULL OR p.ParcelID LIKE @Query + N'%' OR p.ReceiverName LIKE N'%' + @Query + N'%'
           OR c.Name LIKE N'%' + @Query + N'%' OR p.ReceiverPhone LIKE @Query + N'%')
      AND (@Status   IS NULL OR p.Status = @Status)
      AND (@FromDate IS NULL OR p.SendDate >= @FromDate)
      AND (@ToDate   IS NULL OR p.SendDate <= @ToDate)
    ORDER BY p.RegisterDate DESC
    OPTION (RECOMPILE);
END;
GO

/* =====================================================================
   8. Security: roles for least-privilege access.
   Create a login/user yourself and add it to a role, e.g.:
     CREATE LOGIN postoffice_app WITH PASSWORD = '<strong password>';
     CREATE USER postoffice_app FOR LOGIN postoffice_app;
     ALTER ROLE PostOfficeAppRole ADD MEMBER postoffice_app;
   (No password is stored in this repository.)
   ===================================================================== */
IF DATABASE_PRINCIPAL_ID(N'PostOfficeAppRole') IS NULL
    CREATE ROLE PostOfficeAppRole;
IF DATABASE_PRINCIPAL_ID(N'PostOfficeReportRole') IS NULL
    CREATE ROLE PostOfficeReportRole;
GO
GRANT SELECT, INSERT, UPDATE, DELETE, EXECUTE ON SCHEMA::dbo TO PostOfficeAppRole;
DENY UPDATE, DELETE ON dbo.AuditLog TO PostOfficeAppRole;
GRANT SELECT ON SCHEMA::dbo TO PostOfficeReportRole;
GO
SET NOEXEC OFF;
GO
PRINT N'sql/02_enhancements.sql applied.';
GO
