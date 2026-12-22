/* PostOfficeDB: database-layer tests (triggers, rules, INSTEAD OF, transactions, object counts).
   Run after sql/01 … sql/05 and the sample data (sql/03), in SSMS / DBeaver / sqlcmd, or:
       .venv/bin/python tools/deploy_sql.py tests/sql/10_database_tests.sql
   Every test runs inside a transaction that is rolled back, so the data is left unchanged.
   The two "procedure owns its transaction" tests run without an outer transaction on purpose:
   they prove the procedure itself rolls back; the data stays the same either way when they pass.
   Output: one row per test (PASS/FAIL, expected and actual error), then a summary;
   the script ends with an error if any test failed. Temporary procedures (#...) only. */
USE PostOfficeDB;
GO
SET NOCOUNT ON;
SET XACT_ABORT OFF;
IF OBJECT_ID('tempdb..#results') IS NOT NULL DROP TABLE #results;
CREATE TABLE #results (TestID INT IDENTITY PRIMARY KEY, Area NVARCHAR(30), Test NVARCHAR(200),
                       Expected NVARCHAR(20), Actual NVARCHAR(20), Result AS CASE WHEN Expected = Actual THEN 'PASS' ELSE 'FAIL' END,
                       Message NVARCHAR(400));
GO
-- Runs @sql in a transaction that is always rolled back; the test passes if it fails with @expected.
CREATE OR ALTER PROCEDURE #expect_error @area NVARCHAR(30), @test NVARCHAR(200), @expected INT, @sql NVARCHAR(MAX)
AS
BEGIN
    DECLARE @n INT, @m NVARCHAR(400);
    BEGIN TRAN;
    BEGIN TRY
        EXEC sp_executesql @sql;
        SET @n = 0; SET @m = N'no error was raised';
    END TRY
    BEGIN CATCH
        SELECT @n = ERROR_NUMBER(), @m = ERROR_MESSAGE();
    END CATCH;
    IF @@TRANCOUNT > 0 ROLLBACK;
    INSERT #results (Area, Test, Expected, Actual, Message) VALUES (@area, @test, CAST(@expected AS NVARCHAR(20)), CAST(@n AS NVARCHAR(20)), @m);
END;
GO
-- Runs @sql (which THROWs 59999 when its own assertion fails) in a transaction that is rolled back.
CREATE OR ALTER PROCEDURE #expect_ok @area NVARCHAR(30), @test NVARCHAR(200), @sql NVARCHAR(MAX)
AS
BEGIN
    DECLARE @n INT = 0, @m NVARCHAR(400) = N'ok';
    BEGIN TRAN;
    BEGIN TRY
        EXEC sp_executesql @sql;
    END TRY
    BEGIN CATCH
        SELECT @n = ERROR_NUMBER(), @m = ERROR_MESSAGE();
    END CATCH;
    IF @@TRANCOUNT > 0 ROLLBACK;
    INSERT #results (Area, Test, Expected, Actual, Message) VALUES (@area, @test, N'ok', CASE WHEN @n = 0 THEN N'ok' ELSE CAST(@n AS NVARCHAR(20)) END, @m);
END;
GO

/* ---------------------------------------------------------------- 1. Trigger rejections */
EXEC #expect_error N'Trigger', N'New parcel must start as «ثبت‌شده» (tr_Parcel_StatusTransition)', 50401,
  N'INSERT dbo.Parcel (ParcelID, Weight, SendDate, ReceiverName, Priority, Status, SenderID, ServiceType)
    VALUES (''IRTEST000001'', 1, CAST(GETDATE() AS DATE), N''گیرنده'', N''عادی'', N''در حال ارسال'', 1, N''عادی'');';
EXEC #expect_error N'Trigger', N'Status cannot move backwards: delivered → registered', 50402,
  N'UPDATE dbo.Parcel SET Status = N''ثبت‌شده'' WHERE ParcelID = ''IRSAMPLE000001'';';
EXEC #expect_error N'Trigger', N'Delivery data of a delivered parcel is frozen (EXCEPT change detection)', 50403,
  N'UPDATE dbo.Parcel SET ReceivedBy = N''شخص دیگر'' WHERE ParcelID = ''IRSAMPLE000001'';';
