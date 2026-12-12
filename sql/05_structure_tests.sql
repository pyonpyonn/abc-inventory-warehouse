USE [ABCInventoryDW];
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF DB_NAME() <> N'ABCInventoryDW'
    THROW 50005, 'Select ABCInventoryDW before running these tests.', 1;

IF @@TRANCOUNT <> 0
    THROW 50006, 'Run the tests in a new query window with no open transaction.', 1;

DECLARE @Tests table (
    TestNo int PRIMARY KEY,
    TestName varchar(60),
    ExpectedError int,
    ExpectedConstraint sysname,
    Probe nvarchar(max)
);

INSERT @Tests (TestNo, TestName, ExpectedError, ExpectedConstraint, Probe)
VALUES
    (1, 'Duplicate purchase order line', 2627, N'PK_FactPurchaseOrderSent',
     N'INSERT dbo.FactPurchaseOrderSent
         (PurchaseOrderNo, OrderLineNo, SentDate, ProductKey, SupplierKey, QuantityOrdered, UnitCost)
       VALUES (''ABC-TEST'', 1, ''19000101'', -10, -10, 10, 1.00);'),
    (2, 'Purchase order references an unknown product', 547, N'FK_FactPurchaseOrderSent_Product',
     N'INSERT dbo.FactPurchaseOrderSent
         (PurchaseOrderNo, OrderLineNo, SentDate, ProductKey, SupplierKey, QuantityOrdered, UnitCost)
       VALUES (''ABC-TEST'', 2, ''19000101'', -11, -10, 10, 1.00);'),
    (3, 'Received quantity exceeds ordered quantity', 547, N'CK_FactPurchaseOrderReceived_NoOverReceipt',
     N'INSERT dbo.FactPurchaseOrderReceived
         (PurchaseOrderNo, OrderLineNo, ReceivedDate, SentDate, ProductKey, SupplierKey, LocationKey,
          QuantityOrdered, QuantityReceived)
       VALUES (''ABC-TEST'', 1, ''19000102'', ''19000101'', -10, -10, -10, 10, 11);'),
    (4, 'Receipt date is before the order sent date', 547, N'CK_FactPurchaseOrderReceived_DateOrder',
     N'INSERT dbo.FactPurchaseOrderReceived
         (PurchaseOrderNo, OrderLineNo, ReceivedDate, SentDate, ProductKey, SupplierKey, LocationKey,
          QuantityOrdered, QuantityReceived)
       VALUES (''ABC-TEST'', 1, ''19000101'', ''19000102'', -10, -10, -10, 10, 5);');

DECLARE @Results table (
    TestNo int PRIMARY KEY,
    TestName varchar(60),
    ExpectedError int,
    ActualError int NULL,
    ExpectedConstraint sysname,
    Result varchar(4),
    ErrorDetail nvarchar(4000)
);

DECLARE @TestNo int = 1,
        @TestName varchar(60),
        @ExpectedError int,
        @ExpectedConstraint sysname,
        @Probe nvarchar(max),
        @ActualError int,
        @ErrorDetail nvarchar(4000);

WHILE @TestNo <= (SELECT COUNT(*) FROM @Tests)
BEGIN
    SELECT @TestName = TestName, @ExpectedError = ExpectedError,
           @ExpectedConstraint = ExpectedConstraint, @Probe = Probe
    FROM @Tests
    WHERE TestNo = @TestNo;

    SET @ActualError = NULL;
    SET @ErrorDetail = N'Unexpectedly accepted the invalid row.';

    BEGIN TRY
        BEGIN TRANSACTION;

        -- Create only the valid reference rows that the constraint tests need.
        INSERT dbo.DimDate
            (CalendarDate, DayOfWeek, DayName, WeekStart, WeekNumber, MonthStart,
             MonthNumber, MonthName, Quarter, Year, IsWeekend)
        VALUES
            ('19000101', 1, 'Monday',  '19000101', 1, '19000101', 1, 'January', 1, 1900, 0),
            ('19000102', 2, 'Tuesday', '19000101', 1, '19000101', 1, 'January', 1, 1900, 0);

        SET IDENTITY_INSERT dbo.DimProduct ON;
        INSERT dbo.DimProduct
            (ProductKey, ProductSKU, ProductName, ProductType, Brand, CostPrice, RetailPrice,
             MinimumStockLevel, DateCreated, DateDiscontinued, IsActive)
        VALUES (-10, 'ABC-TEST-P', N'Test product', N'Test type', N'Test brand',
                1.00, 2.00, 1, '19000101', NULL, 1);
        SET IDENTITY_INSERT dbo.DimProduct OFF;

        SET IDENTITY_INSERT dbo.DimSupplier ON;
        INSERT dbo.DimSupplier
            (SupplierKey, SupplierID, SupplierName, ContactName, Phone, Email,
             AddressLine1, City, PostCode, Country)
        VALUES (-10, 'ABC-TEST-S', N'Test supplier', N'Test contact', 'Test',
                'test@example.invalid', N'Test address', N'Test city', 'TEST', N'Test country');
        SET IDENTITY_INSERT dbo.DimSupplier OFF;

        INSERT dbo.DimLocation (LocationKey, LocationCode, LocationName)
        VALUES (-10, 'ABC-TEST-L', N'Test location');

        INSERT dbo.FactPurchaseOrderSent
            (PurchaseOrderNo, OrderLineNo, SentDate, ProductKey, SupplierKey, QuantityOrdered, UnitCost)
        VALUES ('ABC-TEST', 1, '19000101', -10, -10, 10, 1.00);

        BEGIN TRY
            EXEC sys.sp_executesql @Probe;
        END TRY
        BEGIN CATCH
            SELECT @ActualError = ERROR_NUMBER(), @ErrorDetail = ERROR_MESSAGE();
        END CATCH;

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        SET IDENTITY_INSERT dbo.DimProduct OFF;
        SET IDENTITY_INSERT dbo.DimSupplier OFF;
        THROW;
    END CATCH;

    INSERT @Results
        (TestNo, TestName, ExpectedError, ActualError, ExpectedConstraint, Result, ErrorDetail)
    VALUES
        (@TestNo, @TestName, @ExpectedError, @ActualError, @ExpectedConstraint,
         CASE WHEN @ActualError = @ExpectedError AND CHARINDEX(@ExpectedConstraint, @ErrorDetail) > 0
              THEN 'PASS' ELSE 'FAIL' END,
         @ErrorDetail);

    SET @TestNo += 1;
END;

SELECT TestNo, TestName, Result, ExpectedError, ActualError, ExpectedConstraint, ErrorDetail
FROM @Results
ORDER BY TestNo;

IF EXISTS (SELECT 1 FROM @Results WHERE Result = 'FAIL')
    THROW 50007, 'One or more warehouse constraint tests failed. See the Results grid.', 1;
