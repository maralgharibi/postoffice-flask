-- SQL Server 2016 SP1+; run on a fresh database only.
USE master;
GO
IF DB_ID(N'PostOfficeDB') IS NULL CREATE DATABASE PostOfficeDB COLLATE Persian_100_CI_AI;
GO
USE PostOfficeDB;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
/* ===================================================================== PostOfficeDB — سیستم اداره پست و صندوق پستی پیاده‌سازی مدل رابطه‌ای نرمال‌شده (BCNF) در SQL Server ترتیب ساخت جدول‌ها مهم است: اول جدول‌هایی که به جایی ارجاع نمی‌دهند. ===================================================================== */



/* ===================================================================== ۱. منطقه، آدرس و اداره پست ===================================================================== */


CREATE TABLE Province ( ProvinceName  NVARCHAR(50)  NOT NULL,
    AreaCode      VARCHAR(4)    NOT NULL,
    CONSTRAINT PK_Province          PRIMARY KEY (ProvinceName),
    CONSTRAINT UQ_Province_AreaCode UNIQUE (AreaCode),                 CONSTRAINT CK_Province_AreaCode CHECK (AreaCode NOT LIKE '%[^0-9]%') ); 
GO



CREATE TABLE Region ( RegionID      INT IDENTITY(1,1) NOT NULL,
    RegionName    NVARCHAR(100) NOT NULL,
    ProvinceName  NVARCHAR(50)  NOT NULL,
    CenterCity    NVARCHAR(50)  NULL,
    CoverageArea  DECIMAL(10,2) NULL,                                   CONSTRAINT PK_Region              PRIMARY KEY (RegionID),
    CONSTRAINT UQ_Region_Name         UNIQUE (RegionName, ProvinceName),
    CONSTRAINT FK_Region_Province     FOREIGN KEY (ProvinceName) REFERENCES Province(ProvinceName),
    CONSTRAINT CK_Region_CoverageArea CHECK (CoverageArea > 0) ); 
GO



CREATE TABLE PostalAddress ( PostalCode    CHAR(10)      NOT NULL,
    City          NVARCHAR(50)  NOT NULL,
    Street        NVARCHAR(100) NOT NULL,
    BuildingNo    NVARCHAR(10)  NULL,
    CONSTRAINT PK_PostalAddress    PRIMARY KEY (PostalCode),
    CONSTRAINT CK_PostalAddress_PC CHECK (PostalCode COLLATE Latin1_General_100_BIN2 NOT LIKE '%[^0-9]%' AND LEN(PostalCode)=10) ); 
GO



CREATE TABLE PostOffice ( OfficeID        INT IDENTITY(1,1) NOT NULL,
    OfficeName      NVARCHAR(100) NOT NULL,
    Email           VARCHAR(100)  NULL,
    OfficeType      NVARCHAR(20)  NOT NULL CONSTRAINT DF_PostOffice_Type DEFAULT N'شعبه',
    FoundedDate     DATE          NULL,
    PostalCode      CHAR(10)      NOT NULL,
    OpenTime        TIME(0)       NULL,
    CloseTime       TIME(0)       NULL,
    BoxCapacity     INT           NOT NULL CONSTRAINT DF_PostOffice_BoxCap DEFAULT 0,
    RegionID        INT           NOT NULL,
    ManagerID       INT           NULL,
    ManageStartDate DATE          NULL,
    CONSTRAINT PK_PostOffice           PRIMARY KEY (OfficeID),
    CONSTRAINT FK_PostOffice_Address   FOREIGN KEY (PostalCode) REFERENCES PostalAddress(PostalCode),
    CONSTRAINT FK_PostOffice_Region    FOREIGN KEY (RegionID)   REFERENCES Region(RegionID),
    CONSTRAINT CK_PostOffice_Type      CHECK (OfficeType IN (N'مرکزی', N'شعبه', N'باجه')),
    CONSTRAINT CK_PostOffice_Hours     CHECK (CloseTime > OpenTime),
    CONSTRAINT CK_PostOffice_BoxCap    CHECK (BoxCapacity >= 0),
    CONSTRAINT CK_PostOffice_Manager   CHECK ((ManagerID IS NULL AND ManageStartDate IS NULL) OR (ManagerID IS NOT NULL AND ManageStartDate IS NOT NULL)) ); 
GO
 CREATE UNIQUE INDEX UQ_PostOffice_Manager ON PostOffice(ManagerID) WHERE ManagerID IS NOT NULL; 
GO



CREATE TABLE PostOffice_Phone ( OfficeID  INT         NOT NULL,
    Phone     VARCHAR(15) NOT NULL,
    CONSTRAINT PK_PostOffice_Phone PRIMARY KEY (OfficeID, Phone),
    CONSTRAINT FK_PostOfficePhone_Office FOREIGN KEY (OfficeID) REFERENCES PostOffice(OfficeID) ON DELETE CASCADE,
    CONSTRAINT CK_PostOfficePhone_Phone  CHECK (Phone NOT LIKE '%[^0-9+]%') ); 
GO


/* ===================================================================== ۲. کارمند، زیرکلاس‌ها و وسیله نقلیه ===================================================================== */


CREATE TABLE Employee ( EmpID                INT IDENTITY(1,1) NOT NULL,
    FirstName            NVARCHAR(50)  NOT NULL,
    LastName             NVARCHAR(50)  NOT NULL,
    NationalID           CHAR(10)      NOT NULL,
    BirthDate            DATE          NULL,
    Gender               NVARCHAR(3)   NULL,
    Salary               DECIMAL(15,0) NOT NULL,
    HireDate             DATE          NOT NULL CONSTRAINT DF_Employee_HireDate DEFAULT CAST(GETDATE() AS DATE),
    Email                VARCHAR(100)  NULL,
    PostalCode           CHAR(10)      NULL,
    Education            NVARCHAR(50)  NULL,
    ContractType         NVARCHAR(20)  NULL,
    OfficeID             INT           NOT NULL,
    WorkStartDate        DATE          NULL,
    Position             NVARCHAR(50)  NULL,
    SupervisorID         INT           NULL,
    SupervisionStartDate DATE          NULL,
    CONSTRAINT PK_Employee            PRIMARY KEY (EmpID),
    CONSTRAINT UQ_Employee_NationalID UNIQUE (NationalID),              CONSTRAINT FK_Employee_Address    FOREIGN KEY (PostalCode)   REFERENCES PostalAddress(PostalCode),
    CONSTRAINT FK_Employee_Office     FOREIGN KEY (OfficeID)     REFERENCES PostOffice(OfficeID),
    CONSTRAINT FK_Employee_Supervisor FOREIGN KEY (SupervisorID) REFERENCES Employee(EmpID),
    CONSTRAINT CK_Employee_NationalID CHECK (NationalID COLLATE Latin1_General_100_BIN2 NOT LIKE '%[^0-9]%' AND LEN(NationalID)=10),
    CONSTRAINT CK_Employee_Gender     CHECK (Gender IN (N'مرد', N'زن')),
    CONSTRAINT CK_Employee_Salary     CHECK (Salary > 0),
    CONSTRAINT CK_Employee_Contract   CHECK (ContractType IN (N'رسمی', N'پیمانی', N'قراردادی')),
    CONSTRAINT CK_Employee_Dates      CHECK (BirthDate < HireDate),
    CONSTRAINT CK_Employee_SelfSup    CHECK (SupervisorID <> EmpID) ); 
GO



CREATE TABLE Employee_Phone ( EmpID  INT         NOT NULL,
    Phone  VARCHAR(15) NOT NULL,
    CONSTRAINT PK_Employee_Phone PRIMARY KEY (EmpID, Phone),
    CONSTRAINT FK_EmployeePhone_Emp FOREIGN KEY (EmpID) REFERENCES Employee(EmpID) ON DELETE CASCADE,
    CONSTRAINT CK_EmployeePhone_Phone CHECK (Phone NOT LIKE '%[^0-9+]%') ); 
