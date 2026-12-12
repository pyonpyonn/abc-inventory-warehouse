USE [ABCInventoryDW];
GO

SET NOCOUNT ON;

IF DB_NAME() <> N'ABCInventoryDW'
    THROW 50013, 'Select ABCInventoryDW before running reconciliation.', 1;

DECLARE @AsOfDate date = (SELECT MAX(SnapshotDate) FROM dbo.FactDailyStockSnapshot);
DECLARE @Checks table (
    CheckNo int PRIMARY KEY,
    CheckName nvarchar(100),
    Expected decimal(19,2),
    Actual decimal(19,2)
);

-- Reconcile warehouse sizes to the supplied sample.
INSERT @Checks VALUES
    (1, 'Date dimension rows',         91, (SELECT COUNT(*) FROM dbo.DimDate)),
    (2, 'Product dimension rows',      50, (SELECT COUNT(*) FROM dbo.DimProduct)),
    (3, 'Supplier dimension rows',      8, (SELECT COUNT(*) FROM dbo.DimSupplier)),
    (4, 'Unspecified location rows',    1, (SELECT COUNT(*) FROM dbo.DimLocation
                                          WHERE LocationKey = 1 AND LocationCode = 'UNSPECIFIED')),
    (5, 'Sent purchase order lines',  262, (SELECT COUNT(*) FROM dbo.FactPurchaseOrderSent)),
    (6, 'Received purchase order lines', 256, (SELECT COUNT(*) FROM dbo.FactPurchaseOrderReceived)),
    (7, 'Daily stock rows',           4068, (SELECT COUNT(*) FROM dbo.FactDailyStockSnapshot));

-- Compare source values to their warehouse projections at the same grain.
INSERT @Checks
SELECT 8, 'Product records missing or changed after staging', 0, COUNT(*)
FROM (
    SELECT SourceRowNumber, ProductSKU, ProductName, ProductType, Brand, CostPrice,
           RetailPrice, MinimumStockLevel, DateCreated, DateDiscontinued, IsActive
    FROM stg.Products
    EXCEPT
    SELECT ProductKey, ProductSKU, ProductName, ProductType, Brand, CostPrice,
           RetailPrice, MinimumStockLevel, DateCreated, DateDiscontinued, IsActive
    FROM dbo.DimProduct
) AS Differences;

INSERT @Checks
SELECT 9, 'Supplier records missing or changed after staging', 0, COUNT(*)
FROM (
    SELECT SupplierID, SupplierName, ContactName, Phone, Email, AddressLine1, City, PostCode, Country
    FROM stg.Suppliers
    EXCEPT
    SELECT SupplierID, SupplierName, ContactName, Phone, Email, AddressLine1, City, PostCode, Country
    FROM dbo.DimSupplier
) AS Differences;

INSERT @Checks
SELECT 10, 'Sent lines missing or changed after staging', 0, COUNT(*)
FROM (
    SELECT PurchaseOrderID, [LineNo], SentDate, ProductSKU, SupplierID, OrderedQty, UnitCost
    FROM stg.SentPurchaseOrders
    EXCEPT
    SELECT f.PurchaseOrderNo, f.OrderLineNo, f.SentDate, p.ProductSKU, s.SupplierID,
           f.QuantityOrdered, f.UnitCost
    FROM dbo.FactPurchaseOrderSent AS f
    JOIN dbo.DimProduct AS p ON p.ProductKey = f.ProductKey
    JOIN dbo.DimSupplier AS s ON s.SupplierKey = f.SupplierKey
) AS Differences;

INSERT @Checks
SELECT 11, 'Receipt lines missing or changed after staging', 0, COUNT(*)
FROM (
    SELECT PurchaseOrderID, [LineNo], ReceivedDate, SentDate, ProductSKU, SupplierID, OrderedQty, ReceivedQty
    FROM stg.ReceivedPurchaseOrders
    EXCEPT
    SELECT f.PurchaseOrderNo, f.OrderLineNo, f.ReceivedDate, f.SentDate, p.ProductSKU, s.SupplierID,
           f.QuantityOrdered, f.QuantityReceived
    FROM dbo.FactPurchaseOrderReceived AS f
    JOIN dbo.DimProduct AS p ON p.ProductKey = f.ProductKey
    JOIN dbo.DimSupplier AS s ON s.SupplierKey = f.SupplierKey
    WHERE f.LocationKey = 1
) AS Differences;

INSERT @Checks
SELECT 12, 'Stock balances missing or changed after staging', 0, COUNT(*)
FROM (
    SELECT f.SnapshotDate, f.ProductSKU, p.SupplierID, f.StockLevel, p.MinimumStockLevel
    FROM stg.DailyStockLevels AS f
    JOIN stg.Products AS p ON p.ProductSKU = f.ProductSKU
    EXCEPT
    SELECT f.SnapshotDate, p.ProductSKU, s.SupplierID, f.QuantityOnHand, f.MinimumStockLevel
    FROM dbo.FactDailyStockSnapshot AS f
    JOIN dbo.DimProduct AS p ON p.ProductKey = f.ProductKey
    JOIN dbo.DimSupplier AS s ON s.SupplierKey = f.SupplierKey
    WHERE f.LocationKey = 1
) AS Differences;