EXEC #expect_error N'Trigger', N'Send date cannot be in the future', 50404,
  N'UPDATE dbo.Parcel SET SendDate = DATEADD(DAY, 5, CAST(GETDATE() AS DATE)) WHERE ParcelID = ''IRSAMPLE000003'';';
EXEC #expect_error N'Trigger', N'Over 30 kg only with «ویژه» service', 50406,
  N'UPDATE dbo.Parcel SET Weight = 35 WHERE ParcelID = ''IRSAMPLE000002'';';
EXEC #expect_error N'Trigger', N'A letter weighs at most 2 kg', 50407,
  N'UPDATE dbo.Parcel SET Weight = 3 WHERE ParcelID = ''IRSAMPLE000003'';';
EXEC #expect_error N'Trigger', N'Delivery box must have an active rental', 50408,
  N'UPDATE dbo.Parcel SET Status = N''تحویل‌شده'', MailmanID = 3, OfficeID = 1, BoxNo = 4, DeliveryTime = SYSDATETIME(),
       ReceivedBy = N''x'', DeliveryStatus = N''موفق'' WHERE ParcelID = ''IRSAMPLE000002'';';
EXEC #expect_error N'Trigger', N'Mailman must belong to the delivery office', 50409,
  N'UPDATE dbo.Parcel SET Status = N''تحویل‌شده'', MailmanID = 6, OfficeID = 1, BoxNo = 1, DeliveryTime = SYSDATETIME(),
       ReceivedBy = N''x'', DeliveryStatus = N''موفق'' WHERE ParcelID = ''IRSAMPLE000002'';';
EXEC #expect_error N'Trigger', N'INSTEAD OF DELETE: a sent parcel cannot be deleted', 50410,
  N'DELETE dbo.Parcel WHERE ParcelID = ''IRSAMPLE000001'';';
EXEC #expect_error N'Trigger', N'INSTEAD OF DELETE: a parcel with a complaint cannot be deleted', 50411,
  N'INSERT dbo.Complaint (Subject, Text, Priority, Channel, CustomerID, ParcelID) VALUES (N''آزمون'', N''آزمون'', N''عادی'', N''تلفنی'', 1, ''IRSAMPLE000003'');
    DELETE dbo.Parcel WHERE ParcelID = ''IRSAMPLE000003'';';
EXEC #expect_error N'Trigger', N'Tracking events are append-only (UPDATE)', 50412,
  N'UPDATE dbo.TrackingEvent SET Location = N''تغییر'' WHERE ParcelID = ''IRSAMPLE000001'';';
EXEC #expect_error N'Trigger', N'Tracking events are append-only (DELETE)', 50413,
  N'DELETE dbo.TrackingEvent WHERE ParcelID = ''IRSAMPLE000001'';';
EXEC #expect_error N'Trigger', N'No payment for a cancelled contract', 50420,
  N'INSERT dbo.Payment (TrackingCode, Amount, Method, ContractNo, InstallmentNo) VALUES (''PAY-TEST-1'', 1000, N''نقدی'', 1004, 9);';
EXEC #expect_error N'Trigger', N'A successful payment cannot be edited', 50421,
  N'UPDATE dbo.Payment SET Amount = Amount + 1 WHERE TrackingCode = ''PAY-SAMPLE-0001'';';
EXEC #expect_error N'Trigger', N'INSTEAD OF DELETE: a successful payment cannot be deleted', 50422,
  N'DELETE dbo.Payment WHERE TrackingCode = ''PAY-SAMPLE-0001'';';
EXEC #expect_error N'Trigger', N'Payments cannot exceed the contract amount', 50109,
  N'INSERT dbo.Payment (TrackingCode, Amount, Method, ContractNo, InstallmentNo) VALUES (''PAY-TEST-2'', 900000000, N''نقدی'', 1000, 9);';
EXEC #expect_error N'Trigger', N'Vehicle mileage cannot decrease', 50430,
  N'UPDATE dbo.Vehicle SET Mileage = 10 WHERE PlateNo = N''11-ب-345-22'';';