GO



CREATE TABLE Manager ( EmpID            INT           NOT NULL,
    AppointDate      DATE          NOT NULL,
    ManagementLevel  NVARCHAR(20)  NULL,
    ManagementBonus  DECIMAL(15,0) NOT NULL CONSTRAINT DF_Manager_Bonus DEFAULT 0,
    CONSTRAINT PK_Manager       PRIMARY KEY (EmpID),
    CONSTRAINT FK_Manager_Emp   FOREIGN KEY (EmpID) REFERENCES Employee(EmpID) ON DELETE CASCADE,
    CONSTRAINT CK_Manager_Bonus CHECK (ManagementBonus >= 0) ); 
GO


ALTER TABLE PostOffice ADD CONSTRAINT FK_PostOffice_Manager FOREIGN KEY (ManagerID) REFERENCES Manager(EmpID); 
GO



CREATE TABLE Clerk ( EmpID        INT          NOT NULL,
    CounterNo    INT          NOT NULL,
    WorkShift    NVARCHAR(5)  NULL,
    AccessLevel  TINYINT      NOT NULL CONSTRAINT DF_Clerk_Access DEFAULT 1,
    CONSTRAINT PK_Clerk        PRIMARY KEY (EmpID),
    CONSTRAINT FK_Clerk_Emp    FOREIGN KEY (EmpID) REFERENCES Employee(EmpID) ON DELETE CASCADE,
    CONSTRAINT CK_Clerk_Counter CHECK (CounterNo > 0),
    CONSTRAINT CK_Clerk_Shift  CHECK (WorkShift IN (N'صبح', N'عصر', N'شب')),
    CONSTRAINT CK_Clerk_Access CHECK (AccessLevel BETWEEN 1 AND 5) ); 
GO



CREATE TABLE VehicleModel ( Model     NVARCHAR(50) NOT NULL,
    Type      NVARCHAR(20) NOT NULL,
    Capacity  DECIMAL(8,2) NOT NULL,                 CONSTRAINT PK_VehicleModel PRIMARY KEY (Model),
    CONSTRAINT CK_VehicleModel_Type CHECK (Type IN (N'موتورسیکلت', N'خودرو', N'وانت', N'کامیون')),
    CONSTRAINT CK_VehicleModel_Cap  CHECK (Capacity > 0) ); 
GO



CREATE TABLE Vehicle ( PlateNo          NVARCHAR(20) NOT NULL,
    Model            NVARCHAR(50) NOT NULL,
    ManufactureYear  SMALLINT     NULL,
    Color NVARCHAR(20) NULL,
    Mileage INT NOT NULL CONSTRAINT DF_Vehicle_Mileage DEFAULT 0,
    InsuranceExpiry  DATE         NULL,
    Status           NVARCHAR(15) NOT NULL CONSTRAINT DF_Vehicle_Status DEFAULT N'فعال',
    CONSTRAINT PK_Vehicle         PRIMARY KEY (PlateNo),
    CONSTRAINT FK_Vehicle_Model   FOREIGN KEY (Model) REFERENCES VehicleModel(Model),
    CONSTRAINT CK_Vehicle_Year    CHECK (ManufactureYear BETWEEN 1980 AND 2100),
    CONSTRAINT CK_Vehicle_Mileage CHECK (Mileage >= 0),
    CONSTRAINT CK_Vehicle_Status  CHECK (Status IN (N'فعال', N'در تعمیر', N'از رده خارج')) ); 
GO



CREATE TABLE Mailman ( EmpID              INT          NOT NULL,
    LicenseNo          VARCHAR(20)  NOT NULL,
    LicenseExpiry      DATE         NULL,
    DeliveryArea       NVARCHAR(100) NULL,
    PlateNo            NVARCHAR(20) NULL,
    VehicleAssignDate  DATE         NULL,
    StartKm            INT          NULL,
    CONSTRAINT PK_Mailman         PRIMARY KEY (EmpID),
    CONSTRAINT UQ_Mailman_License UNIQUE (LicenseNo),                    CONSTRAINT FK_Mailman_Emp     FOREIGN KEY (EmpID)   REFERENCES Employee(EmpID) ON DELETE CASCADE,
    CONSTRAINT FK_Mailman_Vehicle FOREIGN KEY (PlateNo) REFERENCES Vehicle(PlateNo),
    CONSTRAINT CK_Mailman_StartKm CHECK (StartKm >= 0) ); 
GO


/* ===================================================================== ۳. مشتری و زیرکلاس‌ها ===================================================================== */


CREATE TABLE Customer ( CustomerID    INT IDENTITY(1,1) NOT NULL,
    Name          NVARCHAR(150) NOT NULL,
    CustomerType  NVARCHAR(10)  NOT NULL,
    Email VARCHAR(100) NULL,
    PostalCode CHAR(10) NULL,
    JoinDate DATE NOT NULL CONSTRAINT DF_Customer_JoinDate DEFAULT CAST(GETDATE() AS DATE),
    CONSTRAINT PK_Customer         PRIMARY KEY (CustomerID),
    CONSTRAINT FK_Customer_Address FOREIGN KEY (PostalCode) REFERENCES PostalAddress(PostalCode),
    CONSTRAINT CK_Customer_Type    CHECK (CustomerType IN (N'حقیقی', N'حقوقی')) ); 
GO



CREATE TABLE Customer_Phone ( CustomerID  INT         NOT NULL,
    Phone       VARCHAR(15) NOT NULL,
    CONSTRAINT PK_Customer_Phone PRIMARY KEY (CustomerID, Phone),
    CONSTRAINT FK_CustomerPhone_Cust FOREIGN KEY (CustomerID) REFERENCES Customer(CustomerID) ON DELETE CASCADE,
    CONSTRAINT CK_CustomerPhone_Phone CHECK (Phone NOT LIKE '%[^0-9+]%') ); 
GO



CREATE TABLE IndividualCustomer ( CustomerID  INT          NOT NULL,
    NationalID  CHAR(10)     NOT NULL,
    BirthDate   DATE         NULL,
    Gender      NVARCHAR(3)  NULL,
    FatherName  NVARCHAR(50) NULL,
    Occupation  NVARCHAR(50) NULL,
    CONSTRAINT PK_IndividualCustomer PRIMARY KEY (CustomerID),
    CONSTRAINT UQ_IndCust_NationalID UNIQUE (NationalID),                CONSTRAINT FK_IndCust_Customer   FOREIGN KEY (CustomerID) REFERENCES Customer(CustomerID) ON DELETE CASCADE,
    CONSTRAINT CK_IndCust_NationalID CHECK (NationalID COLLATE Latin1_General_100_BIN2 NOT LIKE '%[^0-9]%' AND LEN(NationalID)=10),
    CONSTRAINT CK_IndCust_Gender     CHECK (Gender IN (N'مرد', N'زن')) ); 
GO



CREATE TABLE OrganizationCustomer ( CustomerID         INT           NOT NULL,
    RegNo              VARCHAR(20)   NOT NULL,
    CompanyName        NVARCHAR(150) NOT NULL,
    NationalCompanyID  CHAR(11)      NOT NULL,
    EconomicCode       VARCHAR(14)   NOT NULL,
    Representative     NVARCHAR(100) NULL,
    ActivityType       NVARCHAR(50)  NULL,
    CONSTRAINT PK_OrganizationCustomer PRIMARY KEY (CustomerID),
    CONSTRAINT UQ_OrgCust_RegNo        UNIQUE (RegNo),                   CONSTRAINT UQ_OrgCust_NationalID   UNIQUE (NationalCompanyID),
    CONSTRAINT UQ_OrgCust_EconomicCode UNIQUE (EconomicCode),
    CONSTRAINT FK_OrgCust_Customer     FOREIGN KEY (CustomerID) REFERENCES Customer(CustomerID) ON DELETE CASCADE ); 
GO


