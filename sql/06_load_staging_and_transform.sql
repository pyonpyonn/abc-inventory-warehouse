USE [ABCInventoryDW];
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;
SET LANGUAGE British;

IF DB_NAME() <> N'ABCInventoryDW'
    THROW 50008, 'Select ABCInventoryDW before loading the CSVs.', 1;

IF @@TRANCOUNT <> 0
    THROW 50009, 'Run the load in a new query window with no open transaction.', 1;

-- Folder containing the five original CSVs. Retain the final backslash.
DECLARE @SourceFolder nvarchar(4000) =
    N'C:\ABCData\';

DECLARE @AlreadyLoaded bit;

DECLARE @Counts table (
    Phase varchar(12),
    TableName sysname,
    ExpectedRows int,
    ActualRows int
);

BEGIN TRY
    BEGIN TRANSACTION;

    -- A repeat run verifies the existing load. An empty warehouse imports the CSVs.
    SET @AlreadyLoaded = CASE WHEN EXISTS (
        SELECT 1 FROM dbo.DimDate WITH (TABLOCKX, HOLDLOCK)
    ) THEN 1 ELSE 0 END;

    IF @AlreadyLoaded = 1 AND (
        OBJECT_ID(N'stg.Products', N'U') IS NULL
        OR OBJECT_ID(N'stg.Suppliers', N'U') IS NULL
        OR OBJECT_ID(N'stg.SentPurchaseOrders', N'U') IS NULL
        OR OBJECT_ID(N'stg.ReceivedPurchaseOrders', N'U') IS NULL
        OR OBJECT_ID(N'stg.DailyStockLevels', N'U') IS NULL
    )
        THROW 50010, 'The warehouse contains dates but some staging tables are missing.', 1;

    IF @AlreadyLoaded = 0
    BEGIN
        IF SCHEMA_ID(N'stg') IS NULL
            EXEC (N'CREATE SCHEMA stg AUTHORIZATION dbo;');

        CREATE TABLE stg.Products (
            SourceRowNumber int IDENTITY(1,1) NOT NULL PRIMARY KEY,
            ProductSKU varchar(20) NOT NULL UNIQUE,
            ProductName nvarchar(150) NOT NULL,
            ProductType nvarchar(50) NOT NULL,
            Brand nvarchar(50) NOT NULL,
            SupplierID varchar(10) NOT NULL,
            CostPrice decimal(10,2) NOT NULL,
            RetailPrice decimal(10,2) NOT NULL,
            MinimumStockLevel int NOT NULL,
            CurrentStockLevel int NOT NULL,
            DateCreated date NOT NULL,
            DateDiscontinued date NULL,
            IsActive bit NOT NULL
        );

        -- Import the twelve CSV fields; the base table assigns a row number.
        EXEC (N'CREATE VIEW stg.ProductsCsv AS
            SELECT ProductSKU, ProductName, ProductType, Brand, SupplierID,
                   CostPrice, RetailPrice, MinimumStockLevel, CurrentStockLevel,
                   DateCreated, DateDiscontinued, IsActive
            FROM stg.Products;');

        CREATE TABLE stg.Suppliers (
            SupplierID varchar(10) NOT NULL PRIMARY KEY,
            SupplierName nvarchar(150) NOT NULL,
            ContactName nvarchar(100) NOT NULL,
            Phone varchar(30) NOT NULL,
            Email varchar(150) NOT NULL,
            AddressLine1 nvarchar(150) NOT NULL,
            City nvarchar(50) NOT NULL,
            PostCode varchar(15) NOT NULL,
            Country nvarchar(50) NOT NULL
        );

        CREATE TABLE stg.SentPurchaseOrders (
            PurchaseOrderID varchar(10) NOT NULL,
            [LineNo] smallint NOT NULL,
            ProductSKU varchar(20) NOT NULL,
            SupplierID varchar(10) NOT NULL,
            SentDate date NOT NULL,
            OrderedQty int NOT NULL,
            UnitCost decimal(10,2) NOT NULL,
            PRIMARY KEY (PurchaseOrderID, [LineNo])
        );

        CREATE TABLE stg.ReceivedPurchaseOrders (
            PurchaseOrderID varchar(10) NOT NULL,
            [LineNo] smallint NOT NULL,
            ProductSKU varchar(20) NOT NULL,
            SupplierID varchar(10) NOT NULL,
            SentDate date NOT NULL,
            ReceivedDate date NOT NULL,
            OrderedQty int NOT NULL,
            ReceivedQty int NOT NULL,
            PRIMARY KEY (PurchaseOrderID, [LineNo])
        );

        CREATE TABLE stg.DailyStockLevels (
            SnapshotDate date NOT NULL,
            ProductSKU varchar(20) NOT NULL,
            StockLevel int NOT NULL,
            PRIMARY KEY (SnapshotDate, ProductSKU)
        );

        DECLARE @Imports table (ImportNo int PRIMARY KEY, FileStem sysname, TargetName sysname);
        INSERT @Imports VALUES
            (1, N'Products', N'ProductsCsv'),
            (2, N'Suppliers', N'Suppliers'),
            (3, N'SentPurchaseOrders', N'SentPurchaseOrders'),
            (4, N'ReceivedPurchaseOrders', N'ReceivedPurchaseOrders'),
            (5, N'DailyStockLevels', N'DailyStockLevels');

        DECLARE @ImportNo int = 1, @FileStem sysname, @TargetName sysname, @BulkSql nvarchar(max);
        WHILE @ImportNo <= (SELECT COUNT(*) FROM @Imports)
        BEGIN
            SELECT @FileStem = FileStem, @TargetName = TargetName
            FROM @Imports
            WHERE ImportNo = @ImportNo;

            SET @BulkSql = N'BULK INSERT stg.' + QUOTENAME(@TargetName) +
                N' FROM N''' + REPLACE(@SourceFolder + @FileStem + N'.csv', N'''', N'''''') + N'''
                WITH (FORMAT = ''CSV'', FIRSTROW = 2, CODEPAGE = ''65001'',
                      ROWTERMINATOR = ''0x0d0a'', KEEPNULLS, MAXERRORS = 0);';

            EXEC sys.sp_executesql @BulkSql;
            SET @ImportNo += 1;
        END;
    END;

    INSERT @Counts (Phase, TableName, ExpectedRows, ActualRows) VALUES
        ('Staging', 'Products',               50, (SELECT COUNT(*) FROM stg.Products)),
        ('Staging', 'Suppliers',               8,  (SELECT COUNT(*) FROM stg.Suppliers)),
        ('Staging', 'SentPurchaseOrders',     262, (SELECT COUNT(*) FROM stg.SentPurchaseOrders)),
        ('Staging', 'ReceivedPurchaseOrders', 256, (SELECT COUNT(*) FROM stg.ReceivedPurchaseOrders)),
        ('Staging', 'DailyStockLevels',     4068,  (SELECT COUNT(*) FROM stg.DailyStockLevels));

    IF EXISTS (SELECT 1 FROM @Counts WHERE ActualRows <> ExpectedRows)
    BEGIN
        SELECT Phase, TableName, ExpectedRows, ActualRows FROM @Counts ORDER BY TableName;
        THROW 50011, 'The staged row counts differ from the supplied sample.', 1;
    END;

    IF @AlreadyLoaded = 0
    BEGIN
        DECLARE @FirstDate date, @LastDate date;
        SELECT @FirstDate = MIN(SnapshotDate), @LastDate = DATEADD(day, 7, MAX(SnapshotDate))
        FROM stg.DailyStockLevels;

        ;WITH Calendar AS (
            SELECT @FirstDate AS CalendarDate
            UNION ALL
            SELECT DATEADD(day, 1, CalendarDate)
            FROM Calendar
            WHERE CalendarDate < @LastDate
        )
        INSERT dbo.DimDate
            (CalendarDate, DayOfWeek, DayName, WeekStart, WeekNumber,
             MonthStart, MonthNumber, MonthName, Quarter, Year, IsWeekend)
        SELECT c.CalendarDate, w.MondayOffset + 1, DATENAME(weekday, c.CalendarDate),
               DATEADD(day, -w.MondayOffset, c.CalendarDate), DATEPART(ISO_WEEK, c.CalendarDate),
               DATEFROMPARTS(YEAR(c.CalendarDate), MONTH(c.CalendarDate), 1),
               MONTH(c.CalendarDate), DATENAME(month, c.CalendarDate),
               DATEPART(quarter, c.CalendarDate), YEAR(c.CalendarDate),
               CASE WHEN w.MondayOffset >= 5 THEN 1 ELSE 0 END
        FROM Calendar AS c
        CROSS APPLY (VALUES ((DATEDIFF(day, '19000101', c.CalendarDate) % 7 + 7) % 7)) AS w(MondayOffset)
        OPTION (MAXRECURSION 0);

        SET IDENTITY_INSERT dbo.DimProduct ON;
        INSERT dbo.DimProduct
            (ProductKey, ProductSKU, ProductName, ProductType, Brand, CostPrice, RetailPrice,
             MinimumStockLevel, DateCreated, DateDiscontinued, IsActive)
        SELECT SourceRowNumber, ProductSKU, ProductName, ProductType, Brand, CostPrice, RetailPrice,
               MinimumStockLevel, DateCreated, DateDiscontinued, IsActive
        FROM stg.Products;
        SET IDENTITY_INSERT dbo.DimProduct OFF;

        SET IDENTITY_INSERT dbo.DimSupplier ON;
        INSERT dbo.DimSupplier
            (SupplierKey, SupplierID, SupplierName, ContactName, Phone, Email,
             AddressLine1, City, PostCode, Country)
        SELECT ROW_NUMBER() OVER (ORDER BY SupplierID), SupplierID, SupplierName,
               ContactName, Phone, Email, AddressLine1, City, PostCode, Country
        FROM stg.Suppliers;
        SET IDENTITY_INSERT dbo.DimSupplier OFF;

        INSERT dbo.DimLocation (LocationKey, LocationCode, LocationName)
        VALUES (1, 'UNSPECIFIED', N'Location not recorded in source');

        INSERT dbo.FactPurchaseOrderSent
            (PurchaseOrderNo, OrderLineNo, SentDate, ProductKey, SupplierKey, QuantityOrdered, UnitCost)
        SELECT source.PurchaseOrderID, source.[LineNo], source.SentDate, p.ProductKey, s.SupplierKey,
               source.OrderedQty, source.UnitCost
        FROM stg.SentPurchaseOrders AS source
        JOIN dbo.DimProduct AS p ON p.ProductSKU = source.ProductSKU
        JOIN dbo.DimSupplier AS s ON s.SupplierID = source.SupplierID;

        INSERT dbo.FactPurchaseOrderReceived
            (PurchaseOrderNo, OrderLineNo, ReceivedDate, SentDate, ProductKey, SupplierKey, LocationKey,
             QuantityOrdered, QuantityReceived)
        SELECT source.PurchaseOrderID, source.[LineNo], source.ReceivedDate, source.SentDate,
               p.ProductKey, s.SupplierKey, 1, source.OrderedQty, source.ReceivedQty
        FROM stg.ReceivedPurchaseOrders AS source
        JOIN dbo.DimProduct AS p ON p.ProductSKU = source.ProductSKU
        JOIN dbo.DimSupplier AS s ON s.SupplierID = source.SupplierID;

        INSERT dbo.FactDailyStockSnapshot
            (SnapshotDate, ProductKey, LocationKey, SupplierKey, QuantityOnHand, MinimumStockLevel)
        SELECT source.SnapshotDate, p.ProductKey, 1, s.SupplierKey, source.StockLevel, p.MinimumStockLevel
        FROM stg.DailyStockLevels AS source
        JOIN stg.Products AS raw_product ON raw_product.ProductSKU = source.ProductSKU
        JOIN dbo.DimProduct AS p ON p.ProductSKU = raw_product.ProductSKU
        JOIN dbo.DimSupplier AS s ON s.SupplierID = raw_product.SupplierID;
    END;

    INSERT @Counts (Phase, TableName, ExpectedRows, ActualRows) VALUES
        ('Warehouse', 'DimDate',                     91, (SELECT COUNT(*) FROM dbo.DimDate)),
        ('Warehouse', 'DimProduct',                  50, (SELECT COUNT(*) FROM dbo.DimProduct)),
        ('Warehouse', 'DimSupplier',                  8, (SELECT COUNT(*) FROM dbo.DimSupplier)),
        ('Warehouse', 'DimLocation',                  1, (SELECT COUNT(*) FROM dbo.DimLocation)),
        ('Warehouse', 'FactPurchaseOrderSent',      262, (SELECT COUNT(*) FROM dbo.FactPurchaseOrderSent)),
        ('Warehouse', 'FactPurchaseOrderReceived',  256, (SELECT COUNT(*) FROM dbo.FactPurchaseOrderReceived)),
        ('Warehouse', 'FactDailyStockSnapshot',    4068, (SELECT COUNT(*) FROM dbo.FactDailyStockSnapshot));

    IF EXISTS (SELECT 1 FROM @Counts WHERE ActualRows <> ExpectedRows)
    BEGIN
        SELECT Phase, TableName, ExpectedRows, ActualRows FROM @Counts ORDER BY Phase, TableName;
        THROW 50012, 'A warehouse row count differs from the expected count.', 1;
    END;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;
    SET IDENTITY_INSERT dbo.DimProduct OFF;
    SET IDENTITY_INSERT dbo.DimSupplier OFF;
    THROW;
END CATCH;

SELECT Phase, TableName, ExpectedRows, ActualRows,
       CASE WHEN ExpectedRows = ActualRows THEN 'PASS' ELSE 'FAIL' END AS Result
FROM @Counts
ORDER BY Phase, TableName;

SELECT DB_NAME() AS WarehouseDatabase,
       CASE WHEN @AlreadyLoaded = 1 THEN 'Existing load verified' ELSE 'CSV import completed' END AS LoadStatus,
       SUM(ActualRows) AS TotalWarehouseRows,
       (SELECT SUM(QuantityOrdered) FROM dbo.FactPurchaseOrderSent) AS UnitsOrdered,
       (SELECT SUM(QuantityReceived) FROM dbo.FactPurchaseOrderReceived) AS UnitsReceived
FROM @Counts
WHERE Phase = 'Warehouse';
