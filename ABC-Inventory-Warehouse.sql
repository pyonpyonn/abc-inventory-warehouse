/*
ABC Consumer Electronics Outlet Ltd | Inventory data warehouse
Run the whole script in SSMS, or select individual sections to capture results.
Setup creates missing tables. The sample load runs only when all seven tables are empty.
Use this script with the ABCInventoryDW demonstration database.
Sections 4 through 6 use fictional data. The Vend sample was not supplied.
Demo report date: 1 December 2026. Weeks run Monday through Sunday.
*/

-- 1. Create and select the database.
USE master;
GO
IF DB_ID(N'ABCInventoryDW') IS NULL
    CREATE DATABASE ABCInventoryDW;
GO
USE ABCInventoryDW;
GO
SELECT DB_NAME() AS CurrentDatabase;
GO

-- 2. Create the dimensions.
SET XACT_ABORT ON;
BEGIN TRANSACTION;

IF OBJECT_ID(N'dbo.DimDate', N'U') IS NULL
    EXEC sys.sp_executesql N'CREATE TABLE dbo.DimDate (
    CalendarDate date NOT NULL CONSTRAINT PK_DimDate PRIMARY KEY,
    WeekStart date NOT NULL,
    MonthStart date NOT NULL
);';

IF OBJECT_ID(N'dbo.DimProduct', N'U') IS NULL
    EXEC sys.sp_executesql N'CREATE TABLE dbo.DimProduct (
    ProductKey int NOT NULL CONSTRAINT PK_DimProduct PRIMARY KEY,
    SKU varchar(50) NOT NULL CONSTRAINT UQ_DimProduct_SKU UNIQUE,
    ProductName nvarchar(150) NOT NULL,
    Brand nvarchar(100) NOT NULL,
    ProductType nvarchar(100) NOT NULL
);';

IF OBJECT_ID(N'dbo.DimSupplier', N'U') IS NULL
    EXEC sys.sp_executesql N'CREATE TABLE dbo.DimSupplier (
    SupplierKey int NOT NULL CONSTRAINT PK_DimSupplier PRIMARY KEY,
    SupplierCode varchar(50) NOT NULL CONSTRAINT UQ_DimSupplier_Code UNIQUE,
    SupplierName nvarchar(150) NOT NULL
);';

IF OBJECT_ID(N'dbo.DimLocation', N'U') IS NULL
    EXEC sys.sp_executesql N'CREATE TABLE dbo.DimLocation (
    LocationKey int NOT NULL CONSTRAINT PK_DimLocation PRIMARY KEY,
    LocationCode varchar(50) NOT NULL CONSTRAINT UQ_DimLocation_Code UNIQUE,
    LocationName nvarchar(150) NOT NULL
);';

COMMIT;
GO

-- 3. Create the facts and define the grain with primary keys.
SET XACT_ABORT ON;
BEGIN TRANSACTION;

-- One row per line on a purchase order sent to a supplier.
IF OBJECT_ID(N'dbo.FactPurchaseOrderSent', N'U') IS NULL
    EXEC sys.sp_executesql N'CREATE TABLE dbo.FactPurchaseOrderSent (
    PurchaseOrderNo varchar(50) NOT NULL,
    OrderLineNo int NOT NULL,
    SentDate date NOT NULL,
    ProductKey int NOT NULL,
    SupplierKey int NOT NULL,
    QuantityOrdered int NOT NULL,
    CONSTRAINT PK_FactPurchaseOrderSent PRIMARY KEY (PurchaseOrderNo, OrderLineNo),
    CONSTRAINT FK_Sent_Date FOREIGN KEY (SentDate) REFERENCES dbo.DimDate (CalendarDate),
    CONSTRAINT FK_Sent_Product FOREIGN KEY (ProductKey) REFERENCES dbo.DimProduct (ProductKey),
    CONSTRAINT FK_Sent_Supplier FOREIGN KEY (SupplierKey) REFERENCES dbo.DimSupplier (SupplierKey),
    CONSTRAINT CK_Sent_Quantity CHECK (QuantityOrdered > 0)
);';