/* ===================================================================== ۴. صندوق پستی، کلید و تعرفه ===================================================================== */


CREATE TABLE Tariff ( TariffID         INT IDENTITY(1,1) NOT NULL,
    Title            NVARCHAR(100) NOT NULL,
    BoxSize          NVARCHAR(10)  NOT NULL,
    AnnualFee        DECIMAL(15,0) NOT NULL,
    Deposit          DECIMAL(15,0) NOT NULL CONSTRAINT DF_Tariff_Deposit  DEFAULT 0,
    DiscountPercent  DECIMAL(5,2)  NOT NULL CONSTRAINT DF_Tariff_Discount DEFAULT 0,
    ValidFrom        DATE          NOT NULL,
    ValidTo          DATE          NULL,
    CONSTRAINT PK_Tariff          PRIMARY KEY (TariffID),
    CONSTRAINT UQ_Tariff_SizeDate UNIQUE (BoxSize, ValidFrom),            CONSTRAINT CK_Tariff_Size     CHECK (BoxSize IN (N'کوچک', N'متوسط', N'بزرگ')),
    CONSTRAINT CK_Tariff_Fee      CHECK (AnnualFee > 0 AND Deposit >= 0),
    CONSTRAINT CK_Tariff_Discount CHECK (DiscountPercent BETWEEN 0 AND 100),
    CONSTRAINT CK_Tariff_Dates    CHECK (ValidTo > ValidFrom) ); 
GO



CREATE TABLE POBox ( OfficeID         INT          NOT NULL,
    BoxNo            INT          NOT NULL,
    Status           NVARCHAR(15) NOT NULL CONSTRAINT DF_POBox_Status DEFAULT N'آزاد',
    RowNo            INT          NOT NULL,
    ColumnNo         INT          NOT NULL,
    LockType         NVARCHAR(20) NULL,
    InstallDate      DATE         NULL,
    TariffID         INT          NOT NULL,
    TariffApplyDate  DATE         NULL,
    CONSTRAINT PK_POBox          PRIMARY KEY (OfficeID, BoxNo),
    CONSTRAINT UQ_POBox_Position UNIQUE (OfficeID, RowNo, ColumnNo),      CONSTRAINT FK_POBox_Office   FOREIGN KEY (OfficeID) REFERENCES PostOffice(OfficeID),
    CONSTRAINT FK_POBox_Tariff   FOREIGN KEY (TariffID) REFERENCES Tariff(TariffID),
    CONSTRAINT CK_POBox_BoxNo    CHECK (BoxNo > 0 AND RowNo > 0 AND ColumnNo > 0),
    CONSTRAINT CK_POBox_Status   CHECK (Status IN (N'آزاد', N'اجاره‌شده', N'خراب')) ); 
GO



CREATE TABLE BoxKey ( OfficeID    INT          NOT NULL,
    BoxNo       INT          NOT NULL,
    KeyNo       TINYINT      NOT NULL,
    SerialNo    VARCHAR(30)  NOT NULL,
    KeyType     NVARCHAR(5)  NOT NULL CONSTRAINT DF_BoxKey_Type   DEFAULT N'اصلی',
    IssueDate   DATE         NULL,
    ReturnDate  DATE         NULL,
    Status      NVARCHAR(15) NOT NULL CONSTRAINT DF_BoxKey_Status DEFAULT N'نزد اداره',
    CONSTRAINT PK_BoxKey        PRIMARY KEY (OfficeID, BoxNo, KeyNo),
    CONSTRAINT UQ_BoxKey_Serial UNIQUE (SerialNo),                        CONSTRAINT FK_BoxKey_POBox  FOREIGN KEY (OfficeID, BoxNo) REFERENCES POBox(OfficeID, BoxNo) ON DELETE CASCADE,
    CONSTRAINT CK_BoxKey_Type   CHECK (KeyType IN (N'اصلی', N'یدک')),
    CONSTRAINT CK_BoxKey_Status CHECK (Status IN (N'نزد مشتری', N'نزد اداره', N'مفقود')),
    CONSTRAINT CK_BoxKey_Dates  CHECK (ReturnDate >= IssueDate) ); 
GO


/* ===================================================================== ۵. قرارداد اجاره (تجمیع) و پرداخت ===================================================================== */


CREATE TABLE Rental ( ContractNo      INT IDENTITY(1000,1) NOT NULL,
    CustomerID      INT           NOT NULL,
    OfficeID        INT           NOT NULL,
    BoxNo           INT           NOT NULL,
    StartDate       DATE          NOT NULL,
    EndDate         DATE          NOT NULL,
    ContractAmount  DECIMAL(15,0) NOT NULL,
    ContractStatus  NVARCHAR(15)  NOT NULL CONSTRAINT DF_Rental_Status  DEFAULT N'فعال',
    ClerkID         INT           NOT NULL,
    RegisterDate    DATE          NOT NULL CONSTRAINT DF_Rental_RegDate DEFAULT CAST(GETDATE() AS DATE),
    CONSTRAINT PK_Rental          PRIMARY KEY (ContractNo),
    CONSTRAINT UQ_Rental_BoxStart UNIQUE (OfficeID, BoxNo, StartDate),   CONSTRAINT FK_Rental_Customer FOREIGN KEY (CustomerID)      REFERENCES Customer(CustomerID),
    CONSTRAINT FK_Rental_POBox    FOREIGN KEY (OfficeID, BoxNo) REFERENCES POBox(OfficeID, BoxNo),
    CONSTRAINT FK_Rental_Clerk    FOREIGN KEY (ClerkID)         REFERENCES Clerk(EmpID),
    CONSTRAINT CK_Rental_Dates    CHECK (EndDate > StartDate),
    CONSTRAINT CK_Rental_Amount   CHECK (ContractAmount >= 0),
    CONSTRAINT CK_Rental_Status   CHECK (ContractStatus IN (N'فعال', N'پایان‌یافته', N'لغوشده')) ); 
GO



CREATE TABLE Payment ( TrackingCode   VARCHAR(30)   NOT NULL,
    Amount         DECIMAL(15,0) NOT NULL,
    PayDate        DATETIME2(0)  NOT NULL CONSTRAINT DF_Payment_Date   DEFAULT SYSDATETIME(),
    Method         NVARCHAR(10)  NOT NULL,
    TransactionNo  VARCHAR(30)   NULL,
    Bank           NVARCHAR(50)  NULL,
    PayStatus      NVARCHAR(10)  NOT NULL CONSTRAINT DF_Payment_Status DEFAULT N'موفق',
    ContractNo     INT           NOT NULL,
    InstallmentNo  TINYINT       NOT NULL CONSTRAINT DF_Payment_Inst   DEFAULT 1,
    CONSTRAINT PK_Payment          PRIMARY KEY (TrackingCode),
    CONSTRAINT FK_Payment_Rental   FOREIGN KEY (ContractNo) REFERENCES Rental(ContractNo),
    CONSTRAINT CK_Payment_Amount   CHECK (Amount > 0),
    CONSTRAINT CK_Payment_Method   CHECK (Method IN (N'نقدی', N'کارت', N'اینترنتی')),
    CONSTRAINT CK_Payment_Status   CHECK (PayStatus IN (N'موفق', N'ناموفق', N'در انتظار')),
    CONSTRAINT CK_Payment_Inst     CHECK (InstallmentNo >= 1),
    CONSTRAINT CK_Payment_BankInfo CHECK (Method = N'نقدی' OR (Bank IS NOT NULL AND TransactionNo IS NOT NULL)) ); 
GO
 CREATE UNIQUE INDEX UQ_Payment_Transaction ON Payment(Bank, TransactionNo) WHERE Bank IS NOT NULL AND TransactionNo IS NOT NULL; 
GO


/* ===================================================================== ۶. مرسوله، تحویل و رهگیری ===================================================================== */


