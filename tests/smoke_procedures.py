"""Run every stored procedure added in sql/05_procedures.sql against the sample data.

Each call runs inside a transaction that is always rolled back, so the database is left as it was.
A case either expects success (rows come back without error) or an expected error number
(a business rule must reject it). Usage:  .venv/bin/python tests/smoke_procedures.py
"""
import os
import sys
from pathlib import Path

import pyodbc
from dotenv import load_dotenv

load_dotenv(Path(__file__).resolve().parent.parent / ".env", override=True)

# (sql, expected): None = must succeed; a number = must fail with that error number; 0 = must fail (any error).
CASES = [
    # INSERT
    ("EXEC dbo.usp_AddCustomerPhone @CustomerID=1, @Phone='09120000099'", None),
    ("EXEC dbo.usp_AddCustomerPhone @CustomerID=999, @Phone='09120000099'", 50500),
    ("EXEC dbo.usp_RegisterComplaint @CustomerID=1, @Subject=N'تاخیر', @Text=N'متن آزمایشی', @Channel=N'تلفنی', @ParcelID='IRSAMPLE000006'", None),
    ("EXEC dbo.usp_HireEmployee @FirstName=N'سارا', @LastName=N'آزمون', @NationalID='0012345679', @Salary=150000000, @OfficeID=2, @Role=N'متصدی', @CounterNo=9", None),
    ("EXEC dbo.usp_HireEmployee @FirstName=N'سارا', @LastName=N'آزمون', @NationalID='0012345679', @Salary=150000000, @OfficeID=2, @Role=N'متصدی'", 50503),
    ("EXEC dbo.usp_AddPOBoxes @OfficeID=1, @Rows=2, @Columns=3, @TariffID=1", None),
    ("EXEC dbo.usp_AddPOBoxes @OfficeID=3, @Rows=5, @Columns=5, @TariffID=1", 50507),
    ("EXEC dbo.usp_CreateTariff @Title=N'تعرفه آزمایشی', @BoxSize=N'کوچک', @AnnualFee=5000000", None),
    ("EXEC dbo.usp_RegisterVehicle @PlateNo=N'99ب999-99', @Model=N'مدل ناموجود'", 50508),
    # DELETE
    ("EXEC dbo.usp_DeleteCustomer @CustomerID=1", 50511),
    ("EXEC dbo.usp_DeleteParcel @ParcelID='IRSAMPLE000003'", None),
    ("EXEC dbo.usp_DeleteParcel @ParcelID='IRSAMPLE000001'", 50410),
    ("EXEC dbo.usp_RemoveCustomerPhone @CustomerID=1, @Phone='00000000000'", 50514),
    ("EXEC dbo.usp_DeleteUnusedTariff @TariffID=1", 50515),
    ("EXEC dbo.usp_PurgeAuditLog @OlderThanDays=365", None),
    ("EXEC dbo.usp_PurgeAuditLog @OlderThanDays=10", 50517),
    # UPDATE
    ("EXEC dbo.usp_UpdateCustomerContact @CustomerID=2, @Email='leila.test@example.com'", None),
    ("EXEC dbo.usp_UpdateCustomerContact @CustomerID=2, @Email='not-an-email'", 513),
    ("EXEC dbo.usp_ReportLostKey @OfficeID=1, @BoxNo=1, @KeyNo=1", None),
    ("EXEC dbo.usp_ReportLostKey @OfficeID=1, @BoxNo=3, @KeyNo=1", 50521),
    ("EXEC dbo.usp_TransferEmployee @EmpID=3, @NewOfficeID=2", None),
    ("EXEC dbo.usp_TransferEmployee @EmpID=2, @NewOfficeID=2", 50526),
    ("EXEC dbo.usp_EscalateComplaints @OpenDays=0", None),
    ("EXEC dbo.usp_RecalculateBoxStatuses", None),
    # TRANSACTIONS
    ("EXEC dbo.usp_OpenBoxRental @CustomerID=6, @OfficeID=1, @BoxNo=3, @ClerkID=2, @Months=12, @FirstPayment=1000000", None),
    ("EXEC dbo.usp_OpenBoxRental @CustomerID=6, @OfficeID=1, @BoxNo=1, @ClerkID=2", 50538),  # box already rented
    ("EXEC dbo.usp_RenewRental @ContractNo=1004", 50533),
    ("EXEC dbo.usp_MoveRentalToBox @ContractNo=1000, @NewBoxNo=3", None),
    ("EXEC dbo.usp_CancelRentalWithSettlement @ContractNo=1001", None),
    ("EXEC dbo.usp_CancelRentalWithSettlement @ContractNo=1004", 50537),
    ("EXEC dbo.usp_ProcessDelivery @ParcelID='IRSAMPLE000002', @MailmanID=3, @BoxNo=1, @ReceivedBy=N'نیما شریفی', @Note=N'تحویل آزمایشی'", None),
    ("EXEC dbo.usp_ProcessDelivery @ParcelID='IRSAMPLE000005', @MailmanID=3, @BoxNo=1, @ReceivedBy=N'x'", 50541),
    ("EXEC dbo.usp_ProcessDelivery @ParcelID='IRSAMPLE000002', @MailmanID=3, @BoxNo=4, @ReceivedBy=N'x'", 50543),
    ("EXEC dbo.usp_DailyClosing", None),
    ("EXEC dbo.usp_BulkDispatchParcels @ParcelIDs=N'IRSAMPLE000003, IRSAMPLE000006, IRSAMPLE000001, NOPE'", None),
    ("EXEC dbo.usp_BulkDispatchParcels @ParcelIDs=N' , '", 50545),
    ("EXEC dbo.usp_ValidateParcelTransition @ParcelID='IRSAMPLE000001', @NewStatus=N'ثبت‌شده'", None),
    # CALCULATIONS
    ("EXEC dbo.usp_CalculateParcelCost @Weight=2.75, @ServiceType=N'پیشتاز', @Priority=N'فوری', @DeclaredValue=4500000", None),
    ("EXEC dbo.usp_CalculateParcelCost @Weight=0, @ServiceType=N'عادی'", 50550),
    ("EXEC dbo.usp_ParcelCostBreakdown @ParcelID='IRSAMPLE000002'", None),
    ("EXEC dbo.usp_PaymentInstallmentPlan @ContractNo=1000, @Installments=4", None),
    ("EXEC dbo.usp_CustomerBalanceStatement @CustomerID=1", None),
    ("EXEC dbo.usp_GetParcelNextActions @ParcelID='IRSAMPLE000003'", None),
    # SEARCH
    ("EXEC dbo.usp_TrackParcelFull @ParcelID='IRSAMPLE000001'", None),
    ("EXEC dbo.usp_TrackParcelFull @ParcelID='NOPE'", 50560),
    ("EXEC dbo.usp_SearchCustomers @Name=N'ی', @PageSize=3", None),
    ("EXEC dbo.usp_SearchRentals @OnlyUnpaid=1", None),
    ("EXEC dbo.usp_AuditTrail @TableName='Rental', @RecordKey='1000'", None),
    # REPORTS
    ("DECLARE @f DATE = DATEADD(YEAR,-1,GETDATE()), @t DATE = GETDATE(); EXEC dbo.usp_OfficeRevenueByDateRange @FromDate=@f, @ToDate=@t", None),
    ("EXEC dbo.usp_OfficeRevenueByDateRange @FromDate='2026-12-01', @ToDate='2026-01-01'", 50570),
    ("EXEC dbo.usp_EmployeePerformance", None),
    ("EXEC dbo.usp_DelayedParcels", None),
    ("EXEC dbo.usp_AverageDeliveryTime @GroupBy=N'mailman'", None),
    ("EXEC dbo.usp_AverageDeliveryTime @GroupBy=N'x'", 50571),
    ("EXEC dbo.usp_ParcelVolumeReport @Period=N'day'", None),
    ("EXEC dbo.usp_FrequentCustomers", None),
    ("EXEC dbo.usp_RankOffices", None),
    ("EXEC dbo.usp_PaymentStatistics", None),
    ("EXEC dbo.usp_UnpaidRentals", None),
    ("EXEC dbo.usp_CompareOffices @OfficeA=1, @OfficeB=2", None),
    ("EXEC dbo.usp_ParcelTrend", None),
    ("EXEC dbo.usp_DeliverySuccessRate", None),
    ("EXEC dbo.usp_CustomerActivityReport @CustomerID=1", None),
    ("EXEC dbo.usp_ParcelStatusDistribution", None),
    ("EXEC dbo.usp_FinancialSummary", None),
    ("EXEC dbo.usp_DashboardStats", None),
    ("EXEC dbo.usp_ComplaintStatistics", None),
    ("EXEC dbo.usp_RentalRenewalCandidates @Days=365", None),
    ("EXEC dbo.usp_MailmanWorkload", None),
    ("EXEC dbo.usp_FleetStatusReport", None),
    ("EXEC dbo.usp_TariffComparison", None),
    ("EXEC dbo.usp_CustomerSegmentation", None),
    ("EXEC dbo.usp_OfficeCapacityReport", None),
    ("EXEC dbo.usp_RegionPerformance", None),
    ("EXEC dbo.usp_MonthlyRevenuePivot", None),
    ("EXEC dbo.usp_SalaryStatistics", None),
    ("EXEC dbo.usp_SupervisorSpanOfControl", None),
    ("EXEC dbo.usp_ParcelWeightDistribution", None),
    ("EXEC dbo.usp_TopRoutes", None),
    ("EXEC dbo.usp_ParcelSLACompliance", None),
    ("EXEC dbo.usp_KeyInventory", None),
    ("EXEC dbo.usp_OfficeDailyReport @OfficeID=1", None),
    ("EXEC dbo.usp_DataQualityCheck", None),
    ("EXEC dbo.usp_DatabaseObjectInventory", None),
]


