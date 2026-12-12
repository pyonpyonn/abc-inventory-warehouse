USE [ABCInventoryDW];
GO

-- R1. Daily stock balances for the month ending on the latest snapshot.
DECLARE @AsOfDate date = (SELECT MAX(SnapshotDate) FROM dbo.FactDailyStockSnapshot);

SELECT f.SnapshotDate, p.ProductSKU, p.ProductName, l.LocationName,
       f.QuantityOnHand, COUNT(*) OVER () AS SnapshotRowsInPeriod
FROM dbo.FactDailyStockSnapshot AS f
JOIN dbo.DimProduct AS p ON p.ProductKey = f.ProductKey
JOIN dbo.DimLocation AS l ON l.LocationKey = f.LocationKey
WHERE f.SnapshotDate > DATEADD(month, -1, @AsOfDate)
  AND f.SnapshotDate <= @AsOfDate
ORDER BY f.SnapshotDate, p.ProductSKU, l.LocationName;
GO

-- R2. Products at or below minimum in the last complete Monday–Sunday week.
DECLARE @AsOfDate date = (SELECT MAX(SnapshotDate) FROM dbo.FactDailyStockSnapshot);
DECLARE @LastWeekStart date = (
    SELECT DATEADD(day, CASE WHEN DayOfWeek = 7 THEN 0 ELSE -7 END, WeekStart)
    FROM dbo.DimDate
    WHERE CalendarDate = @AsOfDate
);

;WITH WeeklyLowStock AS (
    SELECT p.ProductSKU, p.ProductName, COUNT(DISTINCT f.SnapshotDate) AS DaysAtOrBelowMinimum,
           MIN(f.QuantityOnHand) AS LowestBalance
    FROM dbo.FactDailyStockSnapshot AS f
    JOIN dbo.DimProduct AS p ON p.ProductKey = f.ProductKey
    WHERE f.SnapshotDate >= @LastWeekStart
      AND f.SnapshotDate < DATEADD(day, 7, @LastWeekStart)
      AND f.IsAtOrBelowMinimum = 1
    GROUP BY p.ProductSKU, p.ProductName
)
SELECT @LastWeekStart AS WeekStart, DATEADD(day, 6, @LastWeekStart) AS WeekEnd,
       ProductSKU, ProductName, DaysAtOrBelowMinimum, LowestBalance,
       COUNT(*) OVER () AS LowSKUsInWeek,
       SUM(DaysAtOrBelowMinimum) OVER () AS LowProductDaysInWeek
FROM WeeklyLowStock
ORDER BY DaysAtOrBelowMinimum DESC, ProductSKU;

SELECT d.WeekStart, COUNT(DISTINCT f.ProductKey) AS LowSKUs
FROM dbo.DimDate AS d
LEFT JOIN dbo.FactDailyStockSnapshot AS f
    ON f.SnapshotDate = d.CalendarDate AND f.IsAtOrBelowMinimum = 1
WHERE d.WeekStart BETWEEN DATEADD(day, -77, @LastWeekStart) AND @LastWeekStart
GROUP BY d.WeekStart
ORDER BY d.WeekStart;
GO

-- R3. Stock by brand, product type and designated supplier on one date.
DECLARE @AsOfDate date = (SELECT MAX(SnapshotDate) FROM dbo.FactDailyStockSnapshot);

SELECT @AsOfDate AS SnapshotDate,
       CASE WHEN GROUPING(p.Brand) = 0 THEN 'Brand'
            WHEN GROUPING(p.ProductType) = 0 THEN 'Product type'
            WHEN GROUPING(s.SupplierID) = 0 THEN 'Supplier'
            ELSE 'Total' END AS GroupBy,
       CASE WHEN GROUPING(s.SupplierID) = 0 THEN s.SupplierID END AS SupplierID,
       COALESCE(p.Brand, p.ProductType, s.SupplierName, N'All products') AS GroupName,
       COUNT(DISTINCT f.ProductKey) AS SKUs,
       COUNT(DISTINCT p.Brand) AS Brands,
       SUM(CONVERT(bigint, f.QuantityOnHand)) AS UnitsOnHand
FROM dbo.FactDailyStockSnapshot AS f
JOIN dbo.DimProduct AS p ON p.ProductKey = f.ProductKey
JOIN dbo.DimSupplier AS s ON s.SupplierKey = f.SupplierKey
WHERE f.SnapshotDate = @AsOfDate
GROUP BY GROUPING SETS ((p.Brand), (p.ProductType), (s.SupplierID, s.SupplierName), ())
ORDER BY GROUPING(p.Brand) + GROUPING(p.ProductType) + GROUPING(s.SupplierID) DESC,
         GroupBy, GroupName;
GO