-- One row per line on a particular delivery to a stock location.
-- Order number and line number link back to the ordered quantity for reconciliation.
IF OBJECT_ID(N'dbo.FactPurchaseOrderReceived', N'U') IS NULL
    EXEC sys.sp_executesql N'CREATE TABLE dbo.FactPurchaseOrderReceived (
    ReceiptNo varchar(50) NOT NULL,
    ReceiptLineNo int NOT NULL,
    PurchaseOrderNo varchar(50) NOT NULL,
    OrderLineNo int NOT NULL,
    ReceivedDate date NOT NULL,
    ProductKey int NOT NULL,
    SupplierKey int NOT NULL,
    LocationKey int NOT NULL,
    QuantityReceived int NOT NULL,
    CONSTRAINT PK_FactPurchaseOrderReceived PRIMARY KEY (ReceiptNo, ReceiptLineNo),
    CONSTRAINT FK_Received_Date FOREIGN KEY (ReceivedDate) REFERENCES dbo.DimDate (CalendarDate),
    CONSTRAINT FK_Received_Product FOREIGN KEY (ProductKey) REFERENCES dbo.DimProduct (ProductKey),
    CONSTRAINT FK_Received_Supplier FOREIGN KEY (SupplierKey) REFERENCES dbo.DimSupplier (SupplierKey),
    CONSTRAINT FK_Received_Location FOREIGN KEY (LocationKey) REFERENCES dbo.DimLocation (LocationKey),
    CONSTRAINT CK_Received_Quantity CHECK (QuantityReceived > 0)
);';

-- One row per end-of-day product and location. Supplier is the designated
-- supplier for reporting on that date. NULL minimum means threshold is unknown.
IF OBJECT_ID(N'dbo.FactDailyStockSnapshot', N'U') IS NULL
    EXEC sys.sp_executesql N'CREATE TABLE dbo.FactDailyStockSnapshot (
    SnapshotDate date NOT NULL,
    ProductKey int NOT NULL,
    LocationKey int NOT NULL,
    SupplierKey int NOT NULL,
    QuantityOnHand int NOT NULL,
    MinimumStockLevel int NULL,
    CONSTRAINT PK_FactDailyStockSnapshot PRIMARY KEY (SnapshotDate, ProductKey, LocationKey),
    CONSTRAINT FK_Stock_Date FOREIGN KEY (SnapshotDate) REFERENCES dbo.DimDate (CalendarDate),
    CONSTRAINT FK_Stock_Product FOREIGN KEY (ProductKey) REFERENCES dbo.DimProduct (ProductKey),
    CONSTRAINT FK_Stock_Location FOREIGN KEY (LocationKey) REFERENCES dbo.DimLocation (LocationKey),
    CONSTRAINT FK_Stock_Supplier FOREIGN KEY (SupplierKey) REFERENCES dbo.DimSupplier (SupplierKey),
    CONSTRAINT CK_Stock_Minimum CHECK (MinimumStockLevel >= 0)
);';

COMMIT;
GO

SELECT name AS TableName
FROM sys.tables
WHERE schema_id = SCHEMA_ID(N'dbo')
  AND (name LIKE 'Dim%' OR name LIKE 'Fact%')
ORDER BY name;

SELECT OBJECT_NAME(parent_object_id) AS TableName, name AS ConstraintName,
       type_desc AS ConstraintType
FROM sys.objects
WHERE parent_object_id IN (
    SELECT object_id FROM sys.tables
    WHERE schema_id = SCHEMA_ID(N'dbo')
      AND (name LIKE 'Dim%' OR name LIKE 'Fact%')
)
AND type IN ('PK', 'FK')
ORDER BY TableName, ConstraintType, ConstraintName;
GO

-- 4. Load fictional test data. Load the dimensions before their dependent facts.
SET XACT_ABORT ON;
BEGIN TRANSACTION;

-- Treat the demo data as a single load and preserve any existing rows.
IF NOT EXISTS (SELECT 1 FROM dbo.DimDate WITH (UPDLOCK, HOLDLOCK))
   AND NOT EXISTS (SELECT 1 FROM dbo.DimProduct WITH (UPDLOCK, HOLDLOCK))
   AND NOT EXISTS (SELECT 1 FROM dbo.DimSupplier WITH (UPDLOCK, HOLDLOCK))
   AND NOT EXISTS (SELECT 1 FROM dbo.DimLocation WITH (UPDLOCK, HOLDLOCK))
   AND NOT EXISTS (SELECT 1 FROM dbo.FactPurchaseOrderSent WITH (UPDLOCK, HOLDLOCK))
   AND NOT EXISTS (SELECT 1 FROM dbo.FactPurchaseOrderReceived WITH (UPDLOCK, HOLDLOCK))
   AND NOT EXISTS (SELECT 1 FROM dbo.FactDailyStockSnapshot WITH (UPDLOCK, HOLDLOCK))