CREATE TABLE Parcel ( ParcelID            VARCHAR(24)   NOT NULL,
    Weight              DECIMAL(8,3)  NOT NULL,
    SendDate            DATE          NOT NULL CONSTRAINT DF_Parcel_SendDate DEFAULT CAST(GETDATE() AS DATE),
    ReceiverName        NVARCHAR(100) NOT NULL,
    ReceiverPhone       VARCHAR(15)   NULL,
    ReceiverPostalCode  CHAR(10)      NULL,
    DeclaredValue       DECIMAL(15,0) NOT NULL CONSTRAINT DF_Parcel_Value    DEFAULT 0,
    Priority            NVARCHAR(10)  NOT NULL CONSTRAINT DF_Parcel_Priority DEFAULT N'عادی',
    Status              NVARCHAR(15)  NOT NULL CONSTRAINT DF_Parcel_Status   DEFAULT N'ثبت‌شده',
    SenderID            INT           NOT NULL,
    ServiceType         NVARCHAR(10)  NOT NULL CONSTRAINT DF_Parcel_Service  DEFAULT N'عادی',
    RegisterDate        DATETIME2(0)  NOT NULL CONSTRAINT DF_Parcel_RegDate  DEFAULT SYSDATETIME(),
    MailmanID           INT           NULL,
    OfficeID            INT           NULL,
    BoxNo               INT           NULL,
    DeliveryTime        DATETIME2(0)  NULL,
    ReceivedBy          NVARCHAR(100) NULL,
    DeliveryStatus      NVARCHAR(15)  NULL,
    CONSTRAINT PK_Parcel          PRIMARY KEY (ParcelID),
    CONSTRAINT FK_Parcel_Address  FOREIGN KEY (ReceiverPostalCode) REFERENCES PostalAddress(PostalCode),
    CONSTRAINT FK_Parcel_Sender   FOREIGN KEY (SenderID)           REFERENCES Customer(CustomerID),
    CONSTRAINT FK_Parcel_Mailman  FOREIGN KEY (MailmanID)          REFERENCES Mailman(EmpID),
    CONSTRAINT FK_Parcel_POBox    FOREIGN KEY (OfficeID, BoxNo)    REFERENCES POBox(OfficeID, BoxNo),
    CONSTRAINT CK_Parcel_Weight   CHECK (Weight > 0),
    CONSTRAINT CK_Parcel_Value    CHECK (DeclaredValue >= 0),
    CONSTRAINT CK_Parcel_Priority CHECK (Priority IN (N'عادی', N'فوری')),
    CONSTRAINT CK_Parcel_Status   CHECK (Status IN (N'ثبت‌شده', N'در حال ارسال', N'تحویل‌شده', N'برگشتی')),
    CONSTRAINT CK_Parcel_Service  CHECK (ServiceType IN (N'عادی', N'سفارشی', N'پیشتاز', N'ویژه')),
    CONSTRAINT CK_Parcel_DelivSt  CHECK (DeliveryStatus IN (N'موفق', N'ناموفق')),
    CONSTRAINT CK_Parcel_Delivery CHECK ( (MailmanID IS NULL AND OfficeID IS NULL AND BoxNo IS NULL AND DeliveryTime IS NULL) OR (MailmanID IS NOT NULL AND OfficeID IS NOT NULL AND BoxNo IS NOT NULL AND DeliveryTime IS NOT NULL)) ); 
GO



CREATE TABLE Letter ( ParcelID      VARCHAR(24)  NOT NULL,
    LetterType    NVARCHAR(10) NOT NULL CONSTRAINT DF_Letter_Type DEFAULT N'عادی',
    PageCount     SMALLINT     NULL,
    EnvelopeSize  NVARCHAR(10) NULL,
    CONSTRAINT PK_Letter        PRIMARY KEY (ParcelID),
    CONSTRAINT FK_Letter_Parcel FOREIGN KEY (ParcelID) REFERENCES Parcel(ParcelID) ON DELETE CASCADE,
    CONSTRAINT CK_Letter_Type   CHECK (LetterType IN (N'عادی', N'سفارشی')),
    CONSTRAINT CK_Letter_Pages  CHECK (PageCount > 0) ); 
GO



CREATE TABLE Package ( ParcelID       VARCHAR(24)   NOT NULL,
    Content        NVARCHAR(200) NULL,
    Length         DECIMAL(7,2)  NOT NULL,
    Width DECIMAL(7,2) NOT NULL,
    Height DECIMAL(7,2) NOT NULL,
    IsFragile BIT NOT NULL CONSTRAINT DF_Package_Fragile DEFAULT 0,
    PackagingType  NVARCHAR(30)  NULL,
    CONSTRAINT PK_Package        PRIMARY KEY (ParcelID),
    CONSTRAINT FK_Package_Parcel FOREIGN KEY (ParcelID) REFERENCES Parcel(ParcelID) ON DELETE CASCADE,
    CONSTRAINT CK_Package_Dims   CHECK (Length > 0 AND Width > 0 AND Height > 0) ); 
GO



CREATE TABLE TrackingEvent ( ParcelID     VARCHAR(24)   NOT NULL,
    EventNo      INT           NOT NULL,
    EventDate    DATE          NOT NULL,
    EventTime    TIME(0)       NOT NULL,
    Status       NVARCHAR(50)  NOT NULL,
    Location     NVARCHAR(100) NULL,
    Description  NVARCHAR(500) NULL,
    CONSTRAINT PK_TrackingEvent       PRIMARY KEY (ParcelID, EventNo),
    CONSTRAINT UQ_TrackingEvent_Time  UNIQUE (ParcelID, EventDate, EventTime),
    CONSTRAINT FK_TrackingEvent_Parcel FOREIGN KEY (ParcelID) REFERENCES Parcel(ParcelID) ON DELETE CASCADE,
    CONSTRAINT CK_TrackingEvent_No    CHECK (EventNo > 0) ); 
GO


/* ===================================================================== ۷. شکایت ===================================================================== */


CREATE TABLE Complaint ( ComplaintID     INT IDENTITY(1,1) NOT NULL,
    Subject         NVARCHAR(150) NOT NULL,
    Text            NVARCHAR(MAX) NOT NULL,
    RegisterDate    DATETIME2(0)  NOT NULL CONSTRAINT DF_Complaint_RegDate DEFAULT SYSDATETIME(),
    FollowUpStatus  NVARCHAR(15)  NOT NULL CONSTRAINT DF_Complaint_Status  DEFAULT N'باز',
    Priority        NVARCHAR(10)  NOT NULL CONSTRAINT DF_Complaint_Prio    DEFAULT N'عادی',
    Response        NVARCHAR(MAX) NULL,
    ResponseDate    DATETIME2(0)  NULL,
    Channel         NVARCHAR(10)  NOT NULL,
    CustomerID      INT           NOT NULL,
    ParcelID        VARCHAR(24)   NULL,              CONSTRAINT PK_Complaint          PRIMARY KEY (ComplaintID),
    CONSTRAINT FK_Complaint_Customer FOREIGN KEY (CustomerID) REFERENCES Customer(CustomerID),
    CONSTRAINT FK_Complaint_Parcel   FOREIGN KEY (ParcelID)   REFERENCES Parcel(ParcelID),
    CONSTRAINT CK_Complaint_Status   CHECK (FollowUpStatus IN (N'باز', N'در حال بررسی', N'بسته')),
    CONSTRAINT CK_Complaint_Priority CHECK (Priority IN (N'عادی', N'مهم', N'فوری')),
    CONSTRAINT CK_Complaint_Channel  CHECK (Channel IN (N'حضوری', N'تلفنی', N'اینترنتی')),
    CONSTRAINT CK_Complaint_Response CHECK (ResponseDate >= RegisterDate) ); 
GO


-- 2. Views
CREATE VIEW v_Employee AS SELECT e.*, DATEDIFF(YEAR, e.BirthDate, GETDATE()) - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, e.BirthDate, GETDATE()), e.BirthDate) > GETDATE() THEN 1 ELSE 0 END AS Age, DATEDIFF(YEAR, e.HireDate, GETDATE()) - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, e.HireDate, GETDATE()), e.HireDate) > GETDATE() THEN 1 ELSE 0 END AS WorkExperience FROM Employee e; 
GO