EXEC #expect_error N'Trigger', N'Only an active vehicle can be assigned', 50431,
  N'UPDATE dbo.Mailman SET PlateNo = N''63-د-912-44'', VehicleAssignDate = CAST(GETDATE() AS DATE), StartKm = 154000 WHERE EmpID = 9;';
EXEC #expect_error N'Trigger', N'A vehicle cannot be assigned to two mailmen', 50432,
  N'UPDATE dbo.Mailman SET PlateNo = N''11-ب-345-22'', VehicleAssignDate = CAST(GETDATE() AS DATE), StartKm = 18500 WHERE EmpID = 9;';
EXEC #expect_error N'Trigger', N'A key goes to a customer only for a rented box', 50440,
  N'INSERT dbo.BoxKey (OfficeID, BoxNo, KeyNo, SerialNo, KeyType, IssueDate, Status) VALUES (1, 3, 1, ''K-TEST-1'', N''اصلی'', CAST(GETDATE() AS DATE), N''نزد مشتری'');';
EXEC #expect_error N'Trigger', N'At most 3 keys per box (multi-row insert)', 50442,
  N'INSERT dbo.BoxKey (OfficeID, BoxNo, KeyNo, SerialNo, KeyType, Status)
    VALUES (1, 1, 3, ''K-TEST-3'', N''یدک'', N''نزد اداره''), (1, 1, 4, ''K-TEST-4'', N''یدک'', N''نزد اداره'');';
EXEC #expect_error N'Trigger', N'A closed complaint cannot change', 50450,
  N'UPDATE dbo.Complaint SET Priority = N''فوری'' WHERE ComplaintID = 4;';
EXEC #expect_error N'Trigger', N'A complaint in review cannot go back to «باز»', 50451,
  N'UPDATE dbo.Complaint SET FollowUpStatus = N''باز'' WHERE ComplaintID = 3;';
EXEC #expect_error N'Trigger', N'Closing a complaint needs a response', 50116,
  N'UPDATE dbo.Complaint SET FollowUpStatus = N''بسته'' WHERE ComplaintID = 1;';
EXEC #expect_error N'Trigger', N'A broken box cannot be rented', 50102,
  N'INSERT dbo.Rental (CustomerID, OfficeID, BoxNo, StartDate, EndDate, ContractAmount, ClerkID)
    VALUES (2, 1, 6, CAST(GETDATE() AS DATE), DATEADD(YEAR, 1, CAST(GETDATE() AS DATE)), 1000000, 2);';
EXEC #expect_error N'Trigger', N'Office box capacity (multi-row insert of 7 boxes into capacity 8 with 2)', 50106,
  N'INSERT dbo.POBox (OfficeID, BoxNo, RowNo, ColumnNo, TariffID, TariffApplyDate)
    SELECT 3, 10 + n, 5, n, 1, CAST(GETDATE() AS DATE) FROM (VALUES (1),(2),(3),(4),(5),(6),(7)) v(n);';
EXEC #expect_error N'Trigger', N'No supervision cycle (recursive check)', 50114,
  N'UPDATE dbo.Employee SET SupervisorID = 3, SupervisionStartDate = CAST(GETDATE() AS DATE) WHERE EmpID = 1;';
EXEC #expect_error N'Trigger', N'Individual subtype only for a «حقیقی» customer', 50110,
  N'INSERT dbo.IndividualCustomer (CustomerID, NationalID) VALUES (5, ''0023456787'');';
EXEC #expect_error N'Trigger', N'Disjoint subtypes: a package cannot also be a letter', 50120,
  N'INSERT dbo.Letter (ParcelID, LetterType) VALUES (''IRSAMPLE000004'', N''عادی'');';  -- 1.75 kg package
EXEC #expect_error N'Constraint', N'Filtered unique index: one active rental per box', 2601,
  N'INSERT dbo.Rental (CustomerID, OfficeID, BoxNo, StartDate, EndDate, ContractAmount, ClerkID)
    VALUES (2, 1, 1, CAST(GETDATE() AS DATE), DATEADD(YEAR, 1, CAST(GETDATE() AS DATE)), 1000000, 2);';

