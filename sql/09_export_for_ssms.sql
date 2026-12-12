USE [ABCInventoryDW];
GO

-- Run with Results to File. Pass the resulting .rpt to Export-ABCWarehouse.ps1.
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;

DECLARE @Payload nvarchar(max);
BEGIN TRY
    BEGIN TRANSACTION;
    SET @Payload = (
        SELECT DB_NAME() AS [database],
               CONVERT(varchar(33), SYSUTCDATETIME(), 126) + 'Z' AS exportedAtUtc,
               JSON_QUERY((SELECT * FROM dbo.DimDate ORDER BY CalendarDate
                           FOR JSON PATH, INCLUDE_NULL_VALUES)) AS DimDate,
               JSON_QUERY((SELECT * FROM dbo.DimProduct ORDER BY ProductKey
                           FOR JSON PATH, INCLUDE_NULL_VALUES)) AS DimProduct,
               JSON_QUERY((SELECT * FROM dbo.DimSupplier ORDER BY SupplierKey
                           FOR JSON PATH, INCLUDE_NULL_VALUES)) AS DimSupplier,
               JSON_QUERY((SELECT * FROM dbo.DimLocation ORDER BY LocationKey
                           FOR JSON PATH, INCLUDE_NULL_VALUES)) AS DimLocation,
               JSON_QUERY((SELECT * FROM dbo.FactPurchaseOrderSent ORDER BY PurchaseOrderNo, OrderLineNo
                           FOR JSON PATH, INCLUDE_NULL_VALUES)) AS FactPurchaseOrderSent,
               JSON_QUERY((SELECT * FROM dbo.FactPurchaseOrderReceived ORDER BY PurchaseOrderNo, OrderLineNo
                           FOR JSON PATH, INCLUDE_NULL_VALUES)) AS FactPurchaseOrderReceived,
               JSON_QUERY((SELECT * FROM dbo.FactDailyStockSnapshot ORDER BY SnapshotDate, ProductKey, LocationKey
                           FOR JSON PATH, INCLUDE_NULL_VALUES)) AS FactDailyStockSnapshot
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;
    THROW;
END CATCH;

DECLARE @Bytes varbinary(max) = CONVERT(varbinary(max), @Payload);
DECLARE @Encoded varchar(max) = (SELECT @Bytes FOR XML PATH(''), BINARY BASE64);

-- Bound each row so SSMS can save the complete export using its text width limit.
;WITH Chunks AS (
    SELECT 1 AS Position
    UNION ALL
    SELECT Position + 192
    FROM Chunks
    WHERE Position + 192 <= LEN(@Encoded)
)
SELECT CONVERT(varchar(205),
    CONCAT('ABC:', RIGHT('00000000' + CONVERT(varchar(10), Position), 8), ':', SUBSTRING(@Encoded, Position, 192))
) AS WarehouseExport
FROM Chunks
ORDER BY Position
OPTION (MAXRECURSION 0);
