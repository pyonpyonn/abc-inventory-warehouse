USE [ABCInventoryDW];
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF DB_NAME() <> N'ABCInventoryDW'
    THROW 50003, 'Select ABCInventoryDW before running this script.', 1;

BEGIN TRANSACTION;

-- One line of a purchase order as sent to a supplier.
CREATE TABLE dbo.FactPurchaseOrderSent (
    PurchaseOrderNo varchar(10) NOT NULL,
    OrderLineNo smallint NOT NULL,
    SentDate date NOT NULL,
    ProductKey int NOT NULL,
    SupplierKey int NOT NULL,
    QuantityOrdered int NOT NULL,
    UnitCost decimal(10,2) NOT NULL,
    OrderedValue AS (QuantityOrdered * UnitCost) PERSISTED
);

-- One receipt record per purchase order line in the supplied extract.
CREATE TABLE dbo.FactPurchaseOrderReceived (
    PurchaseOrderNo varchar(10) NOT NULL,
    OrderLineNo smallint NOT NULL,
    ReceivedDate date NOT NULL,
    SentDate date NOT NULL,
    ProductKey int NOT NULL,
    SupplierKey int NOT NULL,
    LocationKey int NOT NULL,
    QuantityOrdered int NOT NULL,
    QuantityReceived int NOT NULL,
    QuantityShortfall AS (QuantityOrdered - QuantityReceived) PERSISTED,
    LeadTimeDays AS (DATEDIFF(day, SentDate, ReceivedDate)) PERSISTED
);

-- One end-of-day stock balance per product and stock location.
CREATE TABLE dbo.FactDailyStockSnapshot (
    SnapshotDate date NOT NULL,
    ProductKey int NOT NULL,
    LocationKey int NOT NULL,
    SupplierKey int NOT NULL,
    QuantityOnHand int NOT NULL,
    MinimumStockLevel int NOT NULL,
    IsAtOrBelowMinimum AS (
        CONVERT(tinyint, CASE WHEN QuantityOnHand <= MinimumStockLevel THEN 1 ELSE 0 END)
    ) PERSISTED
);

COMMIT TRANSACTION;

SELECT t.name AS TableName, c.name AS ColumnName,
       TYPE_NAME(c.user_type_id) AS DataType,
       c.is_computed AS IsComputed, cc.is_persisted AS IsPersisted,
       cc.definition AS ComputedExpression
FROM sys.tables AS t
JOIN sys.columns AS c ON c.object_id = t.object_id
LEFT JOIN sys.computed_columns AS cc
    ON cc.object_id = c.object_id AND cc.column_id = c.column_id
WHERE t.schema_id = SCHEMA_ID(N'dbo')
  AND t.name IN (N'FactPurchaseOrderSent', N'FactPurchaseOrderReceived', N'FactDailyStockSnapshot')
ORDER BY t.name, c.column_id;