CREATE VIEW v_IndividualCustomer AS SELECT i.*, DATEDIFF(YEAR, i.BirthDate, GETDATE()) - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, i.BirthDate, GETDATE()), i.BirthDate) > GETDATE() THEN 1 ELSE 0 END AS Age FROM IndividualCustomer i; 
GO


CREATE VIEW v_Rental AS SELECT r.*, DATEDIFF(DAY, r.StartDate, r.EndDate) AS DurationDays FROM Rental r; 
GO


CREATE VIEW v_POBox AS          SELECT b.*, t.BoxSize AS Size, t.AnnualFee FROM POBox b JOIN Tariff t ON t.TariffID = b.TariffID; 
GO


CREATE VIEW v_PostOfficeStats AS SELECT o.OfficeID, o.OfficeName, (SELECT COUNT(*) FROM POBox    b WHERE b.OfficeID = o.OfficeID) AS BoxCount, (SELECT COUNT(*) FROM Employee e WHERE e.OfficeID = o.OfficeID) AS EmployeeCount FROM PostOffice o; 
GO


CREATE VIEW v_RegionStats AS SELECT r.RegionID, r.RegionName, COUNT(o.OfficeID) AS OfficeCount FROM Region r LEFT JOIN PostOffice o ON o.RegionID = r.RegionID GROUP BY r.RegionID, r.RegionName; 
GO


CREATE VIEW v_Mailman AS SELECT m.*, (SELECT COUNT(*) FROM Parcel p WHERE p.MailmanID = m.EmpID) AS DeliveryCount FROM Mailman m; 
GO


CREATE VIEW v_Customer AS SELECT c.*, (SELECT COUNT(*) FROM Parcel p WHERE p.SenderID = c.CustomerID) AS ParcelCount FROM Customer c; 
GO


CREATE VIEW v_Package AS SELECT pk.*, CAST(pk.Length * pk.Width * pk.Height AS DECIMAL(18,2)) AS Volume FROM Package pk; 
GO


CREATE VIEW dbo.v_AvailableBoxes AS
SELECT * FROM v_POBox WHERE Status=N'آزاد';
GO

CREATE VIEW dbo.v_ActiveRentals AS
SELECT * FROM v_Rental WHERE ContractStatus=N'فعال';
GO

CREATE VIEW dbo.v_RentalBalance AS
SELECT r.ContractNo,r.CustomerID,r.ContractAmount, COALESCE(p.Paid,0) AS Paid,r.ContractAmount-COALESCE(p.Paid,0) AS Balance FROM Rental r LEFT JOIN (SELECT ContractNo,SUM(Amount) Paid FROM Payment WHERE PayStatus=N'موفق' GROUP BY ContractNo) p ON p.ContractNo=r.ContractNo;
GO

CREATE VIEW dbo.v_OverdueRentals AS
SELECT * FROM v_ActiveRentals WHERE EndDate<CAST(GETDATE() AS date);
GO

CREATE VIEW dbo.v_ParcelDetails AS
SELECT p.*,c.Name AS SenderName FROM Parcel p JOIN Customer c ON c.CustomerID=p.SenderID;
GO

CREATE VIEW dbo.v_LatestTracking AS
SELECT ParcelID,EventNo,EventDate,EventTime,Status,Location,Description FROM (SELECT t.*,ROW_NUMBER() OVER(PARTITION BY ParcelID ORDER BY EventNo DESC) rn FROM TrackingEvent t) x WHERE rn=1;
GO

CREATE VIEW dbo.v_OpenComplaints AS
SELECT * FROM Complaint WHERE FollowUpStatus<>N'بسته';
GO

CREATE VIEW dbo.v_OfficeEmployees AS
SELECT e.EmpID,e.FirstName,e.LastName,e.Position,o.OfficeID,o.OfficeName FROM Employee e JOIN PostOffice o ON o.OfficeID=e.OfficeID;
GO

CREATE VIEW dbo.v_OfficeRevenue AS
SELECT r.OfficeID,SUM(p.Amount) Revenue FROM Rental r JOIN Payment p ON p.ContractNo=r.ContractNo WHERE p.PayStatus=N'موفق' GROUP BY r.OfficeID;
GO

CREATE VIEW dbo.v_ExpiringInsurance AS
SELECT * FROM Vehicle WHERE InsuranceExpiry<=DATEADD(day,30,CAST(GETDATE() AS date));
GO

CREATE VIEW dbo.v_CustomerDetails AS
SELECT c.*,i.NationalID,o.CompanyName,o.NationalCompanyID FROM Customer c LEFT JOIN IndividualCustomer i ON i.CustomerID=c.CustomerID LEFT JOIN OrganizationCustomer o ON o.CustomerID=c.CustomerID;
GO

-- 3. Domains: alias types specify storage; CHECK constraints in section 1 enforce values.
CREATE TYPE dbo.PostalCodeType FROM CHAR(10) NOT NULL;
GO
CREATE TYPE dbo.NationalIDType FROM CHAR(10) NOT NULL;
GO
CREATE TYPE dbo.MoneyRialType FROM DECIMAL(15,0) NOT NULL;
GO
CREATE TYPE dbo.BoxStatusType FROM NVARCHAR(15) NOT NULL;
GO
CREATE TYPE dbo.TrackingCodeType FROM VARCHAR(24) NOT NULL;
GO
-- BoxStatus: آزاد، اجاره‌شده، خراب. Money: nonnegative or positive according to column.
-- 4. Functions
CREATE FUNCTION dbo.fn_Age(@Birth date,@AsOf date) RETURNS int AS
BEGIN RETURN DATEDIFF(year,@Birth,@AsOf)-CASE WHEN DATEADD(year,DATEDIFF(year,@Birth,@AsOf),@Birth)>@AsOf THEN 1 ELSE 0 END; END;
GO
CREATE FUNCTION dbo.fn_RentalBalance(@ContractNo int) RETURNS decimal(38,0) AS
BEGIN RETURN (SELECT Balance FROM dbo.v_RentalBalance WHERE ContractNo=@ContractNo); END;
GO
CREATE FUNCTION dbo.fn_BoxFee(@TariffID int) RETURNS decimal(19,0) AS
BEGIN RETURN (SELECT ROUND(AnnualFee*(1-DiscountPercent/100.0)+Deposit,0) FROM dbo.Tariff WHERE TariffID=@TariffID); END;
GO
CREATE FUNCTION dbo.fn_ValidPostalCode(@Code varchar(30)) RETURNS bit AS
BEGIN RETURN CASE WHEN DATALENGTH(@Code)=10 AND @Code COLLATE Latin1_General_100_BIN2 NOT LIKE '%[^0-9]%' THEN 1 ELSE 0 END; END;
GO
CREATE FUNCTION dbo.fn_FreeBoxCount(@OfficeID int) RETURNS int AS
BEGIN RETURN (SELECT COUNT(*) FROM dbo.POBox WHERE OfficeID=@OfficeID AND Status=N'آزاد'); END;
GO
-- 5. Stored procedures

CREATE PROCEDURE dbo.usp_OfficeStats @OfficeID int=NULL
AS
BEGIN
 SET NOCOUNT ON;
 SELECT * FROM dbo.v_PostOfficeStats WHERE @OfficeID IS NULL OR OfficeID=@OfficeID;
END;
GO

CREATE PROCEDURE dbo.usp_RegionStats 
AS
BEGIN
 SET NOCOUNT ON;
 SELECT * FROM dbo.v_RegionStats WHERE 1=1;
END;
GO

CREATE PROCEDURE dbo.usp_AvailableBoxes @OfficeID int
AS
BEGIN
 SET NOCOUNT ON;
 SELECT * FROM dbo.v_AvailableBoxes WHERE OfficeID=@OfficeID;