/* ---------------------------------------------------------------- 2. Rules (CREATE RULE / sp_bindrule) */
EXEC #expect_error N'Rule', N'rule_Email on Customer.Email (alias type EmailType)', 513,
  N'UPDATE dbo.Customer SET Email = ''not-an-email'' WHERE CustomerID = 1;';
EXEC #expect_error N'Rule', N'rule_PhoneNumber on Customer_Phone.Phone', 513,
  N'INSERT dbo.Customer_Phone (CustomerID, Phone) VALUES (1, ''09ab'');';
EXEC #expect_error N'Rule', N'rule_TrackingCode on Parcel.ParcelID (upper-case letters and digits)', 513,
  N'INSERT dbo.Parcel (ParcelID, Weight, SendDate, ReceiverName, Priority, Status, SenderID, ServiceType)
    VALUES (''ir-test-1'', 1, CAST(GETDATE() AS DATE), N''گیرنده'', N''عادی'', N''ثبت‌شده'', 1, N''عادی'');';
EXEC #expect_ok N'Rule', N'Valid values pass the rules',
  N'UPDATE dbo.Customer SET Email = ''valid.address@example.com'' WHERE CustomerID = 1;
    INSERT dbo.Customer_Phone (CustomerID, Phone) VALUES (1, ''+989121112233'');';

/* ---------------------------------------------------------------- 3. Triggers that act (multi-row, INSTEAD OF) */
EXEC #expect_ok N'Trigger', N'INSTEAD OF INSERT on view v_IndividualCustomerEntry: 2 rows → Customer + IndividualCustomer',
  N'DECLARE @before INT = (SELECT COUNT(*) FROM dbo.Customer);
    INSERT dbo.v_IndividualCustomerEntry (Name, Email, NationalID, Gender)
    VALUES (N''آزمون یک'', ''t1@example.com'', ''0012345679'', N''زن''), (N''آزمون دو'', ''t2@example.com'', ''0034567895'', N''مرد'');
    IF (SELECT COUNT(*) FROM dbo.Customer) <> @before + 2 THROW 59999, N''two customers expected'', 1;
    IF (SELECT COUNT(*) FROM dbo.v_IndividualCustomerEntry WHERE (Name = N''آزمون یک'' AND NationalID = ''0012345679'')
                                                          OR (Name = N''آزمون دو'' AND NationalID = ''0034567895'')) <> 2
        THROW 59999, N''rows were not matched to the right customer'', 1;
    IF EXISTS (SELECT 1 FROM dbo.Customer WHERE Name LIKE N''آزمون%'' AND CustomerType <> N''حقیقی'') THROW 59999, N''type must be حقیقی'', 1;';
EXEC #expect_ok N'Trigger', N'Multi-row status change writes one tracking event and one audit row per parcel',
  N'DECLARE @ev INT = (SELECT COUNT(*) FROM dbo.TrackingEvent), @au INT = (SELECT COUNT(*) FROM dbo.AuditLog WHERE TableName = ''Parcel'');
    UPDATE dbo.Parcel SET Status = N''در حال ارسال'' WHERE ParcelID IN (''IRSAMPLE000003'', ''IRSAMPLE000006'');
    IF (SELECT COUNT(*) FROM dbo.TrackingEvent) <> @ev + 2 THROW 59999, N''2 tracking events expected'', 1;
    IF (SELECT COUNT(*) FROM dbo.AuditLog WHERE TableName = ''Parcel'') <> @au + 2 THROW 59999, N''2 audit rows expected'', 1;
    IF EXISTS (SELECT 1 FROM dbo.AuditLog WHERE TableName = ''Parcel'' AND (ISJSON(NewData) = 0 OR ISJSON(OldData) = 0) AND AuditID > 0
               AND RecordKey IN (''IRSAMPLE000003'', ''IRSAMPLE000006'') AND Action = ''U'') THROW 59999, N''audit data must be JSON'', 1;';
EXEC #expect_error N'Trigger', N'Statement atomicity: one bad row rejects the whole multi-row UPDATE', 50402,
  N'UPDATE dbo.Parcel SET Status = N''در حال ارسال'' WHERE ParcelID IN (''IRSAMPLE000003'', ''IRSAMPLE000001'');';
