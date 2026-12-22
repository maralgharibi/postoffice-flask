-- PostOfficeDB: domains (alias types + rules), functions, views and business-rule triggers.
-- SQL Server 2016 SP1+. Run after 01 and 02. Safe to run again: CREATE OR ALTER / IF NOT EXISTS;
-- nothing is dropped and no data is deleted. Columns are only re-typed to an alias type of the
-- SAME base type (metadata-only change, data is kept).
USE PostOfficeDB;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
GO
IF OBJECT_ID(N'dbo.AuditLog', N'U') IS NULL
BEGIN
    RAISERROR(N'ابتدا sql/01_schema.sql و sql/02_enhancements.sql را اجرا کنید.', 16, 1);
    SET NOEXEC ON;
END;
GO

/* =====================================================================
   1. DOMAINS: alias types, a table type and rules
   01_schema.sql already defines PostalCodeType, NationalIDType, MoneyRialType,
   BoxStatusType and TrackingCodeType (used by procedure parameters).
   ===================================================================== */
IF TYPE_ID(N'dbo.PhoneNumberType') IS NULL   CREATE TYPE dbo.PhoneNumberType   FROM VARCHAR(15)   NULL;
IF TYPE_ID(N'dbo.EmailType') IS NULL         CREATE TYPE dbo.EmailType         FROM VARCHAR(100)  NULL;
IF TYPE_ID(N'dbo.WeightKgType') IS NULL      CREATE TYPE dbo.WeightKgType      FROM DECIMAL(8,3)  NOT NULL;
IF TYPE_ID(N'dbo.ParcelStatusType') IS NULL  CREATE TYPE dbo.ParcelStatusType  FROM NVARCHAR(15)  NOT NULL;
IF TYPE_ID(N'dbo.PaymentStatusType') IS NULL CREATE TYPE dbo.PaymentStatusType FROM NVARCHAR(10)  NOT NULL;
IF TYPE_ID(N'dbo.ServiceKindType') IS NULL   CREATE TYPE dbo.ServiceKindType   FROM NVARCHAR(10)  NOT NULL;
-- Table type: a list of tracking codes (used by usp_BulkDispatchParcels).
IF TYPE_ID(N'dbo.ParcelIdList') IS NULL
    CREATE TYPE dbo.ParcelIdList AS TABLE (ParcelID VARCHAR(24) NOT NULL PRIMARY KEY);
GO

-- RULES (CREATE RULE / sp_bindrule): deprecated since SQL Server 2005 but still supported
-- in SQL Server 2022. Shown here for the course; the modern equivalent is a CHECK constraint
-- (every rule below also exists as a CHECK constraint in 01_schema.sql or is documented).
IF OBJECT_ID(N'dbo.rule_PhoneNumber', N'R') IS NULL
    EXEC (N'CREATE RULE dbo.rule_PhoneNumber AS @value NOT LIKE ''%[^0-9+]%'' AND LEN(@value) BETWEEN 8 AND 15;');
IF OBJECT_ID(N'dbo.rule_Email', N'R') IS NULL
    EXEC (N'CREATE RULE dbo.rule_Email AS @value LIKE ''%_@_%._%'' AND @value NOT LIKE ''% %'';');
IF OBJECT_ID(N'dbo.rule_TrackingCode', N'R') IS NULL
    EXEC (N'CREATE RULE dbo.rule_TrackingCode AS LEN(@value) BETWEEN 6 AND 24 AND @value COLLATE Latin1_General_100_BIN2 NOT LIKE ''%[^A-Z0-9]%'';');
IF OBJECT_ID(N'dbo.rule_Percent', N'R') IS NULL
    EXEC (N'CREATE RULE dbo.rule_Percent AS @value BETWEEN 0 AND 100;');
GO

-- Bind rules to alias types (columns of that type inherit the rule) ...
IF (SELECT rule_object_id FROM sys.types WHERE name = N'PhoneNumberType') <> OBJECT_ID(N'dbo.rule_PhoneNumber')
    EXEC sp_bindrule N'dbo.rule_PhoneNumber', N'PhoneNumberType';
IF (SELECT rule_object_id FROM sys.types WHERE name = N'EmailType') <> OBJECT_ID(N'dbo.rule_Email')
    EXEC sp_bindrule N'dbo.rule_Email', N'EmailType';
GO

-- ... and use the domains in real columns (same base type => no data change).
IF EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.Customer') AND name = N'Email' AND user_type_id <> TYPE_ID(N'dbo.EmailType'))
    ALTER TABLE dbo.Customer ALTER COLUMN Email dbo.EmailType NULL;
IF EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.Employee') AND name = N'Email' AND user_type_id <> TYPE_ID(N'dbo.EmailType'))
    ALTER TABLE dbo.Employee ALTER COLUMN Email dbo.EmailType NULL;
IF EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.PostOffice') AND name = N'Email' AND user_type_id <> TYPE_ID(N'dbo.EmailType'))
    ALTER TABLE dbo.PostOffice ALTER COLUMN Email dbo.EmailType NULL;
IF EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.Parcel') AND name = N'ReceiverPhone' AND user_type_id <> TYPE_ID(N'dbo.PhoneNumberType'))
    ALTER TABLE dbo.Parcel ALTER COLUMN ReceiverPhone dbo.PhoneNumberType NULL;
GO
-- The other domains (01 and 04) in real columns. Every pair below has the same base type, length,
-- precision and nullability as the column, so ALTER only changes the declared type: no data is
-- rewritten and the existing CHECK/DEFAULT constraints and indexes stay as they are.
DECLARE @domains TABLE (TableName SYSNAME, ColumnName SYSNAME, TypeName SYSNAME);
INSERT @domains VALUES
    (N'Customer', N'PostalCode', N'PostalCodeType'), (N'PostOffice', N'PostalCode', N'PostalCodeType'),
    (N'Parcel', N'ReceiverPostalCode', N'PostalCodeType'),
    (N'IndividualCustomer', N'NationalID', N'NationalIDType'), (N'Employee', N'NationalID', N'NationalIDType'),
    (N'Employee', N'Salary', N'MoneyRialType'), (N'Rental', N'ContractAmount', N'MoneyRialType'),
    (N'Payment', N'Amount', N'MoneyRialType'), (N'Tariff', N'AnnualFee', N'MoneyRialType'),
    (N'POBox', N'Status', N'BoxStatusType'), (N'Complaint', N'ParcelID', N'TrackingCodeType'),
    (N'Parcel', N'Weight', N'WeightKgType'), (N'Parcel', N'Status', N'ParcelStatusType'),
    (N'Payment', N'PayStatus', N'PaymentStatusType'), (N'Parcel', N'ServiceType', N'ServiceKindType');
DECLARE @sql NVARCHAR(MAX) = N'';
SELECT @sql = @sql + N'ALTER TABLE dbo.' + QUOTENAME(d.TableName) + N' ALTER COLUMN ' + QUOTENAME(d.ColumnName)
            + N' dbo.' + QUOTENAME(d.TypeName) + CASE WHEN c.is_nullable = 1 THEN N' NULL;' ELSE N' NOT NULL;' END + NCHAR(10)
FROM @domains d
JOIN sys.columns c ON c.object_id = OBJECT_ID(N'dbo.' + d.TableName) AND c.name = d.ColumnName
JOIN sys.types t ON t.user_type_id = TYPE_ID(N'dbo.' + d.TypeName)
WHERE c.user_type_id <> t.user_type_id                                   -- not converted yet
  AND c.system_type_id = t.system_type_id AND c.max_length = t.max_length -- same physical type only
  AND c.precision = t.precision AND c.scale = t.scale;