END;
GO

CREATE PROCEDURE dbo.usp_ActiveRentals @CustomerID int=NULL
AS
BEGIN
 SET NOCOUNT ON;
 SELECT * FROM dbo.v_ActiveRentals WHERE @CustomerID IS NULL OR CustomerID=@CustomerID;
END;
GO

CREATE PROCEDURE dbo.usp_OverdueRentals 
AS
BEGIN
 SET NOCOUNT ON;
 SELECT * FROM dbo.v_OverdueRentals WHERE 1=1;
END;
GO

CREATE PROCEDURE dbo.usp_RentalBalance @ContractNo int
AS
BEGIN
 SET NOCOUNT ON;
 SELECT * FROM dbo.v_RentalBalance WHERE ContractNo=@ContractNo;
END;
GO

CREATE PROCEDURE dbo.usp_ParcelDetails @ParcelID dbo.TrackingCodeType
AS
BEGIN
 SET NOCOUNT ON;
 SELECT * FROM dbo.v_ParcelDetails WHERE ParcelID=@ParcelID;
END;
GO

CREATE PROCEDURE dbo.usp_LatestTracking @ParcelID dbo.TrackingCodeType
AS
BEGIN
 SET NOCOUNT ON;
 SELECT * FROM dbo.v_LatestTracking WHERE ParcelID=@ParcelID;
END;
GO

CREATE PROCEDURE dbo.usp_OpenComplaints 
AS
BEGIN
 SET NOCOUNT ON;
 SELECT * FROM dbo.v_OpenComplaints WHERE 1=1;
END;
GO

CREATE PROCEDURE dbo.usp_OfficeEmployees @OfficeID int
AS
BEGIN
 SET NOCOUNT ON;
 SELECT * FROM dbo.v_OfficeEmployees WHERE OfficeID=@OfficeID;
END;
GO

CREATE PROCEDURE dbo.usp_OfficeRevenue @OfficeID int
AS
BEGIN
 SET NOCOUNT ON;
 SELECT * FROM dbo.v_OfficeRevenue WHERE OfficeID=@OfficeID;
END;
GO

CREATE PROCEDURE dbo.usp_ExpiringInsurance 
AS
BEGIN
 SET NOCOUNT ON;
 SELECT * FROM dbo.v_ExpiringInsurance WHERE 1=1;
END;
GO

CREATE PROCEDURE dbo.usp_CustomerDetails @CustomerID int
AS
BEGIN
 SET NOCOUNT ON;
 SELECT * FROM dbo.v_CustomerDetails WHERE CustomerID=@CustomerID;
END;
GO

CREATE PROCEDURE dbo.usp_UpdateSalary @EmpID int,@Salary dbo.MoneyRialType
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.Employee SET Salary=@Salary WHERE EmpID=@EmpID;
 IF @@ROWCOUNT=0 THROW 50001,N'رکورد معتبر یافت نشد.',1;
END;
GO

CREATE PROCEDURE dbo.usp_AssignManager @OfficeID int,@EmpID int,@Start date
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.PostOffice SET ManagerID=@EmpID,ManageStartDate=@Start WHERE OfficeID=@OfficeID;
 IF @@ROWCOUNT=0 THROW 50001,N'رکورد معتبر یافت نشد.',1;
END;
GO

CREATE PROCEDURE dbo.usp_RemoveManager @OfficeID int
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.PostOffice SET ManagerID=NULL,ManageStartDate=NULL WHERE OfficeID=@OfficeID;
 IF @@ROWCOUNT=0 THROW 50001,N'رکورد معتبر یافت نشد.',1;
END;
GO

CREATE PROCEDURE dbo.usp_SetSupervisor @EmpID int,@SupervisorID int,@Start date
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.Employee SET SupervisorID=@SupervisorID,SupervisionStartDate=CASE WHEN @SupervisorID IS NULL THEN NULL ELSE @Start END WHERE EmpID=@EmpID;
 IF @@ROWCOUNT=0 THROW 50001,N'رکورد معتبر یافت نشد.',1;
END;
GO

CREATE PROCEDURE dbo.usp_ChangeShift @EmpID int,@Shift nvarchar(5)
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.Clerk SET WorkShift=@Shift WHERE EmpID=@EmpID;
 IF @@ROWCOUNT=0 THROW 50001,N'رکورد معتبر یافت نشد.',1;
END;
GO

CREATE PROCEDURE dbo.usp_AssignVehicle @EmpID int,@PlateNo nvarchar(20),@Start date,@Km int
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.Mailman SET PlateNo=@PlateNo,VehicleAssignDate=@Start,StartKm=@Km WHERE EmpID=@EmpID;
 IF @@ROWCOUNT=0 THROW 50001,N'رکورد معتبر یافت نشد.',1;
END;
GO

CREATE PROCEDURE dbo.usp_UpdateMileage @PlateNo nvarchar(20),@Km int
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.Vehicle SET Mileage=@Km WHERE PlateNo=@PlateNo AND Mileage<=@Km;
 IF @@ROWCOUNT=0 THROW 50001,N'رکورد معتبر یافت نشد.',1;
END;
GO

CREATE PROCEDURE dbo.usp_SetVehicleStatus @PlateNo nvarchar(20),@Status nvarchar(15)
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.Vehicle SET Status=@Status WHERE PlateNo=@PlateNo;
 IF @@ROWCOUNT=0 THROW 50001,N'رکورد معتبر یافت نشد.',1;
END;
GO

CREATE PROCEDURE dbo.usp_ChangeTariff @OfficeID int,@BoxNo int,@TariffID int
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.POBox SET TariffID=@TariffID,TariffApplyDate=CAST(GETDATE() AS date) WHERE OfficeID=@OfficeID AND BoxNo=@BoxNo;
 IF @@ROWCOUNT=0 THROW 50001,N'رکورد معتبر یافت نشد.',1;
END;
GO

CREATE PROCEDURE dbo.usp_SetBoxMaintenance @OfficeID int,@BoxNo int,@Status dbo.BoxStatusType
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.POBox SET Status=@Status WHERE OfficeID=@OfficeID AND BoxNo=@BoxNo AND Status<>N'اجاره‌شده' AND @Status IN(N'آزاد',N'خراب');
 IF @@ROWCOUNT=0 THROW 50001,N'رکورد معتبر یافت نشد.',1;
END;
GO

CREATE PROCEDURE dbo.usp_CancelRental @ContractNo int
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.Rental SET ContractStatus=N'لغوشده' WHERE ContractNo=@ContractNo AND ContractStatus=N'فعال';
 IF @@ROWCOUNT=0 THROW 50001,N'رکورد معتبر یافت نشد.',1;
END;
GO

CREATE PROCEDURE dbo.usp_ExtendRental @ContractNo int,@EndDate date,@NewAmount dbo.MoneyRialType
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.Rental SET EndDate=@EndDate,ContractAmount=@NewAmount WHERE ContractNo=@ContractNo AND ContractStatus=N'فعال' AND EndDate<@EndDate;
 IF @@ROWCOUNT=0 THROW 50001,N'رکورد معتبر یافت نشد.',1;
END;
GO

CREATE PROCEDURE dbo.usp_SetPaymentStatus @TrackingCode varchar(30),@Status nvarchar(10)
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.Payment SET PayStatus=@Status WHERE TrackingCode=@TrackingCode;
 IF @@ROWCOUNT=0 THROW 50001,N'رکورد معتبر یافت نشد.',1;
END;
GO

CREATE PROCEDURE dbo.usp_DispatchParcel @ParcelID dbo.TrackingCodeType
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.Parcel SET Status=N'در حال ارسال' WHERE ParcelID=@ParcelID AND Status=N'ثبت‌شده';
 IF @@ROWCOUNT=0 THROW 50001,N'رکورد معتبر یافت نشد.',1;
END;
GO