def error_number(exc):
    import re
    nums = [int(n) for n in re.findall(r"\((\d{3,5})\)", str(exc))]
    return nums[0] if nums else None


def run(cur, sql):
    cur.execute("SET XACT_ABORT OFF; BEGIN TRAN;")
    try:
        cur.execute(sql)
        sets = []
        while True:
            if cur.description:
                sets.append(len(cur.fetchall()))
            if not cur.nextset():
                break
        return sets, None
    except pyodbc.Error as exc:
        return None, exc
    finally:
        cur.execute("IF @@TRANCOUNT > 0 ROLLBACK;")


def main():
    conn = pyodbc.connect(os.environ["DB_CONNECTION"], autocommit=True, timeout=15)
    cur = conn.cursor()
    cur.execute("USE PostOfficeDB")
    failed = 0
    for sql, expected in CASES:
        sets, exc = run(cur, sql)
        label = sql.split("EXEC ")[-1][:95]
        if exc is None and expected is None:
            print(f"  ok    {label}  -> result sets {sets}")
        elif exc is not None and expected is not None and (expected == 0 or error_number(exc) == expected):
            print(f"  ok    {label}  -> rejected ({error_number(exc)})")
        else:
            failed += 1
            got = f"error {error_number(exc)}: {str(exc)[:220]}" if exc else f"success {sets}"
            print(f"  FAIL  {label}\n        expected {'success' if expected is None else expected}, got {got}")
    print(f"\n{len(CASES)} cases, {len(CASES) - failed} passed, {failed} failed")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