IF @sql <> N'' EXEC (@sql);
GO
-- A column of an alias type does not always pick up the type's rule on ALTER; bind explicitly.
IF (SELECT rule_object_id FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.Customer') AND name = N'Email') <> OBJECT_ID(N'dbo.rule_Email')
    EXEC sp_bindrule N'dbo.rule_Email', N'Customer.Email';
IF (SELECT rule_object_id FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.Employee') AND name = N'Email') <> OBJECT_ID(N'dbo.rule_Email')
    EXEC sp_bindrule N'dbo.rule_Email', N'Employee.Email';
IF (SELECT rule_object_id FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.PostOffice') AND name = N'Email') <> OBJECT_ID(N'dbo.rule_Email')
    EXEC sp_bindrule N'dbo.rule_Email', N'PostOffice.Email';
IF (SELECT rule_object_id FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.Parcel') AND name = N'ReceiverPhone') <> OBJECT_ID(N'dbo.rule_PhoneNumber')
    EXEC sp_bindrule N'dbo.rule_PhoneNumber', N'Parcel.ReceiverPhone';
IF (SELECT rule_object_id FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.Customer_Phone') AND name = N'Phone') <> OBJECT_ID(N'dbo.rule_PhoneNumber')
    EXEC sp_bindrule N'dbo.rule_PhoneNumber', N'Customer_Phone.Phone';
IF (SELECT rule_object_id FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.Employee_Phone') AND name = N'Phone') <> OBJECT_ID(N'dbo.rule_PhoneNumber')
    EXEC sp_bindrule N'dbo.rule_PhoneNumber', N'Employee_Phone.Phone';
IF (SELECT rule_object_id FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.PostOffice_Phone') AND name = N'Phone') <> OBJECT_ID(N'dbo.rule_PhoneNumber')
    EXEC sp_bindrule N'dbo.rule_PhoneNumber', N'PostOffice_Phone.Phone';
IF (SELECT rule_object_id FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.Parcel') AND name = N'ParcelID') <> OBJECT_ID(N'dbo.rule_TrackingCode')
    EXEC sp_bindrule N'dbo.rule_TrackingCode', N'Parcel.ParcelID';
IF (SELECT rule_object_id FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.Tariff') AND name = N'DiscountPercent') <> OBJECT_ID(N'dbo.rule_Percent')
    EXEC sp_bindrule N'dbo.rule_Percent', N'Tariff.DiscountPercent';
GO
-- Views that use SELECT * must be refreshed after a column's type changes.
DECLARE @refresh NVARCHAR(MAX) = N'';
SELECT @refresh = @refresh + N'EXEC sp_refreshview N''dbo.' + v.name + N''';'
FROM sys.views v WHERE v.schema_id = SCHEMA_ID(N'dbo') AND OBJECTPROPERTY(v.object_id, 'IsSchemaBound') = 0;
EXEC (@refresh);
GO

/* =====================================================================
   2. FUNCTIONS
   ===================================================================== */
-- Scalar: postage price of a parcel (Rial). Business formula of this project:
-- base fee per service + fee per started kg above 0.5 kg, +30% for urgent,
-- + 0.5% of declared value as insurance for registered/express/special services.
CREATE OR ALTER FUNCTION dbo.fn_ParcelPostage
    (@Weight DECIMAL(8,3), @ServiceType NVARCHAR(10), @Priority NVARCHAR(10), @DeclaredValue DECIMAL(15,0))
RETURNS DECIMAL(15,0)
AS
BEGIN
    DECLARE @Base DECIMAL(15,0), @PerKg DECIMAL(15,0);
    SELECT @Base = CASE @ServiceType WHEN N'عادی' THEN 150000 WHEN N'سفارشی' THEN 250000
                                     WHEN N'پیشتاز' THEN 400000 WHEN N'ویژه' THEN 900000 END,
           @PerKg = CASE @ServiceType WHEN N'عادی' THEN 60000 WHEN N'سفارشی' THEN 80000
                                      WHEN N'پیشتاز' THEN 120000 WHEN N'ویژه' THEN 200000 END;
    IF @Base IS NULL OR @Weight IS NULL RETURN NULL;
    DECLARE @Cost DECIMAL(19,2) = @Base + CEILING(CASE WHEN @Weight > 0.5 THEN @Weight - 0.5 ELSE 0 END) * @PerKg;
    IF @Priority = N'فوری' SET @Cost = @Cost * 1.3;
    IF @ServiceType IN (N'سفارشی', N'پیشتاز', N'ویژه') SET @Cost = @Cost + ISNULL(@DeclaredValue, 0) * 0.005;
    RETURN CAST(ROUND(@Cost, -3) AS DECIMAL(15,0));
END;
GO

-- Scalar: delivery deadline (days) per service; urgent halves it.
CREATE OR ALTER FUNCTION dbo.fn_ParcelSLADays (@ServiceType NVARCHAR(10), @Priority NVARCHAR(10))
RETURNS INT
AS
BEGIN
    DECLARE @Days INT = CASE @ServiceType WHEN N'ویژه' THEN 1 WHEN N'پیشتاز' THEN 2 WHEN N'سفارشی' THEN 4 ELSE 7 END;
    RETURN CASE WHEN @Priority = N'فوری' THEN CEILING(@Days / 2.0) ELSE @Days END;
END;
GO

-- Scalar: hours between registration and delivery.
CREATE OR ALTER FUNCTION dbo.fn_DeliveryHours (@RegisterDate DATETIME2(0), @DeliveryTime DATETIME2(0))
RETURNS DECIMAL(10,1)
AS
BEGIN
    RETURN CASE WHEN @DeliveryTime IS NULL OR @RegisterDate IS NULL THEN NULL
                ELSE CAST(DATEDIFF(MINUTE, @RegisterDate, @DeliveryTime) / 60.0 AS DECIMAL(10,1)) END;
END;
GO

-- Scalar: is the parcel late compared with its SLA? (delivered late, or still open past the deadline)
CREATE OR ALTER FUNCTION dbo.fn_IsParcelDelayed
    (@RegisterDate DATETIME2(0), @ServiceType NVARCHAR(10), @Priority NVARCHAR(10), @Status NVARCHAR(15), @DeliveryTime DATETIME2(0))
RETURNS BIT
AS
BEGIN
    DECLARE @Deadline DATETIME2(0) = DATEADD(DAY, dbo.fn_ParcelSLADays(@ServiceType, @Priority), @RegisterDate);
    RETURN CASE WHEN @Status = N'برگشتی' THEN 0
                WHEN @Status = N'تحویل‌شده' THEN CASE WHEN @DeliveryTime > @Deadline THEN 1 ELSE 0 END
                WHEN SYSDATETIME() > @Deadline THEN 1 ELSE 0 END;
END;
GO

-- Scalar: the allowed parcel workflow (used by the status trigger and procedures).
CREATE OR ALTER FUNCTION dbo.fn_IsValidParcelTransition (@From NVARCHAR(15), @To NVARCHAR(15))
RETURNS BIT
AS
BEGIN
    RETURN CASE WHEN @From = @To THEN 1
                WHEN @From = N'ثبت‌شده'      AND @To = N'در حال ارسال' THEN 1
                WHEN @From = N'در حال ارسال' AND @To IN (N'تحویل‌شده', N'برگشتی') THEN 1
                ELSE 0 END;
END;
GO

-- Scalar: parcels sent by a customer.
CREATE OR ALTER FUNCTION dbo.fn_CustomerParcelCount (@CustomerID INT)
RETURNS INT
AS
BEGIN
    RETURN (SELECT COUNT(*) FROM dbo.Parcel WHERE SenderID = @CustomerID);
END;
GO

-- Scalar: successful payments of an office's contracts in a date range (NULL = open-ended).
CREATE OR ALTER FUNCTION dbo.fn_OfficeRevenue (@OfficeID INT, @From DATE, @To DATE)
RETURNS DECIMAL(19,0)
AS
BEGIN
    RETURN (SELECT ISNULL(SUM(p.Amount), 0)
            FROM dbo.Payment p JOIN dbo.Rental r ON r.ContractNo = p.ContractNo
            WHERE r.OfficeID = @OfficeID AND p.PayStatus = N'موفق'
              AND (@From IS NULL OR p.PayDate >= @From)
              AND (@To IS NULL OR p.PayDate < DATEADD(DAY, 1, CAST(@To AS DATETIME2(0)))));
END;
GO

-- Scalar: refund if a contract is cancelled on @AsOf (paid minus the used share of the contract).
CREATE OR ALTER FUNCTION dbo.fn_RentalRefundAmount (@ContractNo INT, @AsOf DATE)
RETURNS DECIMAL(19,0)
AS
BEGIN
    DECLARE @Start DATE, @End DATE, @Amount DECIMAL(15,0), @Paid DECIMAL(38,0);
    SELECT @Start = StartDate, @End = EndDate, @Amount = ContractAmount FROM dbo.Rental WHERE ContractNo = @ContractNo;
    IF @Start IS NULL RETURN NULL;
    SELECT @Paid = ISNULL(SUM(Amount), 0) FROM dbo.Payment WHERE ContractNo = @ContractNo AND PayStatus = N'موفق';
    DECLARE @Total INT = DATEDIFF(DAY, @Start, @End);
    DECLARE @Used INT = CASE WHEN @AsOf <= @Start THEN 0 WHEN @AsOf >= @End THEN @Total ELSE DATEDIFF(DAY, @Start, @AsOf) END;
    DECLARE @Refund DECIMAL(19,2) = @Paid - @Amount * @Used / NULLIF(@Total, 0);
    RETURN CASE WHEN @Refund > 0 THEN CAST(ROUND(@Refund, -3) AS DECIMAL(19,0)) ELSE 0 END;
END;
GO

-- Inline TVF: parcels in a status and date range (all filters optional).
CREATE OR ALTER FUNCTION dbo.fn_ParcelsByStatus (@Status NVARCHAR(15), @From DATE, @To DATE)
RETURNS TABLE
AS RETURN (
    SELECT p.ParcelID, p.Status, p.ServiceType, p.Priority, p.SendDate, p.Weight, p.SenderID, p.ReceiverName,
           dbo.fn_ParcelPostage(p.Weight, p.ServiceType, p.Priority, p.DeclaredValue) AS Postage
    FROM dbo.Parcel p
    WHERE (@Status IS NULL OR p.Status = @Status)
      AND (@From IS NULL OR p.SendDate >= @From)
      AND (@To IS NULL OR p.SendDate <= @To)
);
GO

-- Inline TVF: the boxes of an office with tariff fee and current holder.
CREATE OR ALTER FUNCTION dbo.fn_OfficeBoxes (@OfficeID INT)
RETURNS TABLE
AS RETURN (
    SELECT b.OfficeID, b.BoxNo, b.Status, t.BoxSize, b.RowNo, b.ColumnNo, b.LockType,
           dbo.fn_BoxFee(b.TariffID) AS FirstYearFee, cur.ContractNo, cur.CustomerName, cur.EndDate
    FROM dbo.POBox b
    JOIN dbo.Tariff t ON t.TariffID = b.TariffID
    OUTER APPLY (SELECT TOP (1) r.ContractNo, c.Name AS CustomerName, r.EndDate
                 FROM dbo.Rental r JOIN dbo.Customer c ON c.CustomerID = r.CustomerID
                 WHERE r.OfficeID = b.OfficeID AND r.BoxNo = b.BoxNo AND r.ContractStatus = N'فعال'
                 ORDER BY r.StartDate DESC) cur
    WHERE b.OfficeID = @OfficeID
);
GO

-- Inline TVF: a customer's parcels with postage and SLA information.
CREATE OR ALTER FUNCTION dbo.fn_CustomerParcels (@CustomerID INT)
RETURNS TABLE
AS RETURN (
    SELECT p.ParcelID, p.SendDate, p.RegisterDate, p.ReceiverName, p.Status, p.ServiceType, p.Priority, p.Weight,
           dbo.fn_ParcelPostage(p.Weight, p.ServiceType, p.Priority, p.DeclaredValue) AS Postage,
           dbo.fn_DeliveryHours(p.RegisterDate, p.DeliveryTime) AS DeliveryHours,
           dbo.fn_IsParcelDelayed(p.RegisterDate, p.ServiceType, p.Priority, p.Status, p.DeliveryTime) AS IsDelayed
    FROM dbo.Parcel p
    WHERE p.SenderID = @CustomerID
);
GO

-- Multi-statement TVF: key figures of one office as (metric, value) rows.
CREATE OR ALTER FUNCTION dbo.fn_OfficeStatistics (@OfficeID INT)
RETURNS @Stats TABLE (SortOrder INT NOT NULL, Metric NVARCHAR(100) NOT NULL, MetricValue DECIMAL(19,2) NULL)
AS
BEGIN
    INSERT @Stats VALUES (1, N'تعداد کارکنان', (SELECT COUNT(*) FROM dbo.Employee WHERE OfficeID = @OfficeID));
    INSERT @Stats VALUES (2, N'تعداد صندوق‌ها', (SELECT COUNT(*) FROM dbo.POBox WHERE OfficeID = @OfficeID));
    INSERT @Stats VALUES (3, N'صندوق‌های آزاد', dbo.fn_FreeBoxCount(@OfficeID));
    INSERT @Stats VALUES (4, N'قراردادهای فعال', (SELECT COUNT(*) FROM dbo.Rental WHERE OfficeID = @OfficeID AND ContractStatus = N'فعال'));
    INSERT @Stats VALUES (5, N'درآمد کل (ریال)', dbo.fn_OfficeRevenue(@OfficeID, NULL, NULL));
    INSERT @Stats VALUES (6, N'درآمد ۳۰ روز اخیر (ریال)', dbo.fn_OfficeRevenue(@OfficeID, DATEADD(DAY, -30, CAST(GETDATE() AS DATE)), NULL));
    INSERT @Stats VALUES (7, N'مرسوله‌های تحویل‌شده در این اداره', (SELECT COUNT(*) FROM dbo.Parcel WHERE OfficeID = @OfficeID AND Status = N'تحویل‌شده'));
    INSERT @Stats VALUES (8, N'میانگین زمان تحویل (ساعت)',
        (SELECT AVG(dbo.fn_DeliveryHours(RegisterDate, DeliveryTime)) FROM dbo.Parcel WHERE OfficeID = @OfficeID AND Status = N'تحویل‌شده'));
    INSERT @Stats VALUES (9, N'درصد اشغال صندوق‌ها',
        (SELECT CAST(100.0 * SUM(CASE WHEN Status = N'اجاره‌شده' THEN 1 ELSE 0 END) / NULLIF(COUNT(*), 0) AS DECIMAL(19,2))
         FROM dbo.POBox WHERE OfficeID = @OfficeID));
    RETURN;
END;
GO

-- Multi-statement TVF: equal installments for a contract and how much of each is already covered.
CREATE OR ALTER FUNCTION dbo.fn_RentalPaymentSchedule (@ContractNo INT, @Installments INT)
RETURNS @Plan TABLE (InstallmentNo INT NOT NULL, DueDate DATE NOT NULL, Amount DECIMAL(19,0) NOT NULL,
                     CoveredAmount DECIMAL(19,0) NOT NULL, InstallmentStatus NVARCHAR(20) NOT NULL)
AS
BEGIN
    DECLARE @Start DATE, @End DATE, @Amount DECIMAL(15,0), @Paid DECIMAL(38,0), @i INT = 1;
    SELECT @Start = StartDate, @End = EndDate, @Amount = ContractAmount FROM dbo.Rental WHERE ContractNo = @ContractNo;
    IF @Start IS NULL OR @Installments IS NULL OR @Installments < 1 RETURN;
    IF @Installments > 24 SET @Installments = 24;
    SELECT @Paid = ISNULL(SUM(Amount), 0) FROM dbo.Payment WHERE ContractNo = @ContractNo AND PayStatus = N'موفق';
    DECLARE @Step INT = DATEDIFF(DAY, @Start, @End) / @Installments;
    DECLARE @Each DECIMAL(19,0) = FLOOR(@Amount / @Installments);
    WHILE @i <= @Installments
    BEGIN
        DECLARE @This DECIMAL(19,0) = CASE WHEN @i = @Installments THEN @Amount - @Each * (@Installments - 1) ELSE @Each END;
        DECLARE @Covered DECIMAL(19,0) = CASE WHEN @Paid >= @This THEN @This WHEN @Paid > 0 THEN @Paid ELSE 0 END;
        INSERT @Plan VALUES (@i, DATEADD(DAY, @Step * (@i - 1), @Start), @This, @Covered,
                             CASE WHEN @Covered = @This THEN N'پرداخت‌شده'
                                  WHEN @Covered > 0 THEN N'پرداخت ناقص'
                                  WHEN DATEADD(DAY, @Step * (@i - 1), @Start) < CAST(GETDATE() AS DATE) THEN N'معوق'
                                  ELSE N'آینده' END);
        SET @Paid = CASE WHEN @Paid > @This THEN @Paid - @This ELSE 0 END;
        SET @i += 1;
    END;
    RETURN;
END;
GO

-- Multi-statement TVF: everyone an employee supervises, directly or indirectly.
CREATE OR ALTER FUNCTION dbo.fn_EmployeeSubordinates (@EmpID INT)
RETURNS @Team TABLE (EmpID INT NOT NULL PRIMARY KEY, FullName NVARCHAR(101) NOT NULL, Position NVARCHAR(50) NULL, Depth INT NOT NULL)
AS
BEGIN
    WITH tree AS (
        SELECT e.EmpID, e.FirstName + N' ' + e.LastName AS FullName, e.Position, 1 AS Depth
        FROM dbo.Employee e WHERE e.SupervisorID = @EmpID
        UNION ALL
        SELECT e.EmpID, e.FirstName + N' ' + e.LastName, e.Position, t.Depth + 1
        FROM dbo.Employee e JOIN tree t ON e.SupervisorID = t.EmpID
    )
    INSERT @Team SELECT EmpID, FullName, Position, Depth FROM tree OPTION (MAXRECURSION 100);
    RETURN;
END;
GO

/* =====================================================================
   3. VIEWS (reports for the UI; each one answers a management question)
   ===================================================================== */
-- Everything about a parcel in one row (8-table join).
CREATE OR ALTER VIEW dbo.v_ParcelFullDetails AS
SELECT p.ParcelID, p.Status, p.ServiceType, p.Priority, p.Weight, p.DeclaredValue, p.SendDate, p.RegisterDate,
       CASE WHEN l.ParcelID IS NOT NULL THEN N'نامه' WHEN k.ParcelID IS NOT NULL THEN N'بسته' ELSE N'نامشخص' END AS ParcelKind,
       c.CustomerID AS SenderID, c.Name AS SenderName, sa.City AS SenderCity,
       p.ReceiverName, p.ReceiverPhone, p.ReceiverPostalCode, ra.City AS ReceiverCity,
       dbo.fn_ParcelPostage(p.Weight, p.ServiceType, p.Priority, p.DeclaredValue) AS Postage,
       p.DeliveryTime, p.ReceivedBy, e.FirstName + N' ' + e.LastName AS MailmanName, o.OfficeName AS DeliveryOffice, p.BoxNo,
       dbo.fn_DeliveryHours(p.RegisterDate, p.DeliveryTime) AS DeliveryHours,
       lt.Status AS LastEvent, lt.EventDate AS LastEventDate
FROM dbo.Parcel p
JOIN dbo.Customer c            ON c.CustomerID = p.SenderID
LEFT JOIN dbo.PostalAddress sa ON sa.PostalCode = c.PostalCode
LEFT JOIN dbo.PostalAddress ra ON ra.PostalCode = p.ReceiverPostalCode
LEFT JOIN dbo.Letter l         ON l.ParcelID = p.ParcelID
LEFT JOIN dbo.Package k        ON k.ParcelID = p.ParcelID
LEFT JOIN dbo.Employee e       ON e.EmpID = p.MailmanID
LEFT JOIN dbo.PostOffice o     ON o.OfficeID = p.OfficeID
LEFT JOIN dbo.v_LatestTracking lt ON lt.ParcelID = p.ParcelID;
GO

-- Parcels not yet delivered or returned, with age and SLA.
CREATE OR ALTER VIEW dbo.v_UndeliveredParcels AS
SELECT p.ParcelID, p.Status, p.ServiceType, p.Priority, c.Name AS SenderName, p.ReceiverName, p.RegisterDate,
       DATEDIFF(DAY, p.RegisterDate, SYSDATETIME()) AS AgeDays,
       dbo.fn_ParcelSLADays(p.ServiceType, p.Priority) AS SLADays,
       dbo.fn_IsParcelDelayed(p.RegisterDate, p.ServiceType, p.Priority, p.Status, p.DeliveryTime) AS IsDelayed
FROM dbo.Parcel p JOIN dbo.Customer c ON c.CustomerID = p.SenderID
WHERE p.Status IN (N'ثبت‌شده', N'در حال ارسال');
GO

-- Delayed parcels (view on a view).
CREATE OR ALTER VIEW dbo.v_DelayedParcels AS
SELECT ParcelID, Status, ServiceType, Priority, SenderName, ReceiverName, RegisterDate, AgeDays, SLADays,
       AgeDays - SLADays AS DaysOverdue
FROM dbo.v_UndeliveredParcels
WHERE IsDelayed = 1;
GO

-- Delivered parcels, delivery time and SLA result.
CREATE OR ALTER VIEW dbo.v_DeliveredParcels AS
SELECT p.ParcelID, p.ServiceType, p.Priority, c.Name AS SenderName, p.ReceiverName,
       e.FirstName + N' ' + e.LastName AS MailmanName, o.OfficeName AS DeliveryOffice,
       p.RegisterDate, p.DeliveryTime, dbo.fn_DeliveryHours(p.RegisterDate, p.DeliveryTime) AS DeliveryHours,
       dbo.fn_ParcelSLADays(p.ServiceType, p.Priority) AS SLADays,
       CASE WHEN dbo.fn_IsParcelDelayed(p.RegisterDate, p.ServiceType, p.Priority, p.Status, p.DeliveryTime) = 1
            THEN N'با تأخیر' ELSE N'به‌موقع' END AS SLAResult
FROM dbo.Parcel p
JOIN dbo.Customer c   ON c.CustomerID = p.SenderID
JOIN dbo.Employee e   ON e.EmpID = p.MailmanID
JOIN dbo.PostOffice o ON o.OfficeID = p.OfficeID
WHERE p.Status = N'تحویل‌شده';
GO

-- Shipment history per customer (GROUP BY with conditional aggregation).
CREATE OR ALTER VIEW dbo.v_CustomerParcelHistory AS
SELECT c.CustomerID, c.Name, c.CustomerType,
       COUNT(p.ParcelID) AS TotalParcels,
       SUM(CASE WHEN p.Status = N'تحویل‌شده' THEN 1 ELSE 0 END) AS Delivered,
       SUM(CASE WHEN p.Status IN (N'ثبت‌شده', N'در حال ارسال') THEN 1 ELSE 0 END) AS InProgress,
       SUM(CASE WHEN p.Status = N'برگشتی' THEN 1 ELSE 0 END) AS Returned,
       CAST(ISNULL(SUM(p.Weight), 0) AS DECIMAL(12,3)) AS TotalWeight,
       ISNULL(SUM(dbo.fn_ParcelPostage(p.Weight, p.ServiceType, p.Priority, p.DeclaredValue)), 0) AS TotalPostage,
       MIN(p.SendDate) AS FirstSendDate, MAX(p.SendDate) AS LastSendDate
FROM dbo.Customer c
LEFT JOIN dbo.Parcel p ON p.SenderID = c.CustomerID
GROUP BY c.CustomerID, c.Name, c.CustomerType;
GO

-- Activity of each customer across the whole system (correlated subqueries + VALUES).
CREATE OR ALTER VIEW dbo.v_CustomerActivity AS
SELECT c.CustomerID, c.Name, c.CustomerType, c.JoinDate,
       (SELECT COUNT(*) FROM dbo.Rental r WHERE r.CustomerID = c.CustomerID) AS RentalCount,
       (SELECT COUNT(*) FROM dbo.Rental r WHERE r.CustomerID = c.CustomerID AND r.ContractStatus = N'فعال') AS ActiveRentals,
       dbo.fn_CustomerParcelCount(c.CustomerID) AS ParcelCount,
       (SELECT ISNULL(SUM(p.Amount), 0) FROM dbo.Payment p JOIN dbo.Rental r ON r.ContractNo = p.ContractNo
         WHERE r.CustomerID = c.CustomerID AND p.PayStatus = N'موفق') AS TotalPaid,
       (SELECT COUNT(*) FROM dbo.Complaint x WHERE x.CustomerID = c.CustomerID) AS ComplaintCount,
       (SELECT MAX(d) FROM (VALUES
            ((SELECT MAX(p.RegisterDate) FROM dbo.Parcel p WHERE p.SenderID = c.CustomerID)),
            ((SELECT MAX(p.PayDate) FROM dbo.Payment p JOIN dbo.Rental r ON r.ContractNo = p.ContractNo WHERE r.CustomerID = c.CustomerID)),
            ((SELECT MAX(x.RegisterDate) FROM dbo.Complaint x WHERE x.CustomerID = c.CustomerID))) AS a(d)) AS LastActivity
FROM dbo.Customer c;
GO

-- Customers with at least two parcels (HAVING).
CREATE OR ALTER VIEW dbo.v_FrequentCustomers AS
SELECT c.CustomerID, c.Name, c.CustomerType, COUNT(*) AS ParcelCount,
       CAST(SUM(p.Weight) AS DECIMAL(12,3)) AS TotalWeight, MAX(p.SendDate) AS LastSendDate
FROM dbo.Parcel p JOIN dbo.Customer c ON c.CustomerID = p.SenderID
GROUP BY c.CustomerID, c.Name, c.CustomerType
HAVING COUNT(*) >= 2;
GO

-- Branch performance with rankings (CTE + window functions).
CREATE OR ALTER VIEW dbo.v_OfficePerformance AS
WITH s AS (
    SELECT o.OfficeID, o.OfficeName, o.OfficeType,
           dbo.fn_OfficeRevenue(o.OfficeID, NULL, NULL) AS Revenue,
           (SELECT COUNT(*) FROM dbo.Employee e WHERE e.OfficeID = o.OfficeID) AS Employees,
           (SELECT COUNT(*) FROM dbo.POBox b WHERE b.OfficeID = o.OfficeID) AS Boxes,
           (SELECT COUNT(*) FROM dbo.Rental r WHERE r.OfficeID = o.OfficeID AND r.ContractStatus = N'فعال') AS ActiveRentals,
           (SELECT COUNT(*) FROM dbo.Parcel p WHERE p.OfficeID = o.OfficeID AND p.Status = N'تحویل‌شده') AS Deliveries
    FROM dbo.PostOffice o
)
SELECT OfficeID, OfficeName, OfficeType, Revenue, Employees, Boxes, ActiveRentals, Deliveries,
       CAST(Revenue / NULLIF(Employees, 0) AS DECIMAL(19,0)) AS RevenuePerEmployee,
       RANK() OVER (ORDER BY Revenue DESC) AS RevenueRank,
       RANK() OVER (ORDER BY Deliveries DESC) AS DeliveryRank
FROM s;
GO

-- Employee directory: role (subtype), supervisor (self join), age (function).
CREATE OR ALTER VIEW dbo.v_EmployeeDirectory AS
SELECT e.EmpID, e.FirstName + N' ' + e.LastName AS FullName, e.NationalID, e.Position, o.OfficeName,
       CASE WHEN m.EmpID IS NOT NULL THEN N'مدیر' WHEN c.EmpID IS NOT NULL THEN N'متصدی باجه'
            WHEN mm.EmpID IS NOT NULL THEN N'نامه‌رسان' ELSE N'سایر' END AS RoleName,
       s.FirstName + N' ' + s.LastName AS SupervisorName,
       e.Salary, e.HireDate, dbo.fn_Age(e.BirthDate, CAST(GETDATE() AS DATE)) AS Age,
       dbo.fn_Age(e.HireDate, CAST(GETDATE() AS DATE)) AS YearsOfService,
       (SELECT COUNT(*) FROM dbo.Employee_Phone ph WHERE ph.EmpID = e.EmpID) AS PhoneCount
FROM dbo.Employee e
JOIN dbo.PostOffice o     ON o.OfficeID = e.OfficeID
LEFT JOIN dbo.Manager m   ON m.EmpID = e.EmpID
LEFT JOIN dbo.Clerk c     ON c.EmpID = e.EmpID
LEFT JOIN dbo.Mailman mm  ON mm.EmpID = e.EmpID
LEFT JOIN dbo.Employee s  ON s.EmpID = e.SupervisorID;
GO

-- Clerk performance: contracts registered, ranked inside each office.
CREATE OR ALTER VIEW dbo.v_ClerkPerformance AS
SELECT c.EmpID, e.FirstName + N' ' + e.LastName AS ClerkName, o.OfficeName, c.CounterNo, c.WorkShift,
       COUNT(r.ContractNo) AS ContractsRegistered,
       ISNULL(SUM(r.ContractAmount), 0) AS ContractValue,
       SUM(CASE WHEN r.ContractStatus = N'فعال' THEN 1 ELSE 0 END) AS ActiveContracts,
       RANK() OVER (PARTITION BY o.OfficeID ORDER BY COUNT(r.ContractNo) DESC) AS RankInOffice
FROM dbo.Clerk c
JOIN dbo.Employee e   ON e.EmpID = c.EmpID
JOIN dbo.PostOffice o ON o.OfficeID = e.OfficeID
LEFT JOIN dbo.Rental r ON r.ClerkID = c.EmpID
GROUP BY c.EmpID, e.FirstName, e.LastName, o.OfficeID, o.OfficeName, c.CounterNo, c.WorkShift;
GO

-- Which postal services are used most (share of total with SUM() OVER ()).
CREATE OR ALTER VIEW dbo.v_ParcelServiceUsage AS
SELECT ServiceType, COUNT(*) AS ParcelCount,
       CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER () AS DECIMAL(5,1)) AS SharePercent,
       CAST(AVG(Weight) AS DECIMAL(10,3)) AS AvgWeight,
       SUM(DeclaredValue) AS TotalDeclaredValue,
       SUM(dbo.fn_ParcelPostage(Weight, ServiceType, Priority, DeclaredValue)) AS TotalPostage,
       RANK() OVER (ORDER BY COUNT(*) DESC) AS PopularityRank
FROM dbo.Parcel
GROUP BY ServiceType;
GO

-- Daily shipment statistics.
CREATE OR ALTER VIEW dbo.v_DailyParcelStats AS
SELECT p.SendDate, COUNT(*) AS ParcelCount,
       SUM(CASE WHEN l.ParcelID IS NOT NULL THEN 1 ELSE 0 END) AS Letters,
       SUM(CASE WHEN k.ParcelID IS NOT NULL THEN 1 ELSE 0 END) AS Packages,
       SUM(CASE WHEN p.Priority = N'فوری' THEN 1 ELSE 0 END) AS Urgent,
       CAST(SUM(p.Weight) AS DECIMAL(12,3)) AS TotalWeight
FROM dbo.Parcel p
LEFT JOIN dbo.Letter l  ON l.ParcelID = p.ParcelID
LEFT JOIN dbo.Package k ON k.ParcelID = p.ParcelID
GROUP BY p.SendDate;
GO

-- Monthly shipment statistics with growth (LAG) and running total.
CREATE OR ALTER VIEW dbo.v_MonthlyParcelStats AS
WITH m AS (
    SELECT DATEFROMPARTS(YEAR(SendDate), MONTH(SendDate), 1) AS MonthStart, COUNT(*) AS ParcelCount,
           SUM(CASE WHEN Status = N'تحویل‌شده' THEN 1 ELSE 0 END) AS Delivered
    FROM dbo.Parcel
    GROUP BY DATEFROMPARTS(YEAR(SendDate), MONTH(SendDate), 1)
)
SELECT MonthStart, ParcelCount, Delivered,
       LAG(ParcelCount) OVER (ORDER BY MonthStart) AS PreviousMonth,
       ParcelCount - LAG(ParcelCount) OVER (ORDER BY MonthStart) AS Change,
       SUM(ParcelCount) OVER (ORDER BY MonthStart ROWS UNBOUNDED PRECEDING) AS RunningTotal
FROM m;
GO

-- Payments per contract.
CREATE OR ALTER VIEW dbo.v_PaymentSummaryByContract AS
SELECT r.ContractNo, c.Name AS CustomerName, r.ContractStatus, r.ContractAmount,
       COUNT(p.TrackingCode) AS PaymentCount,
       SUM(CASE WHEN p.PayStatus = N'موفق' THEN 1 ELSE 0 END) AS Successful,
       SUM(CASE WHEN p.PayStatus = N'ناموفق' THEN 1 ELSE 0 END) AS Failed,
       SUM(CASE WHEN p.PayStatus = N'در انتظار' THEN 1 ELSE 0 END) AS Pending,
       ISNULL(SUM(CASE WHEN p.PayStatus = N'موفق' THEN p.Amount END), 0) AS PaidAmount,
       r.ContractAmount - ISNULL(SUM(CASE WHEN p.PayStatus = N'موفق' THEN p.Amount END), 0) AS Balance,
       MAX(p.PayDate) AS LastPayDate
FROM dbo.Rental r
JOIN dbo.Customer c ON c.CustomerID = r.CustomerID
LEFT JOIN dbo.Payment p ON p.ContractNo = r.ContractNo
GROUP BY r.ContractNo, c.Name, r.ContractStatus, r.ContractAmount;
GO

-- Payment methods: volume, success rate, share.
CREATE OR ALTER VIEW dbo.v_PaymentMethodStats AS
SELECT Method, COUNT(*) AS PaymentCount,
       SUM(CASE WHEN PayStatus = N'موفق' THEN 1 ELSE 0 END) AS Successful,
       CAST(100.0 * SUM(CASE WHEN PayStatus = N'موفق' THEN 1 ELSE 0 END) / COUNT(*) AS DECIMAL(5,1)) AS SuccessRate,
       ISNULL(SUM(CASE WHEN PayStatus = N'موفق' THEN Amount END), 0) AS SuccessfulAmount,
       CAST(AVG(CASE WHEN PayStatus = N'موفق' THEN Amount END) AS DECIMAL(19,0)) AS AvgAmount,
       CAST(100.0 * ISNULL(SUM(CASE WHEN PayStatus = N'موفق' THEN Amount END), 0)
            / NULLIF(SUM(SUM(CASE WHEN PayStatus = N'موفق' THEN Amount END)) OVER (), 0) AS DECIMAL(5,1)) AS SharePercent
FROM dbo.Payment
GROUP BY Method;
GO

-- Active contracts that are not fully paid.
CREATE OR ALTER VIEW dbo.v_UnpaidRentals AS
SELECT r.ContractNo, c.Name AS CustomerName,
       (SELECT TOP (1) ph.Phone FROM dbo.Customer_Phone ph WHERE ph.CustomerID = c.CustomerID ORDER BY ph.Phone) AS Phone,
       o.OfficeName, r.BoxNo, r.EndDate, DATEDIFF(DAY, CAST(GETDATE() AS DATE), r.EndDate) AS DaysToEnd,
       b.ContractAmount, b.Paid, b.Balance,
       CAST(100.0 * b.Paid / NULLIF(b.ContractAmount, 0) AS DECIMAL(5,1)) AS PaidPercent
FROM dbo.Rental r
JOIN dbo.v_RentalBalance b ON b.ContractNo = r.ContractNo
JOIN dbo.Customer c        ON c.CustomerID = r.CustomerID
JOIN dbo.PostOffice o      ON o.OfficeID = r.OfficeID
WHERE r.ContractStatus = N'فعال' AND b.Balance > 0;
GO

-- Contracts ending in the next 30 days (renewal list).
CREATE OR ALTER VIEW dbo.v_RentalsExpiringSoon AS
SELECT r.ContractNo, c.Name AS CustomerName, c.Email, o.OfficeName, r.BoxNo, r.EndDate,
       DATEDIFF(DAY, CAST(GETDATE() AS DATE), r.EndDate) AS DaysLeft
FROM dbo.Rental r
JOIN dbo.Customer c   ON c.CustomerID = r.CustomerID
JOIN dbo.PostOffice o ON o.OfficeID = r.OfficeID
WHERE r.ContractStatus = N'فعال'
  AND r.EndDate BETWEEN CAST(GETDATE() AS DATE) AND DATEADD(DAY, 30, CAST(GETDATE() AS DATE));
GO

-- History of each box: contract order and the next contract (ROW_NUMBER, LEAD).
CREATE OR ALTER VIEW dbo.v_BoxRentalHistory AS
SELECT o.OfficeName, r.OfficeID, r.BoxNo, r.ContractNo, c.Name AS CustomerName, r.StartDate, r.EndDate, r.ContractStatus,
       ROW_NUMBER() OVER (PARTITION BY r.OfficeID, r.BoxNo ORDER BY r.StartDate) AS ContractSeq,
       LEAD(r.StartDate) OVER (PARTITION BY r.OfficeID, r.BoxNo ORDER BY r.StartDate) AS NextContractStart
FROM dbo.Rental r
JOIN dbo.Customer c   ON c.CustomerID = r.CustomerID
JOIN dbo.PostOffice o ON o.OfficeID = r.OfficeID;
GO

-- Tariffs with the real first-year price (function) and usage.
CREATE OR ALTER VIEW dbo.v_TariffEffectiveFee AS
SELECT t.TariffID, t.Title, t.BoxSize, t.AnnualFee, t.DiscountPercent, t.Deposit,
       CAST(t.AnnualFee * (1 - t.DiscountPercent / 100.0) AS DECIMAL(15,0)) AS DiscountedAnnualFee,
       dbo.fn_BoxFee(t.TariffID) AS FirstYearTotal,
       CASE WHEN t.ValidFrom <= CAST(GETDATE() AS DATE) AND (t.ValidTo IS NULL OR t.ValidTo >= CAST(GETDATE() AS DATE))
            THEN N'جاری' ELSE N'غیرجاری' END AS Validity,
       (SELECT COUNT(*) FROM dbo.POBox b WHERE b.TariffID = t.TariffID) AS BoxCount
FROM dbo.Tariff t;
GO

-- Keys per office by status.
CREATE OR ALTER VIEW dbo.v_KeyStatusSummary AS
SELECT o.OfficeID, o.OfficeName, COUNT(k.KeyNo) AS TotalKeys,
       SUM(CASE WHEN k.Status = N'نزد مشتری' THEN 1 ELSE 0 END) AS WithCustomer,
       SUM(CASE WHEN k.Status = N'نزد اداره' THEN 1 ELSE 0 END) AS AtOffice,
       SUM(CASE WHEN k.Status = N'مفقود' THEN 1 ELSE 0 END) AS Lost,
       SUM(CASE WHEN k.KeyType = N'یدک' THEN 1 ELSE 0 END) AS SpareKeys
FROM dbo.PostOffice o
LEFT JOIN dbo.BoxKey k ON k.OfficeID = o.OfficeID
GROUP BY o.OfficeID, o.OfficeName;
GO

-- Fleet: vehicle, model, driver, insurance and distance since assignment.
CREATE OR ALTER VIEW dbo.v_VehicleFleetStatus AS
SELECT v.PlateNo, v.Model, vm.Type AS VehicleType, vm.Capacity, v.Status, v.Mileage, v.InsuranceExpiry,
       DATEDIFF(DAY, CAST(GETDATE() AS DATE), v.InsuranceExpiry) AS InsuranceDaysLeft,
       e.FirstName + N' ' + e.LastName AS MailmanName, m.VehicleAssignDate,
       v.Mileage - m.StartKm AS KmSinceAssignment
FROM dbo.Vehicle v
JOIN dbo.VehicleModel vm ON vm.Model = v.Model
LEFT JOIN dbo.Mailman m  ON m.PlateNo = v.PlateNo
LEFT JOIN dbo.Employee e ON e.EmpID = m.EmpID;
GO

-- Complaint statistics by channel and priority.
CREATE OR ALTER VIEW dbo.v_ComplaintStatistics AS
SELECT Channel, Priority, COUNT(*) AS Total,
       SUM(CASE WHEN FollowUpStatus = N'باز' THEN 1 ELSE 0 END) AS OpenCount,
       SUM(CASE WHEN FollowUpStatus = N'در حال بررسی' THEN 1 ELSE 0 END) AS InReview,
       SUM(CASE WHEN FollowUpStatus = N'بسته' THEN 1 ELSE 0 END) AS Closed,
       CAST(AVG(CASE WHEN ResponseDate IS NOT NULL THEN DATEDIFF(MINUTE, RegisterDate, ResponseDate) / 60.0 END) AS DECIMAL(10,1)) AS AvgResponseHours
FROM dbo.Complaint
GROUP BY Channel, Priority;
GO

-- Complaints with customer, parcel status and age.
CREATE OR ALTER VIEW dbo.v_ComplaintDetails AS
SELECT x.ComplaintID, x.Subject, x.Priority, x.FollowUpStatus, x.Channel, c.Name AS CustomerName,
       x.ParcelID, p.Status AS ParcelStatus, x.RegisterDate,
       DATEDIFF(DAY, x.RegisterDate, ISNULL(x.ResponseDate, SYSDATETIME())) AS AgeDays,
       CAST(DATEDIFF(MINUTE, x.RegisterDate, x.ResponseDate) / 60.0 AS DECIMAL(10,1)) AS ResponseHours
FROM dbo.Complaint x
JOIN dbo.Customer c ON c.CustomerID = x.CustomerID
LEFT JOIN dbo.Parcel p ON p.ParcelID = x.ParcelID;
GO

-- Tracking timeline with time between events (LAG over a partition).
CREATE OR ALTER VIEW dbo.v_TrackingTimeline AS
WITH ev AS (
    SELECT ParcelID, EventNo, Status, Location,
           DATEADD(SECOND, DATEDIFF(SECOND, CAST('00:00:00' AS TIME(0)), EventTime), CAST(EventDate AS DATETIME2(0))) AS EventAt
    FROM dbo.TrackingEvent
)
SELECT ParcelID, EventNo, EventAt, Status, Location,
       DATEDIFF(MINUTE, LAG(EventAt) OVER (PARTITION BY ParcelID ORDER BY EventNo), EventAt) AS MinutesSincePrevious,
       COUNT(*) OVER (PARTITION BY ParcelID) AS EventsForParcel
FROM ev;
GO

-- Province summary: regions, offices, staff and boxes.
CREATE OR ALTER VIEW dbo.v_ProvinceSummary AS
SELECT pr.ProvinceName, pr.AreaCode,
       COUNT(DISTINCT r.RegionID) AS Regions,
       COUNT(DISTINCT o.OfficeID) AS Offices,
       (SELECT COUNT(*) FROM dbo.Employee e JOIN dbo.PostOffice o2 ON o2.OfficeID = e.OfficeID
         JOIN dbo.Region r2 ON r2.RegionID = o2.RegionID WHERE r2.ProvinceName = pr.ProvinceName) AS Employees,
       (SELECT COUNT(*) FROM dbo.POBox b JOIN dbo.PostOffice o2 ON o2.OfficeID = b.OfficeID
         JOIN dbo.Region r2 ON r2.RegionID = o2.RegionID WHERE r2.ProvinceName = pr.ProvinceName) AS Boxes
FROM dbo.Province pr
LEFT JOIN dbo.Region r     ON r.ProvinceName = pr.ProvinceName
LEFT JOIN dbo.PostOffice o ON o.RegionID = r.RegionID
GROUP BY pr.ProvinceName, pr.AreaCode;
GO

-- Salary statistics per office and position (window aggregates + median).
CREATE OR ALTER VIEW dbo.v_EmployeeSalaryStats AS
SELECT DISTINCT o.OfficeName, e.Position,
       COUNT(*) OVER (PARTITION BY o.OfficeID, e.Position) AS Headcount,
       CAST(AVG(e.Salary) OVER (PARTITION BY o.OfficeID, e.Position) AS DECIMAL(19,0)) AS AvgSalary,
       MIN(e.Salary) OVER (PARTITION BY o.OfficeID, e.Position) AS MinSalary,
       MAX(e.Salary) OVER (PARTITION BY o.OfficeID, e.Position) AS MaxSalary,
       CAST(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY e.Salary) OVER (PARTITION BY o.OfficeID, e.Position) AS DECIMAL(19,0)) AS MedianSalary,
       CAST(AVG(e.Salary) OVER (PARTITION BY o.OfficeID) AS DECIMAL(19,0)) AS OfficeAvgSalary
FROM dbo.Employee e JOIN dbo.PostOffice o ON o.OfficeID = e.OfficeID;
GO

-- Supervision tree (recursive CTE inside a view).
CREATE OR ALTER VIEW dbo.v_SupervisionTree AS
WITH tree AS (
    SELECT EmpID, SupervisorID, FirstName + N' ' + LastName AS FullName, Position, 0 AS Depth,
           CAST(FirstName + N' ' + LastName AS NVARCHAR(1000)) AS ChainPath
    FROM dbo.Employee WHERE SupervisorID IS NULL
    UNION ALL
    SELECT e.EmpID, e.SupervisorID, e.FirstName + N' ' + e.LastName, e.Position, t.Depth + 1,
           CAST(t.ChainPath + N' › ' + e.FirstName + N' ' + e.LastName AS NVARCHAR(1000))
    FROM dbo.Employee e JOIN tree t ON e.SupervisorID = t.EmpID
)
SELECT EmpID, SupervisorID, FullName, Position, Depth, ChainPath FROM tree;
GO

-- One-row management dashboard (used by the app's dashboard).
CREATE OR ALTER VIEW dbo.v_ManagementDashboard AS
SELECT (SELECT COUNT(*) FROM dbo.Customer) AS Customers,
       (SELECT COUNT(*) FROM dbo.Parcel) AS Parcels,
       (SELECT COUNT(*) FROM dbo.Parcel WHERE Status = N'در حال ارسال') AS InTransit,
       (SELECT COUNT(*) FROM dbo.Parcel WHERE Status = N'تحویل‌شده') AS Delivered,
       (SELECT COUNT(*) FROM dbo.v_DelayedParcels) AS DelayedParcels,
       (SELECT COUNT(*) FROM dbo.Rental WHERE ContractStatus = N'فعال') AS ActiveRentals,
       (SELECT COUNT(*) FROM dbo.v_OverdueRentals) AS OverdueRentals,
       (SELECT COUNT(*) FROM dbo.POBox) AS Boxes,
       (SELECT COUNT(*) FROM dbo.POBox WHERE Status = N'آزاد') AS FreeBoxes,
       (SELECT ISNULL(SUM(Amount), 0) FROM dbo.Payment WHERE PayStatus = N'موفق') AS Revenue,
       (SELECT ISNULL(SUM(Balance), 0) FROM dbo.v_UnpaidRentals) AS Outstanding,
       (SELECT COUNT(*) FROM dbo.Complaint WHERE FollowUpStatus <> N'بسته') AS OpenComplaints,
       (SELECT COUNT(*) FROM dbo.Employee) AS Employees,
       (SELECT COUNT(*) FROM dbo.PostOffice) AS Offices;
GO

-- Routes: sender city -> receiver city.
CREATE OR ALTER VIEW dbo.v_ParcelRoutes AS
SELECT ISNULL(SenderCity, N'نامشخص') AS SenderCity, ISNULL(ReceiverCity, N'نامشخص') AS ReceiverCity,
       COUNT(*) AS ParcelCount,
       SUM(CASE WHEN Status = N'تحویل‌شده' THEN 1 ELSE 0 END) AS Delivered,
       CAST(AVG(DeliveryHours) AS DECIMAL(10,1)) AS AvgDeliveryHours
FROM dbo.v_ParcelFullDetails
GROUP BY ISNULL(SenderCity, N'نامشخص'), ISNULL(ReceiverCity, N'نامشخص');
GO

-- Updatable entry view for individual customers (INSERT goes through an INSTEAD OF trigger).
CREATE OR ALTER VIEW dbo.v_IndividualCustomerEntry AS
SELECT c.CustomerID, c.Name, c.Email, c.PostalCode, c.JoinDate,
       i.NationalID, i.BirthDate, i.Gender, i.FatherName, i.Occupation
FROM dbo.Customer c JOIN dbo.IndividualCustomer i ON i.CustomerID = c.CustomerID;
GO

/* =====================================================================
   4. TRIGGERS: business rules that a CHECK constraint cannot express.
   All are set-based (work for multi-row statements) and THROW a Persian
   message; THROW inside a trigger rolls back the whole statement.
   ===================================================================== */

-- Parcel workflow: new parcels start as «ثبت‌شده»; status only moves forward
-- (ثبت‌شده → در حال ارسال → تحویل‌شده | برگشتی); delivery data of a delivered parcel is frozen.
CREATE OR ALTER TRIGGER dbo.tr_Parcel_StatusTransition ON dbo.Parcel AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;
    DECLARE @Msg NVARCHAR(400);
    SELECT TOP (1) @Msg = N'مرسوله ' + i.ParcelID + N': مرسوله جدید باید با وضعیت «ثبت‌شده» ثبت شود.'
    FROM inserted i LEFT JOIN deleted d ON d.ParcelID = i.ParcelID
    WHERE d.ParcelID IS NULL AND i.Status <> N'ثبت‌شده';
    IF @Msg IS NOT NULL THROW 50401, @Msg, 1;

    SELECT TOP (1) @Msg = N'مرسوله ' + i.ParcelID + N': تغییر وضعیت از «' + d.Status + N'» به «' + i.Status + N'» مجاز نیست.'
    FROM inserted i JOIN deleted d ON d.ParcelID = i.ParcelID
    WHERE dbo.fn_IsValidParcelTransition(d.Status, i.Status) = 0;
    IF @Msg IS NOT NULL THROW 50402, @Msg, 1;

    SELECT TOP (1) @Msg = N'مرسوله ' + i.ParcelID + N' تحویل شده است؛ اطلاعات تحویل آن قابل تغییر نیست.'
    FROM inserted i JOIN deleted d ON d.ParcelID = i.ParcelID
    WHERE d.Status = N'تحویل‌شده'
      AND EXISTS (SELECT i.MailmanID, i.OfficeID, i.BoxNo, i.DeliveryTime, i.ReceivedBy, i.DeliveryStatus
                  EXCEPT
                  SELECT d.MailmanID, d.OfficeID, d.BoxNo, d.DeliveryTime, d.ReceivedBy, d.DeliveryStatus);
    IF @Msg IS NOT NULL THROW 50403, @Msg, 1;
END;
GO

-- Parcel data rules: dates, weight limits and delivery to a box that is really rented,
-- by a mailman of that office.
CREATE OR ALTER TRIGGER dbo.tr_Parcel_BusinessRules ON dbo.Parcel AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;
    IF EXISTS (SELECT 1 FROM inserted WHERE SendDate > CAST(GETDATE() AS DATE))
        THROW 50404, N'تاریخ ارسال نمی‌تواند در آینده باشد.', 1;
    IF EXISTS (SELECT 1 FROM inserted WHERE DeliveryTime < RegisterDate OR DeliveryTime > DATEADD(MINUTE, 5, SYSDATETIME()))
        THROW 50405, N'زمان تحویل باید بعد از زمان ثبت و قبل از اکنون باشد.', 1;
    IF EXISTS (SELECT 1 FROM inserted WHERE Weight > 30 AND ServiceType <> N'ویژه')
        THROW 50406, N'مرسوله سنگین‌تر از ۳۰ کیلوگرم فقط با سرویس «ویژه» پذیرفته می‌شود.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.Letter l ON l.ParcelID = i.ParcelID WHERE i.Weight > 2)
        THROW 50407, N'وزن نامه نمی‌تواند بیشتر از ۲ کیلوگرم باشد.', 1;
    -- Rules checked only when a parcel becomes delivered (old records are left as they are).
    IF EXISTS (SELECT 1 FROM inserted i LEFT JOIN deleted d ON d.ParcelID = i.ParcelID
               WHERE i.Status = N'تحویل‌شده' AND ISNULL(d.Status, N'') <> N'تحویل‌شده'
                 AND NOT EXISTS (SELECT 1 FROM dbo.Rental r WHERE r.OfficeID = i.OfficeID AND r.BoxNo = i.BoxNo AND r.ContractStatus = N'فعال'))
        THROW 50408, N'صندوق مقصد قرارداد اجاره فعال ندارد؛ مرسوله را نمی‌توان در آن تحویل داد.', 1;
    IF EXISTS (SELECT 1 FROM inserted i LEFT JOIN deleted d ON d.ParcelID = i.ParcelID
               JOIN dbo.Employee e ON e.EmpID = i.MailmanID
               WHERE i.Status = N'تحویل‌شده' AND ISNULL(d.Status, N'') <> N'تحویل‌شده' AND e.OfficeID <> i.OfficeID)
        THROW 50409, N'نامه‌رسان باید کارمند همان اداره‌ای باشد که مرسوله در آن تحویل می‌شود.', 1;
END;
GO

-- INSTEAD OF DELETE: only a parcel that is still «ثبت‌شده» and has no complaint may be deleted.
CREATE OR ALTER TRIGGER dbo.tr_Parcel_InsteadOfDelete ON dbo.Parcel INSTEAD OF DELETE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted WHERE Status <> N'ثبت‌شده')
        THROW 50410, N'فقط مرسوله‌ای که هنوز ارسال نشده (ثبت‌شده) قابل حذف است.', 1;
    IF EXISTS (SELECT 1 FROM deleted d JOIN dbo.Complaint c ON c.ParcelID = d.ParcelID)
        THROW 50411, N'برای این مرسوله شکایت ثبت شده است و قابل حذف نیست.', 1;
    DELETE p FROM dbo.Parcel p JOIN deleted d ON d.ParcelID = p.ParcelID;   -- cascades to Letter/Package/TrackingEvent
END;
GO

-- Tracking history is append-only; rows disappear only together with their parcel.
CREATE OR ALTER TRIGGER dbo.tr_TrackingEvent_AppendOnly ON dbo.TrackingEvent AFTER UPDATE, DELETE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted)
        THROW 50412, N'رویدادهای رهگیری قابل ویرایش نیستند؛ برای اصلاح، رویداد جدید ثبت کنید.', 1;
    IF EXISTS (SELECT 1 FROM deleted d JOIN dbo.Parcel p ON p.ParcelID = d.ParcelID)
        THROW 50413, N'رویدادهای رهگیری قابل حذف نیستند (مگر همراه با حذف مرسوله).', 1;
END;
GO

-- Payments: none for a cancelled contract; a successful payment is a financial record and
-- its amount, contract and method cannot be changed.
CREATE OR ALTER TRIGGER dbo.tr_Payment_BusinessRules ON dbo.Payment AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i LEFT JOIN deleted d ON d.TrackingCode = i.TrackingCode
               JOIN dbo.Rental r ON r.ContractNo = i.ContractNo
               WHERE d.TrackingCode IS NULL AND r.ContractStatus = N'لغوشده')
        THROW 50420, N'برای قرارداد لغوشده نمی‌توان پرداخت ثبت کرد.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.TrackingCode = i.TrackingCode
               WHERE d.PayStatus = N'موفق'
                 AND (i.Amount <> d.Amount OR i.ContractNo <> d.ContractNo OR i.Method <> d.Method))
        THROW 50421, N'مبلغ، قرارداد و روش یک پرداخت موفق قابل تغییر نیست.', 1;
END;
GO

-- INSTEAD OF DELETE: successful payments are never deleted (set them to «ناموفق» if reversed).
CREATE OR ALTER TRIGGER dbo.tr_Payment_InsteadOfDelete ON dbo.Payment INSTEAD OF DELETE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted WHERE PayStatus = N'موفق')
        THROW 50422, N'پرداخت موفق قابل حذف نیست؛ در صورت برگشت وجه، وضعیت آن را «ناموفق» کنید.', 1;
    DELETE p FROM dbo.Payment p JOIN deleted d ON d.TrackingCode = p.TrackingCode;
END;
GO

-- Vehicles: mileage never decreases; a retired vehicle is automatically taken from its mailman.
CREATE OR ALTER TRIGGER dbo.tr_Vehicle_Rules ON dbo.Vehicle AFTER UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.PlateNo = i.PlateNo WHERE i.Mileage < d.Mileage)
        THROW 50430, N'کارکرد خودرو نمی‌تواند کمتر از مقدار قبلی شود.', 1;
    UPDATE m SET PlateNo = NULL, VehicleAssignDate = NULL, StartKm = NULL
    FROM dbo.Mailman m
    JOIN inserted i ON i.PlateNo = m.PlateNo
    JOIN deleted d  ON d.PlateNo = i.PlateNo
    WHERE i.Status = N'از رده خارج' AND d.Status <> N'از رده خارج';
END;
GO

-- Mailmen: only an active vehicle may be assigned, one mailman per vehicle, start km <= mileage.
CREATE OR ALTER TRIGGER dbo.tr_Mailman_VehicleRules ON dbo.Mailman AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i LEFT JOIN deleted d ON d.EmpID = i.EmpID
               JOIN dbo.Vehicle v ON v.PlateNo = i.PlateNo
               WHERE ISNULL(d.PlateNo, N'') <> i.PlateNo AND v.Status <> N'فعال')
        THROW 50431, N'فقط خودروی «فعال» را می‌توان به نامه‌رسان تحویل داد.', 1;
    IF EXISTS (SELECT m.PlateNo FROM dbo.Mailman m WHERE m.PlateNo IN (SELECT PlateNo FROM inserted)
               GROUP BY m.PlateNo HAVING COUNT(*) > 1)
        THROW 50432, N'این خودرو قبلاً به نامه‌رسان دیگری تحویل شده است.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.Vehicle v ON v.PlateNo = i.PlateNo WHERE i.StartKm > v.Mileage)
        THROW 50433, N'کیلومتر شروع نمی‌تواند بیشتر از کارکرد فعلی خودرو باشد.', 1;
END;
GO

-- Keys: «نزد مشتری» only for a box with an active contract and with an issue date; at most 3 keys per box.
CREATE OR ALTER TRIGGER dbo.tr_BoxKey_Rules ON dbo.BoxKey AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i
               WHERE i.Status = N'نزد مشتری'
                 AND NOT EXISTS (SELECT 1 FROM dbo.Rental r WHERE r.OfficeID = i.OfficeID AND r.BoxNo = i.BoxNo AND r.ContractStatus = N'فعال'))
        THROW 50440, N'کلید فقط برای صندوقی که قرارداد فعال دارد به مشتری تحویل می‌شود.', 1;
    IF EXISTS (SELECT 1 FROM inserted WHERE Status = N'نزد مشتری' AND IssueDate IS NULL)
        THROW 50441, N'برای کلید تحویل‌شده به مشتری، تاریخ تحویل الزامی است.', 1;
    IF EXISTS (SELECT 1 FROM dbo.BoxKey k JOIN (SELECT DISTINCT OfficeID, BoxNo FROM inserted) i
               ON i.OfficeID = k.OfficeID AND i.BoxNo = k.BoxNo
               GROUP BY k.OfficeID, k.BoxNo HAVING COUNT(*) > 3)
        THROW 50442, N'برای هر صندوق حداکثر ۳ کلید مجاز است.', 1;
END;
GO

-- When a contract stops being active, the keys still with the customer return to the office.
CREATE OR ALTER TRIGGER dbo.tr_Rental_KeyReturn ON dbo.Rental AFTER UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF NOT UPDATE(ContractStatus) RETURN;
    UPDATE k SET Status = N'نزد اداره',
                 ReturnDate = CASE WHEN k.IssueDate > CAST(GETDATE() AS DATE) THEN k.IssueDate ELSE CAST(GETDATE() AS DATE) END
    FROM dbo.BoxKey k
    JOIN inserted i ON i.OfficeID = k.OfficeID AND i.BoxNo = k.BoxNo
    JOIN deleted d  ON d.ContractNo = i.ContractNo
    WHERE d.ContractStatus = N'فعال' AND i.ContractStatus <> N'فعال' AND k.Status = N'نزد مشتری'
      AND NOT EXISTS (SELECT 1 FROM dbo.Rental r WHERE r.OfficeID = k.OfficeID AND r.BoxNo = k.BoxNo AND r.ContractStatus = N'فعال');
END;
GO

-- Complaint workflow: باز → در حال بررسی → بسته (or باز → بسته); a closed complaint is final.
CREATE OR ALTER TRIGGER dbo.tr_Complaint_StatusFlow ON dbo.Complaint AFTER UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.ComplaintID = i.ComplaintID
               WHERE d.FollowUpStatus = N'بسته'
                 AND EXISTS (SELECT i.Subject, i.Text, i.FollowUpStatus, i.Priority, i.Response, i.Channel, i.CustomerID, i.ParcelID
                             EXCEPT
                             SELECT d.Subject, d.Text, d.FollowUpStatus, d.Priority, d.Response, d.Channel, d.CustomerID, d.ParcelID))
        THROW 50450, N'شکایت بسته‌شده قابل تغییر نیست.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.ComplaintID = i.ComplaintID
               WHERE d.FollowUpStatus = N'در حال بررسی' AND i.FollowUpStatus = N'باز')
        THROW 50451, N'شکایت در حال بررسی را نمی‌توان دوباره «باز» کرد.', 1;
END;
GO

-- INSTEAD OF INSERT on a view: one INSERT creates the Customer row and its IndividualCustomer
-- row for every inserted row. MERGE cannot be used (its target may not have a bound RULE, and
-- Customer.Email has one), so: INSERT ... SELECT ... ORDER BY RowID, which guarantees identity
-- values are assigned in RowID order, then match the n-th new CustomerID to the n-th source row.
CREATE OR ALTER TRIGGER dbo.tr_IndividualCustomerEntry_Insert ON dbo.v_IndividualCustomerEntry INSTEAD OF INSERT AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @src TABLE (RowID INT IDENTITY PRIMARY KEY, Name NVARCHAR(150), Email VARCHAR(100), PostalCode CHAR(10),
                        JoinDate DATE, NationalID CHAR(10), BirthDate DATE, Gender NVARCHAR(3), FatherName NVARCHAR(50), Occupation NVARCHAR(50));
    DECLARE @ids TABLE (CustomerID INT PRIMARY KEY);
    INSERT @src (Name, Email, PostalCode, JoinDate, NationalID, BirthDate, Gender, FatherName, Occupation)
    SELECT Name, Email, PostalCode, JoinDate, NationalID, BirthDate, Gender, FatherName, Occupation FROM inserted;

    INSERT dbo.Customer (Name, CustomerType, Email, PostalCode, JoinDate)
    OUTPUT inserted.CustomerID INTO @ids (CustomerID)
    SELECT Name, N'حقیقی', Email, PostalCode, ISNULL(JoinDate, CAST(GETDATE() AS DATE))
    FROM @src ORDER BY RowID;

    INSERT dbo.IndividualCustomer (CustomerID, NationalID, BirthDate, Gender, FatherName, Occupation)
    SELECT n.CustomerID, s.NationalID, s.BirthDate, s.Gender, s.FatherName, s.Occupation
    FROM (SELECT CustomerID, ROW_NUMBER() OVER (ORDER BY CustomerID) AS RowID FROM @ids) n
    JOIN (SELECT *, ROW_NUMBER() OVER (ORDER BY RowID) AS Seq FROM @src) s ON s.Seq = n.RowID;
END;
GO

SET NOEXEC OFF;
GO
PRINT N'sql/04_domains_functions_views_triggers.sql applied.';
GO