CREATE PROCEDURE dbo.usp_DeliverParcel @ParcelID dbo.TrackingCodeType,@MailmanID int,@OfficeID int,@BoxNo int,@ReceivedBy nvarchar(100)
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.Parcel SET Status=N'تحویل‌شده',MailmanID=@MailmanID,OfficeID=@OfficeID,BoxNo=@BoxNo,ReceivedBy=@ReceivedBy,DeliveryTime=SYSDATETIME(),DeliveryStatus=N'موفق' WHERE ParcelID=@ParcelID AND Status=N'در حال ارسال';
 IF @@ROWCOUNT=0 THROW 50001,N'رکورد معتبر یافت نشد.',1;
END;
GO

CREATE PROCEDURE dbo.usp_ReturnParcel @ParcelID dbo.TrackingCodeType
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.Parcel SET Status=N'برگشتی' WHERE ParcelID=@ParcelID AND Status=N'در حال ارسال';
 IF @@ROWCOUNT=0 THROW 50001,N'رکورد معتبر یافت نشد.',1;
END;
GO

CREATE PROCEDURE dbo.usp_ReviewComplaint @ComplaintID int
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.Complaint SET FollowUpStatus=N'در حال بررسی' WHERE ComplaintID=@ComplaintID AND FollowUpStatus=N'باز';
 IF @@ROWCOUNT=0 THROW 50001,N'رکورد معتبر یافت نشد.',1;
END;
GO

CREATE PROCEDURE dbo.usp_CloseComplaint @ComplaintID int,@Response nvarchar(max)
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.Complaint SET FollowUpStatus=N'بسته',Response=@Response,ResponseDate=SYSDATETIME() WHERE ComplaintID=@ComplaintID AND FollowUpStatus<>N'بسته';
 IF @@ROWCOUNT=0 THROW 50001,N'رکورد معتبر یافت نشد.',1;
END;
GO

CREATE PROCEDURE dbo.usp_IssueKey @OfficeID int,@BoxNo int,@KeyNo tinyint
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.BoxKey SET Status=N'نزد مشتری',IssueDate=CAST(GETDATE() AS date),ReturnDate=NULL WHERE OfficeID=@OfficeID AND BoxNo=@BoxNo AND KeyNo=@KeyNo AND Status=N'نزد اداره';
 IF @@ROWCOUNT=0 THROW 50001,N'رکورد معتبر یافت نشد.',1;
END;
GO

CREATE PROCEDURE dbo.usp_ReturnKey @OfficeID int,@BoxNo int,@KeyNo tinyint
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.BoxKey SET Status=N'نزد اداره',ReturnDate=CAST(GETDATE() AS date) WHERE OfficeID=@OfficeID AND BoxNo=@BoxNo AND KeyNo=@KeyNo AND Status=N'نزد مشتری';
 IF @@ROWCOUNT=0 THROW 50001,N'رکورد معتبر یافت نشد.',1;
END;
GO

CREATE PROCEDURE dbo.usp_ExpireRentals 
AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.Rental SET ContractStatus=N'پایان‌یافته' WHERE ContractStatus=N'فعال' AND EndDate<CAST(GETDATE() AS date); SELECT @@ROWCOUNT AS UpdatedCount;
END;
GO

CREATE PROCEDURE dbo.usp_CreateRental @CustomerID int,@OfficeID int,@BoxNo int,@StartDate date,@EndDate date,@Amount dbo.MoneyRialType,@ClerkID int
AS
BEGIN
 SET NOCOUNT ON;
 INSERT dbo.Rental(CustomerID,OfficeID,BoxNo,StartDate,EndDate,ContractAmount,ClerkID) VALUES(@CustomerID,@OfficeID,@BoxNo,@StartDate,@EndDate,@Amount,@ClerkID); SELECT CAST(SCOPE_IDENTITY() AS int) AS ContractNo;
END;
GO

CREATE PROCEDURE dbo.usp_RegisterPayment @TrackingCode varchar(30),@ContractNo int,@Amount dbo.MoneyRialType,@Method nvarchar(10),@Bank nvarchar(50)=NULL,@TransactionNo varchar(30)=NULL
AS
BEGIN
 SET NOCOUNT ON;
 INSERT dbo.Payment(TrackingCode,ContractNo,Amount,Method,Bank,TransactionNo) VALUES(@TrackingCode,@ContractNo,@Amount,@Method,@Bank,@TransactionNo);
END;
GO

-- 6. Triggers. All checks operate on sets, not scalar inserted/deleted values.
-- One active contract per box (including future reservations).
CREATE UNIQUE INDEX UX_Rental_ActiveBox ON dbo.Rental(OfficeID,BoxNo) WHERE ContractStatus=N'فعال';
GO
CREATE TRIGGER dbo.tr_Rental_Validate ON dbo.Rental AFTER INSERT,UPDATE,DELETE AS
BEGIN
 SET NOCOUNT ON;
 IF EXISTS(SELECT 1 FROM inserted i JOIN dbo.Employee e ON e.EmpID=i.ClerkID WHERE e.OfficeID<>i.OfficeID)
 THROW 50101,N'کارمند باید متعلق به همان اداره باشد.',1;
 IF EXISTS(SELECT 1 FROM inserted i JOIN dbo.POBox b WITH(UPDLOCK,HOLDLOCK) ON b.OfficeID=i.OfficeID AND b.BoxNo=i.BoxNo WHERE i.ContractStatus=N'فعال' AND b.Status=N'خراب')
 THROW 50102,N'صندوق خراب قابل اجاره نیست.',1;
 IF EXISTS(SELECT 1 FROM inserted i JOIN dbo.Rental r WITH(UPDLOCK,HOLDLOCK) ON r.OfficeID=i.OfficeID AND r.BoxNo=i.BoxNo AND r.ContractNo<>i.ContractNo WHERE i.ContractStatus<>N'لغوشده' AND r.ContractStatus<>N'لغوشده' AND i.StartDate<r.EndDate AND r.StartDate<i.EndDate)
 THROW 50103,N'بازه قراردادها همپوشانی دارد.',1;
 IF EXISTS(SELECT 1 FROM inserted i JOIN dbo.Payment p WITH(UPDLOCK,HOLDLOCK) ON p.ContractNo=i.ContractNo AND p.PayStatus=N'موفق' GROUP BY i.ContractNo,i.ContractAmount HAVING SUM(p.Amount)>i.ContractAmount)
 THROW 50104,N'مبلغ قرارداد کمتر از پرداخت است.',1;
 UPDATE b SET Status=CASE WHEN EXISTS(SELECT 1 FROM dbo.Rental r WHERE r.OfficeID=b.OfficeID AND r.BoxNo=b.BoxNo AND r.ContractStatus=N'فعال') THEN N'اجاره‌شده' ELSE N'آزاد' END
 FROM dbo.POBox b JOIN (SELECT OfficeID,BoxNo FROM inserted UNION SELECT OfficeID,BoxNo FROM deleted) x ON x.OfficeID=b.OfficeID AND x.BoxNo=b.BoxNo WHERE b.Status<>N'خراب';
END;
GO
CREATE TRIGGER dbo.tr_POBox_Validate ON dbo.POBox AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON;
 IF EXISTS(SELECT 1 FROM inserted i WHERE (i.Status=N'اجاره‌شده' AND NOT EXISTS(SELECT 1 FROM dbo.Rental r WHERE r.OfficeID=i.OfficeID AND r.BoxNo=i.BoxNo AND r.ContractStatus=N'فعال')) OR (i.Status<>N'اجاره‌شده' AND EXISTS(SELECT 1 FROM dbo.Rental r WHERE r.OfficeID=i.OfficeID AND r.BoxNo=i.BoxNo AND r.ContractStatus=N'فعال')))
 THROW 50105,N'وضعیت صندوق با قرارداد فعال سازگار نیست.',1;
 IF EXISTS(SELECT 1 FROM dbo.PostOffice o WITH(UPDLOCK,HOLDLOCK) JOIN (SELECT DISTINCT OfficeID FROM inserted) i ON i.OfficeID=o.OfficeID WHERE (SELECT COUNT(*) FROM dbo.POBox b WHERE b.OfficeID=o.OfficeID)>o.BoxCapacity)
 THROW 50106,N'ظرفیت اداره تکمیل است.',1;