-- R4. Daily and weekly sent and received orders for four complete weeks.
DECLARE @AsOfDate date = (SELECT MAX(SnapshotDate) FROM dbo.FactDailyStockSnapshot);
DECLARE @LastWeekStart date = (
    SELECT DATEADD(day, CASE WHEN DayOfWeek = 7 THEN 0 ELSE -7 END, WeekStart)
    FROM dbo.DimDate
    WHERE CalendarDate = @AsOfDate
);
DECLARE @StartDate date = DATEADD(day, -21, @LastWeekStart);
DECLARE @EndDate date = DATEADD(day, 7, @LastWeekStart);

;WITH Movements AS (
    SELECT SentDate AS ActivityDate, PurchaseOrderNo AS SentOrderNo,
           CAST(NULL AS varchar(10)) AS ReceivedOrderNo,
           CONVERT(bigint, QuantityOrdered) AS UnitsOrdered, CONVERT(bigint, 0) AS UnitsReceived
    FROM dbo.FactPurchaseOrderSent
    WHERE SentDate >= @StartDate AND SentDate < @EndDate
    UNION ALL
    SELECT ReceivedDate, CAST(NULL AS varchar(10)), PurchaseOrderNo, 0, QuantityReceived
    FROM dbo.FactPurchaseOrderReceived
    WHERE ReceivedDate >= @StartDate AND ReceivedDate < @EndDate
)
SELECT CASE WHEN GROUPING(d.CalendarDate) = 0 THEN 'Daily'
            WHEN GROUPING(d.WeekStart) = 0 THEN 'Weekly'
            ELSE 'Four-week total' END AS PeriodType,
       COALESCE(d.CalendarDate, d.WeekStart, @StartDate) AS PeriodStart,
       CASE WHEN GROUPING(d.CalendarDate) = 0 THEN d.CalendarDate
            WHEN GROUPING(d.WeekStart) = 0 THEN DATEADD(day, 6, d.WeekStart)
            ELSE DATEADD(day, -1, @EndDate) END AS PeriodEnd,
       COUNT(DISTINCT m.SentOrderNo) AS OrdersSent,
       COUNT(m.SentOrderNo) AS SentLines,
       COALESCE(SUM(m.UnitsOrdered), 0) AS UnitsOrdered,
       COUNT(DISTINCT m.ReceivedOrderNo) AS OrdersWithReceiptRecords,
       COUNT(DISTINCT CASE WHEN m.UnitsReceived > 0 THEN m.ReceivedOrderNo END) AS OrdersWithPositiveReceipts,
       COUNT(m.ReceivedOrderNo) AS ReceiptLines,
       COALESCE(SUM(m.UnitsReceived), 0) AS UnitsReceived
FROM dbo.DimDate AS d
LEFT JOIN Movements AS m ON m.ActivityDate = d.CalendarDate
WHERE d.CalendarDate >= @StartDate AND d.CalendarDate < @EndDate
GROUP BY GROUPING SETS ((d.CalendarDate), (d.WeekStart), ())
ORDER BY GROUPING(d.CalendarDate) DESC, GROUPING(d.WeekStart) DESC, PeriodStart;
GO

-- R5. Supplier receipt quantities and performance by month.
DECLARE @AsOfDate date = (SELECT MAX(SnapshotDate) FROM dbo.FactDailyStockSnapshot);

SELECT CASE WHEN GROUPING(d.MonthStart) = 1 THEN 'Supplier total'
            WHEN GROUPING(s.SupplierID) = 1 THEN 'Month total'
            ELSE 'Supplier and month' END AS GroupBy,
       d.MonthStart, d.MonthName, s.SupplierID, s.SupplierName,
       COUNT(DISTINCT r.PurchaseOrderNo) AS OrdersWithReceiptRecords,
       COUNT(*) AS ReceiptLines,
       SUM(CONVERT(bigint, r.QuantityOrdered)) AS UnitsOrdered,
       SUM(CONVERT(bigint, r.QuantityReceived)) AS UnitsReceived,
       SUM(CONVERT(bigint, r.QuantityShortfall)) AS UnitShortfall,
       CAST(100.0 * SUM(CONVERT(bigint, r.QuantityReceived))
           / NULLIF(SUM(CONVERT(bigint, r.QuantityOrdered)), 0) AS decimal(5,1)) AS FillRatePercent,
       CAST(AVG(CONVERT(decimal(10,2), r.LeadTimeDays)) AS decimal(10,2)) AS AvgLeadTimeDays,
       SUM(CASE WHEN r.QuantityReceived = 0 THEN 1 ELSE 0 END) AS ZeroQuantityReceipts
FROM dbo.FactPurchaseOrderReceived AS r
JOIN dbo.DimDate AS d ON d.CalendarDate = r.ReceivedDate
JOIN dbo.DimSupplier AS s ON s.SupplierKey = r.SupplierKey
WHERE r.ReceivedDate <= @AsOfDate
GROUP BY GROUPING SETS (
    (d.MonthStart, d.MonthName, s.SupplierID, s.SupplierName),
    (d.MonthStart, d.MonthName),
    (s.SupplierID, s.SupplierName)
)
ORDER BY GROUPING(s.SupplierID) DESC, GROUPING(d.MonthStart) DESC, d.MonthStart, s.SupplierID;
GO