BEGIN
    ;WITH Dates AS (
        SELECT CONVERT(date, '20261101', 112) AS CalendarDate
        UNION ALL
        SELECT DATEADD(day, 1, CalendarDate)
        FROM Dates
        WHERE CalendarDate < '20261201'
    )
    INSERT dbo.DimDate (CalendarDate, WeekStart, MonthStart)
    SELECT CalendarDate,
           DATEADD(day, -(DATEDIFF(day, CONVERT(date, '19000101', 112), CalendarDate) % 7),
                   CalendarDate),
           DATEFROMPARTS(YEAR(CalendarDate), MONTH(CalendarDate), 1)
    FROM Dates;

    INSERT dbo.DimProduct (ProductKey, SKU, ProductName, Brand, ProductType) VALUES
        (101, 'HP-001', N'Wireless Headphones', N'Wave Audio', N'Audio'),
        (102, 'KB-001', N'Compact Keyboard', N'Keyfield', N'Computer Accessories');

    INSERT dbo.DimSupplier (SupplierKey, SupplierCode, SupplierName) VALUES
        (1, 'SUP-01', N'London Audio Supply'),
        (2, 'SUP-02', N'Tech Parts UK');

    INSERT dbo.DimLocation (LocationKey, LocationCode, LocationName) VALUES
        (1, 'WH-01', N'Central London Warehouse'),
        (2, 'WH-02', N'West London Warehouse');

    INSERT dbo.FactPurchaseOrderSent
        (PurchaseOrderNo, OrderLineNo, SentDate, ProductKey, SupplierKey, QuantityOrdered)
    VALUES
        ('PO-1001', 1, '20261113', 101, 1, 100),
        ('PO-1002', 1, '20261123', 102, 2, 20),
        ('PO-1003', 1, '20261125', 101, 1, 10);

    INSERT dbo.FactPurchaseOrderReceived
        (ReceiptNo, ReceiptLineNo, PurchaseOrderNo, OrderLineNo,
         ReceivedDate, ProductKey, SupplierKey, LocationKey, QuantityReceived)
    VALUES
        ('REC-001', 1, 'PO-1001', 1, '20261116', 101, 1, 1, 60),
        ('REC-002', 1, 'PO-1001', 1, '20261119', 101, 1, 1, 40),
        ('REC-003', 1, 'PO-1002', 1, '20261127', 102, 2, 2, 15),
        ('REC-004', 1, 'PO-1003', 1, '20261128', 101, 1, 2, 10);

    INSERT dbo.FactDailyStockSnapshot
        (SnapshotDate, ProductKey, LocationKey, SupplierKey, QuantityOnHand, MinimumStockLevel)
    SELECT CalendarDate, 101, 1, 1,
           CASE WHEN CalendarDate BETWEEN '20261125' AND '20261128' THEN 8 ELSE 15 END, 10
    FROM dbo.DimDate
    WHERE MonthStart = '20261101'
    UNION ALL
    SELECT CalendarDate, 101, 2, 1, 20, 5
    FROM dbo.DimDate
    WHERE MonthStart = '20261101'
    UNION ALL
    SELECT CalendarDate, 102, 2, 2,
           CASE WHEN CalendarDate >= '20261128' THEN 4 ELSE 12 END, 4
    FROM dbo.DimDate
    WHERE MonthStart = '20261101';
END
ELSE
    PRINT N'Sample data load skipped because the warehouse already contains rows.';

COMMIT;

SELECT (SELECT COUNT(*) FROM dbo.FactPurchaseOrderSent) AS SentLines,
       (SELECT COUNT(*) FROM dbo.FactPurchaseOrderReceived) AS ReceiptLines,
       (SELECT COUNT(*) FROM dbo.FactDailyStockSnapshot) AS DailyStockRows;
GO