EXEC #expect_ok N'Trigger', N'Cancelling a rental frees the box and returns its keys',
  N'UPDATE dbo.Rental SET ContractStatus = N''لغوشده'' WHERE ContractNo = 1000;
    IF (SELECT Status FROM dbo.POBox WHERE OfficeID = 1 AND BoxNo = 1) <> N''آزاد'' THROW 59999, N''box must be free'', 1;
    IF EXISTS (SELECT 1 FROM dbo.BoxKey WHERE OfficeID = 1 AND BoxNo = 1 AND Status = N''نزد مشتری'') THROW 59999, N''keys must be back'', 1;';
EXEC #expect_ok N'Trigger', N'Retiring a vehicle unassigns it from its mailman',
  N'UPDATE dbo.Vehicle SET Status = N''از رده خارج'' WHERE PlateNo = N''11-ب-345-22'';
    IF (SELECT PlateNo FROM dbo.Mailman WHERE EmpID = 3) IS NOT NULL THROW 59999, N''vehicle must be unassigned'', 1;';
EXEC #expect_ok N'Trigger', N'Deleting a registered parcel removes its letter row and tracking events',
  N'DELETE dbo.Parcel WHERE ParcelID = ''IRSAMPLE000003'';
    IF EXISTS (SELECT 1 FROM dbo.Letter WHERE ParcelID = ''IRSAMPLE000003'') OR EXISTS (SELECT 1 FROM dbo.TrackingEvent WHERE ParcelID = ''IRSAMPLE000003'')
        THROW 59999, N''dependent rows must be gone'', 1;';

/* ---------------------------------------------------------------- 4. Transactions */
EXEC #expect_ok N'Transaction', N'usp_OpenBoxRental commits rental + key + payment together',
  N'DECLARE @c INT;
    EXEC dbo.usp_OpenBoxRental @CustomerID = 6, @OfficeID = 1, @BoxNo = 3, @ClerkID = 2, @Months = 12, @FirstPayment = 1000000, @ContractNo = @c OUTPUT;
    IF NOT EXISTS (SELECT 1 FROM dbo.Rental WHERE ContractNo = @c AND ContractStatus = N''فعال'') THROW 59999, N''rental missing'', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.BoxKey WHERE OfficeID = 1 AND BoxNo = 3 AND Status = N''نزد مشتری'') THROW 59999, N''key missing'', 1;
    IF (SELECT SUM(Amount) FROM dbo.Payment WHERE ContractNo = @c) <> 1000000 THROW 59999, N''payment missing'', 1;
    IF (SELECT Status FROM dbo.POBox WHERE OfficeID = 1 AND BoxNo = 3) <> N''اجاره‌شده'' THROW 59999, N''box status'', 1;';
EXEC #expect_ok N'Transaction', N'Savepoint: ROLLBACK TRAN to a savepoint undoes only the later change',
  N'UPDATE dbo.Customer SET Email = ''first@example.com'' WHERE CustomerID = 2;
    SAVE TRANSACTION before_second;
    UPDATE dbo.Customer SET Email = ''second@example.com'' WHERE CustomerID = 2;
    ROLLBACK TRANSACTION before_second;
    IF (SELECT Email FROM dbo.Customer WHERE CustomerID = 2) <> ''first@example.com'' THROW 59999, N''savepoint rollback failed'', 1;
    IF @@TRANCOUNT <> 1 THROW 59999, N''outer transaction must still be open'', 1;';