INSERT @Checks
SELECT 13, 'Receipt lines inconsistent with their sent line', 0, COUNT(*)
FROM dbo.FactPurchaseOrderReceived AS r
LEFT JOIN dbo.FactPurchaseOrderSent AS s
    ON s.PurchaseOrderNo = r.PurchaseOrderNo AND s.OrderLineNo = r.OrderLineNo
WHERE s.PurchaseOrderNo IS NULL OR s.ProductKey <> r.ProductKey OR s.SupplierKey <> r.SupplierKey
   OR s.SentDate <> r.SentDate OR s.QuantityOrdered <> r.QuantityOrdered;

INSERT @Checks VALUES
    (14, 'Units ordered', 5204, (SELECT SUM(QuantityOrdered) FROM dbo.FactPurchaseOrderSent)),
    (15, 'Units received', 4628, (SELECT SUM(QuantityReceived) FROM dbo.FactPurchaseOrderReceived)),
    (16, 'Shortfall on lines with receipt records', 451,
                                 (SELECT SUM(QuantityShortfall) FROM dbo.FactPurchaseOrderReceived)),
    (17, 'Ordered value at cost', 485149.00,
                                 (SELECT SUM(OrderedValue) FROM dbo.FactPurchaseOrderSent)),
    (18, 'Received value at sent unit cost', 439291.50,
                                 (SELECT SUM(r.QuantityReceived * s.UnitCost)
                                  FROM dbo.FactPurchaseOrderReceived AS r
                                  JOIN dbo.FactPurchaseOrderSent AS s
                                    ON s.PurchaseOrderNo = r.PurchaseOrderNo
                                   AND s.OrderLineNo = r.OrderLineNo));

;WITH OpenLines AS (
    SELECT s.QuantityOrdered
    FROM dbo.FactPurchaseOrderSent AS s
    WHERE NOT EXISTS (
        SELECT 1 FROM dbo.FactPurchaseOrderReceived AS r
        WHERE r.PurchaseOrderNo = s.PurchaseOrderNo AND r.OrderLineNo = s.OrderLineNo
    )
)
INSERT @Checks
SELECT measure.CheckNo, measure.CheckName, measure.Expected, measure.Actual
FROM (SELECT COUNT(*) AS LineCount, COALESCE(SUM(QuantityOrdered), 0) AS Units FROM OpenLines) AS o
CROSS APPLY (VALUES (19, 'Sent lines with no receipt record', 6, o.LineCount),
                    (20, 'Units on sent lines with no receipt record', 125, o.Units))
    AS measure(CheckNo, CheckName, Expected, Actual);

INSERT @Checks VALUES
    (21, 'Distinct dates with stock snapshots', 84,
                                 (SELECT COUNT(DISTINCT SnapshotDate) FROM dbo.FactDailyStockSnapshot)),
    (22, 'Missing dates within the snapshot period', 0,
                                 (SELECT DATEDIFF(day, MIN(SnapshotDate), MAX(SnapshotDate)) + 1
                                         - COUNT(DISTINCT SnapshotDate) FROM dbo.FactDailyStockSnapshot)),
    (23, 'Active product balances equal the source at the latest date', 48,
                                 (SELECT COUNT(*) FROM stg.Products AS src
                                  JOIN dbo.DimProduct AS p ON p.ProductSKU = src.ProductSKU
                                  JOIN dbo.FactDailyStockSnapshot AS f ON f.ProductKey = p.ProductKey
                                  WHERE src.IsActive = 1 AND f.SnapshotDate = @AsOfDate
                                    AND f.LocationKey = 1 AND f.QuantityOnHand = src.CurrentStockLevel)),
    (24, 'Product-days at or below the minimum', 1407,
                                 (SELECT COUNT(*) FROM dbo.FactDailyStockSnapshot WHERE IsAtOrBelowMinimum = 1)),
    (25, 'Mean receipt lead time in days', 4.69,
                                 (SELECT CAST(AVG(CONVERT(decimal(10,2), LeadTimeDays)) AS decimal(10,2))
                                  FROM dbo.FactPurchaseOrderReceived)),
    (26, 'Zero-quantity receipt lines', 13,
                                 (SELECT COUNT(*) FROM dbo.FactPurchaseOrderReceived WHERE QuantityReceived = 0)),
    (27, 'Fully received lines', 215,
                                 (SELECT COUNT(*) FROM dbo.FactPurchaseOrderReceived
                                  WHERE QuantityReceived = QuantityOrdered)),
    (28, 'Partially received lines', 28,
                                 (SELECT COUNT(*) FROM dbo.FactPurchaseOrderReceived
                                  WHERE QuantityReceived > 0 AND QuantityReceived < QuantityOrdered));

SELECT CheckNo, CheckName, Expected, Actual,
       CASE WHEN Expected = Actual THEN 'PASS' ELSE 'FAIL' END AS Result
FROM @Checks
ORDER BY CheckNo;

SELECT DB_NAME() AS WarehouseDatabase, @AsOfDate AS LatestSnapshotDate,
       SUM(CASE WHEN Expected = Actual THEN 1 ELSE 0 END) AS Passed,
       SUM(CASE WHEN Expected = Actual THEN 0 ELSE 1 END) AS Failed
FROM @Checks;

IF EXISTS (SELECT 1 FROM @Checks WHERE Actual IS NULL OR Expected <> Actual)
    THROW 50014, 'One or more reconciliation checks failed. See the Results grid.', 1;