-- 5A. Daily stock levels for the previous calendar month.
DECLARE @AsOfDate date = '20261201';
DECLARE @MonthStart date = DATEFROMPARTS(YEAR(@AsOfDate), MONTH(@AsOfDate), 1);

SELECT s.SnapshotDate, p.SKU, p.ProductName, l.LocationName, s.QuantityOnHand
FROM dbo.FactDailyStockSnapshot AS s
JOIN dbo.DimProduct AS p ON p.ProductKey = s.ProductKey
JOIN dbo.DimLocation AS l ON l.LocationKey = s.LocationKey
WHERE s.SnapshotDate >= DATEADD(month, -1, @MonthStart)
  AND s.SnapshotDate < @MonthStart
ORDER BY s.SnapshotDate, p.SKU, l.LocationName;
GO

-- 5B. Products at or below minimum on any day of the last completed week.
DECLARE @AsOfDate date = '20261201';
DECLARE @CurrentWeekStart date = (
    SELECT WeekStart FROM dbo.DimDate WHERE CalendarDate = @AsOfDate
);

SELECT d.WeekStart, p.SKU, p.ProductName, l.LocationName,
       COUNT(*) AS DaysAtOrBelowMinimum
FROM dbo.FactDailyStockSnapshot AS s
JOIN dbo.DimDate AS d ON d.CalendarDate = s.SnapshotDate
JOIN dbo.DimProduct AS p ON p.ProductKey = s.ProductKey
JOIN dbo.DimLocation AS l ON l.LocationKey = s.LocationKey
WHERE d.WeekStart = DATEADD(day, -7, @CurrentWeekStart)
  AND s.QuantityOnHand <= s.MinimumStockLevel
GROUP BY d.WeekStart, p.SKU, p.ProductName, l.LocationName
ORDER BY p.SKU, l.LocationName;
GO

-- 5C. Stock by brand, product type, and designated supplier for one day.
DECLARE @SnapshotDate date = '20261130';

SELECT s.SnapshotDate, p.Brand, p.ProductType, supplier.SupplierName,
       SUM(CONVERT(bigint, s.QuantityOnHand)) AS UnitsOnHand
FROM dbo.FactDailyStockSnapshot AS s
JOIN dbo.DimProduct AS p ON p.ProductKey = s.ProductKey
JOIN dbo.DimSupplier AS supplier ON supplier.SupplierKey = s.SupplierKey
WHERE s.SnapshotDate = @SnapshotDate
GROUP BY GROUPING SETS (
    (s.SnapshotDate, p.Brand),
    (s.SnapshotDate, p.ProductType),
    (s.SnapshotDate, supplier.SupplierName)
)
ORDER BY p.Brand, p.ProductType, supplier.SupplierName;
GO

-- 5D. Daily and weekly orders for the last four completed weeks.
-- Order counts are distinct document IDs. Quantities are sums of line units.
DECLARE @AsOfDate date = '20261201';
DECLARE @CurrentWeekStart date = (
    SELECT WeekStart FROM dbo.DimDate WHERE CalendarDate = @AsOfDate
);
DECLARE @StartDate date = DATEADD(day, -28, @CurrentWeekStart);

;WITH Movements AS (
    SELECT SentDate AS ActivityDate, PurchaseOrderNo AS SentOrderNo,
           NULL AS ReceivedOrderNo, CONVERT(bigint, QuantityOrdered) AS UnitsOrdered,
           CONVERT(bigint, 0) AS UnitsReceived
    FROM dbo.FactPurchaseOrderSent
    WHERE SentDate >= @StartDate AND SentDate < @CurrentWeekStart
    UNION ALL
    SELECT ReceivedDate, NULL, PurchaseOrderNo, 0, QuantityReceived
    FROM dbo.FactPurchaseOrderReceived
    WHERE ReceivedDate >= @StartDate AND ReceivedDate < @CurrentWeekStart
)
SELECT CASE WHEN GROUPING(d.CalendarDate) = 1 THEN 'Weekly' ELSE 'Daily' END AS PeriodType,
       COALESCE(d.CalendarDate, d.WeekStart) AS PeriodStart,
       COUNT(DISTINCT m.SentOrderNo) AS OrdersSent,
       COUNT(DISTINCT m.ReceivedOrderNo) AS OrdersWithReceipts,
       COALESCE(SUM(m.UnitsOrdered), 0) AS UnitsOrdered,
       COALESCE(SUM(m.UnitsReceived), 0) AS UnitsReceived