EXEC #expect_ok N'Transaction', N'usp_BulkDispatchParcels: valid parcels move, others are reported',
  N'CREATE TABLE #r (ParcelID VARCHAR(24), Result NVARCHAR(100));
    INSERT #r EXEC dbo.usp_BulkDispatchParcels @ParcelIDs = N''IRSAMPLE000003,IRSAMPLE000006,IRSAMPLE000001,NOPE'';
    IF (SELECT COUNT(*) FROM dbo.Parcel WHERE ParcelID IN (''IRSAMPLE000003'', ''IRSAMPLE000006'') AND Status = N''در حال ارسال'') <> 2
        THROW 59999, N''two parcels should be dispatched'', 1;
    IF (SELECT COUNT(*) FROM #r WHERE Result <> N''ارسال شد'') <> 2 THROW 59999, N''two rejections expected'', 1;';
GO

-- The procedure owns its transaction: no outer transaction here, so the test shows the procedure's
-- own ROLLBACK (XACT_ABORT + TRY/CATCH + XACT_STATE). A failure in the 3rd step must undo steps 1–2.
DECLARE @rentals INT = (SELECT COUNT(*) FROM dbo.Rental), @keys INT = (SELECT COUNT(*) FROM dbo.BoxKey WHERE Status = N'نزد مشتری'),
        @box NVARCHAR(15) = (SELECT Status FROM dbo.POBox WHERE OfficeID = 1 AND BoxNo = 3), @n INT, @m NVARCHAR(400);
BEGIN TRY
    EXEC dbo.usp_OpenBoxRental @CustomerID = 6, @OfficeID = 1, @BoxNo = 3, @ClerkID = 2, @Months = 12, @FirstPayment = 900000000;
END TRY
BEGIN CATCH
    SELECT @n = ERROR_NUMBER(), @m = ERROR_MESSAGE();
    IF XACT_STATE() <> 0 ROLLBACK;
END CATCH;
INSERT #results (Area, Test, Expected, Actual, Message)
SELECT N'Transaction', N'usp_OpenBoxRental rolls back rental + key when the payment step fails (atomicity)', N'50109+unchanged',
       CAST(@n AS NVARCHAR(10)) + CASE WHEN (SELECT COUNT(*) FROM dbo.Rental) = @rentals
                                        AND (SELECT COUNT(*) FROM dbo.BoxKey WHERE Status = N'نزد مشتری') = @keys
                                        AND (SELECT Status FROM dbo.POBox WHERE OfficeID = 1 AND BoxNo = 3) = @box
                                       THEN N'+unchanged' ELSE N'+CHANGED' END, @m;
GO
DECLARE @emps INT = (SELECT COUNT(*) FROM dbo.Employee), @n INT, @m NVARCHAR(400);
BEGIN TRY
    EXEC dbo.usp_HireEmployee @FirstName = N'آزمون', @LastName = N'تراکنش', @NationalID = '0023456787', @Salary = 150000000,
         @OfficeID = 2, @Role = N'متصدی', @CounterNo = 7, @Phone = 'bad-phone';
END TRY
BEGIN CATCH
    SELECT @n = ERROR_NUMBER(), @m = ERROR_MESSAGE();
    IF XACT_STATE() <> 0 ROLLBACK;
END CATCH;
INSERT #results (Area, Test, Expected, Actual, Message)
SELECT N'Transaction', N'usp_HireEmployee rolls back the Employee row when the phone (rule) fails', N'513+unchanged',
       CAST(@n AS NVARCHAR(10)) + CASE WHEN (SELECT COUNT(*) FROM dbo.Employee) = @emps THEN N'+unchanged' ELSE N'+CHANGED' END, @m;
GO
EXEC #expect_ok N'Transaction', N'usp_DailyClosing runs its savepoint steps and commits (inner) without error',
  N'CREATE TABLE #log (Step NVARCHAR(100), Affected INT, Result NVARCHAR(400));
    INSERT #log EXEC dbo.usp_DailyClosing;
    IF (SELECT COUNT(*) FROM #log) <> 3 THROW 59999, N''three steps expected'', 1;
    IF EXISTS (SELECT 1 FROM #log WHERE Result <> N''موفق'') THROW 59999, N''a step failed'', 1;
    IF EXISTS (SELECT 1 FROM dbo.Rental WHERE ContractStatus = N''فعال'' AND EndDate < CAST(GETDATE() AS DATE)) THROW 59999, N''overdue contract still active'', 1;';
GO

/* ---------------------------------------------------------------- 5. Object counts (sys catalog) vs. the course criteria */
DECLARE @tables INT = (SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped = 0),
        @views INT = (SELECT COUNT(*) FROM sys.views WHERE is_ms_shipped = 0),
        @procs INT = (SELECT COUNT(*) FROM sys.procedures WHERE is_ms_shipped = 0);
INSERT #results (Area, Test, Expected, Actual, Message) VALUES
 (N'Counts', N'Views ≥ 2 × tables', N'ok', CASE WHEN @views >= 2 * @tables THEN N'ok' ELSE N'too few' END,
  CONCAT(N'views=', @views, N', tables=', @tables, N', required=', 2 * @tables)),
 (N'Counts', N'Stored procedures ≥ 4 × tables', N'ok', CASE WHEN @procs >= 4 * @tables THEN N'ok' ELSE N'too few' END,
  CONCAT(N'procedures=', @procs, N', required=', 4 * @tables)),
 (N'Counts', N'Scalar, inline and multi-statement functions exist', N'ok',
  CASE WHEN EXISTS (SELECT 1 FROM sys.objects WHERE type = 'FN') AND EXISTS (SELECT 1 FROM sys.objects WHERE type = 'IF')
            AND EXISTS (SELECT 1 FROM sys.objects WHERE type = 'TF') THEN N'ok' ELSE N'missing' END,
  (SELECT CONCAT(N'FN=', SUM(CASE WHEN type = 'FN' THEN 1 ELSE 0 END), N', IF=', SUM(CASE WHEN type = 'IF' THEN 1 ELSE 0 END),
                 N', TF=', SUM(CASE WHEN type = 'TF' THEN 1 ELSE 0 END)) FROM sys.objects)),
 (N'Counts', N'AFTER and INSTEAD OF triggers exist', N'ok',
  CASE WHEN EXISTS (SELECT 1 FROM sys.triggers WHERE is_instead_of_trigger = 1) AND EXISTS (SELECT 1 FROM sys.triggers WHERE is_instead_of_trigger = 0 AND parent_class = 1)
       THEN N'ok' ELSE N'missing' END,
  (SELECT CONCAT(N'AFTER=', SUM(1 - CAST(is_instead_of_trigger AS INT)), N', INSTEAD OF=', SUM(CAST(is_instead_of_trigger AS INT))) FROM sys.triggers WHERE parent_class = 1)),
 (N'Counts', N'Every alias type is used by at least one table column', N'ok',
  CASE WHEN NOT EXISTS (SELECT 1 FROM sys.types t WHERE t.is_user_defined = 1 AND t.is_table_type = 0
                        AND NOT EXISTS (SELECT 1 FROM sys.columns c JOIN sys.tables tb ON tb.object_id = c.object_id WHERE c.user_type_id = t.user_type_id))
       THEN N'ok' ELSE N'unused type' END,
  (SELECT CONCAT(N'alias types=', COUNT(*)) FROM sys.types WHERE is_user_defined = 1 AND is_table_type = 0)),
 (N'Counts', N'Rules exist and are bound to columns', N'ok',
  CASE WHEN (SELECT COUNT(*) FROM sys.objects WHERE type = 'R') >= 1 AND (SELECT COUNT(*) FROM sys.columns WHERE rule_object_id <> 0) >= 1 THEN N'ok' ELSE N'missing' END,
  (SELECT CONCAT(N'rules=', (SELECT COUNT(*) FROM sys.objects WHERE type = 'R'), N', bound columns=', COUNT(*))
     FROM sys.columns c JOIN sys.tables t ON t.object_id = c.object_id WHERE c.rule_object_id <> 0));
GO

/* ---------------------------------------------------------------- Report */
SELECT TestID, Area, Result, Test, Expected, Actual, Message FROM #results ORDER BY TestID;
SELECT COUNT(*) AS Tests, SUM(CASE WHEN Result = 'PASS' THEN 1 ELSE 0 END) AS Passed,
       SUM(CASE WHEN Result = 'FAIL' THEN 1 ELSE 0 END) AS Failed FROM #results;
DECLARE @failed INT = (SELECT COUNT(*) FROM #results WHERE Result = 'FAIL'), @total INT = (SELECT COUNT(*) FROM #results);
IF @failed > 0
BEGIN
    DECLARE @msg NVARCHAR(200) = CONCAT(@failed, N' of ', @total, N' database tests failed.');
    RAISERROR(@msg, 16, 1);
END
ELSE
    PRINT CONCAT(N'All ', @total, N' database tests passed.');
GO
