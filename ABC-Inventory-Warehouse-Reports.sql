-- ABC Inventory Warehouse demo reports.
-- Open this file in SSMS and press F5 to run the five reports.
-- The demo reporting date is 1 December 2026.
USE ABCInventoryDW;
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