FROM dbo.DimDate AS d
LEFT JOIN Movements AS m ON m.ActivityDate = d.CalendarDate
WHERE d.CalendarDate >= @StartDate AND d.CalendarDate < @CurrentWeekStart
GROUP BY GROUPING SETS ((d.CalendarDate), (d.WeekStart))
ORDER BY GROUPING(d.CalendarDate), PeriodStart;
GO

-- 5E. Received orders by supplier and month of receipt.
SELECT d.MonthStart, supplier.SupplierName,
       COUNT(DISTINCT r.PurchaseOrderNo) AS OrdersWithReceipts,
       COUNT(DISTINCT r.ReceiptNo) AS Deliveries,
       SUM(CONVERT(bigint, r.QuantityReceived)) AS UnitsReceived
FROM dbo.FactPurchaseOrderReceived AS r
JOIN dbo.DimDate AS d ON d.CalendarDate = r.ReceivedDate
JOIN dbo.DimSupplier AS supplier ON supplier.SupplierKey = r.SupplierKey
GROUP BY d.MonthStart, supplier.SupplierName
ORDER BY d.MonthStart, supplier.SupplierName;
GO

-- 6A. Verify that receipt lines match sent order lines in the sample.
SELECT COUNT(*) AS UnmatchedOrInconsistentReceiptLines
FROM dbo.FactPurchaseOrderReceived AS r
LEFT JOIN dbo.FactPurchaseOrderSent AS s
    ON s.PurchaseOrderNo = r.PurchaseOrderNo AND s.OrderLineNo = r.OrderLineNo
WHERE s.PurchaseOrderNo IS NULL
   OR s.ProductKey <> r.ProductKey
   OR s.SupplierKey <> r.SupplierKey
   OR s.SentDate > r.ReceivedDate;

-- Reconcile once per order line. PO-1001 must show 100 ordered and 100 received.
SELECT s.PurchaseOrderNo, s.OrderLineNo, s.QuantityOrdered,
       COUNT(r.ReceiptNo) AS ReceiptLines,
       COALESCE(SUM(CONVERT(bigint, r.QuantityReceived)), 0) AS UnitsReceived
FROM dbo.FactPurchaseOrderSent AS s
LEFT JOIN dbo.FactPurchaseOrderReceived AS r
    ON r.PurchaseOrderNo = s.PurchaseOrderNo AND r.OrderLineNo = s.OrderLineNo
GROUP BY s.PurchaseOrderNo, s.OrderLineNo, s.QuantityOrdered
ORDER BY s.PurchaseOrderNo, s.OrderLineNo;
GO

-- 6B. An invalid product must be rejected by the foreign key.
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.FactPurchaseOrderSent
        (PurchaseOrderNo, OrderLineNo, SentDate, ProductKey, SupplierKey, QuantityOrdered)
    VALUES ('TEST-INVALID-PRODUCT', 1, '20261113', -1, 1, 1);

    ROLLBACK;
    THROW 50001, 'FAIL: the invalid product reference was accepted.', 1;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    IF ERROR_NUMBER() <> 547 OR ERROR_MESSAGE() NOT LIKE '%FK_Sent_Product%'
        THROW;
    SELECT 'PASS: foreign key rejected the invalid product' AS TestResult,
           ERROR_NUMBER() AS ErrorNumber, ERROR_MESSAGE() AS SqlServerMessage;
END CATCH;
GO

-- 6C. A duplicate date/product/location must be rejected by the primary key.
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.FactDailyStockSnapshot
        (SnapshotDate, ProductKey, LocationKey, SupplierKey, QuantityOnHand, MinimumStockLevel)
    VALUES ('20261101', 101, 1, 1, 99, 10);

    ROLLBACK;
    THROW 50002, 'FAIL: the duplicate stock snapshot was accepted.', 1;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    IF ERROR_NUMBER() <> 2627 OR ERROR_MESSAGE() NOT LIKE '%PK_FactDailyStockSnapshot%'
        THROW;
    SELECT 'PASS: primary key rejected the duplicate snapshot' AS TestResult,
           ERROR_NUMBER() AS ErrorNumber, ERROR_MESSAGE() AS SqlServerMessage;
END CATCH;
GO