END;
GO
CREATE TRIGGER dbo.tr_Office_Validate ON dbo.PostOffice AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON;
 IF EXISTS(SELECT 1 FROM inserted i JOIN dbo.Employee e ON e.EmpID=i.ManagerID WHERE e.OfficeID<>i.OfficeID) THROW 50107,N'مدیر متعلق به اداره نیست.',1;
 IF EXISTS(SELECT 1 FROM inserted i WHERE i.BoxCapacity<(SELECT COUNT(*) FROM dbo.POBox b WHERE b.OfficeID=i.OfficeID)) THROW 50108,N'ظرفیت کمتر از تعداد صندوق است.',1;
END;
GO
CREATE TRIGGER dbo.tr_Payment_Validate ON dbo.Payment AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON;
 IF EXISTS(SELECT 1 FROM dbo.Rental r WITH(UPDLOCK,HOLDLOCK) JOIN (SELECT DISTINCT ContractNo FROM inserted) i ON i.ContractNo=r.ContractNo WHERE (SELECT SUM(p.Amount) FROM dbo.Payment p WITH(UPDLOCK,HOLDLOCK) WHERE p.ContractNo=r.ContractNo AND p.PayStatus=N'موفق')>r.ContractAmount)
 THROW 50109,N'پرداخت بیش از مبلغ قرارداد است.',1;
END;
GO
CREATE TRIGGER dbo.tr_Individual_Type ON dbo.IndividualCustomer AFTER INSERT,UPDATE AS
BEGIN
 IF EXISTS(SELECT 1 FROM inserted i JOIN dbo.Customer c ON c.CustomerID=i.CustomerID WHERE c.CustomerType<>N'حقیقی') THROW 50110,N'نوع مشتری نامعتبر است.',1;
END;
GO
CREATE TRIGGER dbo.tr_Organization_Type ON dbo.OrganizationCustomer AFTER INSERT,UPDATE AS
BEGIN
 IF EXISTS(SELECT 1 FROM inserted i JOIN dbo.Customer c ON c.CustomerID=i.CustomerID WHERE c.CustomerType<>N'حقوقی') THROW 50111,N'نوع مشتری نامعتبر است.',1;
END;
GO
CREATE TRIGGER dbo.tr_Customer_Type ON dbo.Customer AFTER UPDATE AS
BEGIN
 IF EXISTS(SELECT 1 FROM inserted i WHERE (i.CustomerType<>N'حقیقی' AND EXISTS(SELECT 1 FROM dbo.IndividualCustomer c WHERE c.CustomerID=i.CustomerID)) OR (i.CustomerType<>N'حقوقی' AND EXISTS(SELECT 1 FROM dbo.OrganizationCustomer c WHERE c.CustomerID=i.CustomerID))) THROW 50112,N'تغییر نوع مشتری مجاز نیست.',1;
END;
GO
CREATE TRIGGER dbo.tr_Employee_Validate ON dbo.Employee AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON;
 IF EXISTS(SELECT 1 FROM inserted i JOIN dbo.PostOffice o ON o.ManagerID=i.EmpID WHERE o.OfficeID<>i.OfficeID) THROW 50113,N'ابتدا مدیریت اداره را واگذار کنید.',1;
 DECLARE @Cycle bit=0;
 ;WITH chain AS (SELECT EmpID AS RootID,SupervisorID FROM inserted WHERE SupervisorID IS NOT NULL UNION ALL SELECT c.RootID,e.SupervisorID FROM chain c JOIN dbo.Employee e ON e.EmpID=c.SupervisorID WHERE c.SupervisorID<>c.RootID AND e.SupervisorID IS NOT NULL)
 SELECT @Cycle=1 FROM chain WHERE RootID=SupervisorID OPTION(MAXRECURSION 32767);
 IF @Cycle=1 THROW 50114,N'چرخه سرپرستی مجاز نیست.',1;
END;
GO
CREATE TRIGGER dbo.tr_Parcel_Validate ON dbo.Parcel AFTER INSERT,UPDATE AS
BEGIN
 IF EXISTS(SELECT 1 FROM inserted i WHERE i.Status=N'تحویل‌شده' AND (i.DeliveryTime IS NULL OR i.DeliveryStatus IS NULL OR i.DeliveryStatus<>N'موفق' OR NULLIF(LTRIM(RTRIM(i.ReceivedBy)),N'') IS NULL)) THROW 50115,N'اطلاعات تحویل ناقص است.',1;
END;
GO
CREATE TRIGGER dbo.tr_Complaint_Validate ON dbo.Complaint AFTER INSERT,UPDATE AS
BEGIN
 IF EXISTS(SELECT 1 FROM inserted WHERE FollowUpStatus=N'بسته' AND (ResponseDate IS NULL OR NULLIF(LTRIM(RTRIM(Response)),N'') IS NULL)) THROW 50116,N'پاسخ شکایت الزامی است.',1;
END;
GO
-- 7. Sample INSERT / DELETE (opt-in, rolled back; no production data removed)
IF 1=0
BEGIN
 BEGIN TRY
 BEGIN TRAN;
 INSERT dbo.Province(ProvinceName,AreaCode) VALUES(N'استان آزمایشی','9999');
 INSERT dbo.Region(RegionName,ProvinceName) VALUES(N'منطقه آزمایشی',N'استان آزمایشی');
 DECLARE @RegionID int=CAST(SCOPE_IDENTITY() AS int);
 INSERT dbo.PostalAddress(PostalCode,City,Street) VALUES('9999999999',N'شهر آزمایشی',N'خیابان آزمایشی');
 INSERT dbo.PostOffice(OfficeName,PostalCode,RegionID,BoxCapacity) VALUES(N'اداره آزمایشی','9999999999',@RegionID,10);
 DECLARE @OfficeID int=CAST(SCOPE_IDENTITY() AS int);
 INSERT dbo.PostOffice_Phone(OfficeID,Phone) VALUES(@OfficeID,'07100000000');
 DELETE dbo.PostOffice_Phone WHERE OfficeID=@OfficeID;
 DELETE dbo.PostOffice WHERE OfficeID=@OfficeID;
 DELETE dbo.Region WHERE RegionID=@RegionID;
 DELETE dbo.PostalAddress WHERE PostalCode='9999999999';
 ROLLBACK;
 END TRY
 BEGIN CATCH
 IF XACT_STATE()<>0 ROLLBACK;
 THROW;
 END CATCH;
END;
GO
/* 8. UI/UX proposal (not an executable UI)
RTL Persian interface; currency Rial; Gregorian database dates with optional Persian display.
Dashboard: v_PostOfficeStats, v_OfficeRevenue, v_OverdueRentals.
Boxes: v_AvailableBoxes; maintenance and tariff forms call corresponding procedures.
Rentals: customer/office/box/clerk selectors, start/end dates, fee; usp_CreateRental.
Payments: usp_RegisterPayment; display v_RentalBalance; never display full bank secrets.
Tracking: ParcelID search; v_ParcelDetails and v_LatestTracking; delivery form.
Complaints: v_OpenComplaints; review and response forms.
Employees: v_OfficeEmployees; manager-only salary and assignment forms.
Roles proposed: administrator, manager, clerk, mailman, customer; implement authorization
in application and SQL permissions before deployment. Do not grant public table access.
Use parameterized calls, validation messages, confirmation for cancellation,
keyboard navigation, accessible contrast and audit logging in the application.
Limitations: customer subtype completeness requires an atomic application workflow;
parcel tracking events are not automatically generated; add event recording workflow.
No original UI was supplied. No live SQL Server execution was performed.
*/
