USE [ABCInventoryDW];
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF DB_NAME() <> N'ABCInventoryDW'
    THROW 50004, 'Select ABCInventoryDW before running this script.', 1;

BEGIN TRANSACTION;

ALTER TABLE dbo.DimDate ADD CONSTRAINT PK_DimDate PRIMARY KEY (CalendarDate);

ALTER TABLE dbo.DimProduct ADD
    CONSTRAINT PK_DimProduct PRIMARY KEY (ProductKey),
    CONSTRAINT UQ_DimProduct_ProductSKU UNIQUE (ProductSKU);

ALTER TABLE dbo.DimSupplier ADD
    CONSTRAINT PK_DimSupplier PRIMARY KEY (SupplierKey),
    CONSTRAINT UQ_DimSupplier_SupplierID UNIQUE (SupplierID);

ALTER TABLE dbo.DimLocation ADD
    CONSTRAINT PK_DimLocation PRIMARY KEY (LocationKey),
    CONSTRAINT UQ_DimLocation_LocationCode UNIQUE (LocationCode);

ALTER TABLE dbo.FactPurchaseOrderSent WITH CHECK ADD
    CONSTRAINT PK_FactPurchaseOrderSent PRIMARY KEY (PurchaseOrderNo, OrderLineNo),
    CONSTRAINT FK_FactPurchaseOrderSent_SentDate FOREIGN KEY (SentDate) REFERENCES dbo.DimDate (CalendarDate),
    CONSTRAINT FK_FactPurchaseOrderSent_Product FOREIGN KEY (ProductKey) REFERENCES dbo.DimProduct (ProductKey),
    CONSTRAINT FK_FactPurchaseOrderSent_Supplier FOREIGN KEY (SupplierKey) REFERENCES dbo.DimSupplier (SupplierKey),
    CONSTRAINT CK_FactPurchaseOrderSent_QuantityOrdered CHECK (QuantityOrdered > 0),
    CONSTRAINT CK_FactPurchaseOrderSent_UnitCost CHECK (UnitCost >= 0);

ALTER TABLE dbo.FactPurchaseOrderReceived WITH CHECK ADD
    CONSTRAINT PK_FactPurchaseOrderReceived PRIMARY KEY (PurchaseOrderNo, OrderLineNo),
    CONSTRAINT FK_FactPurchaseOrderReceived_ReceivedDate FOREIGN KEY (ReceivedDate) REFERENCES dbo.DimDate (CalendarDate),
    CONSTRAINT FK_FactPurchaseOrderReceived_SentDate FOREIGN KEY (SentDate) REFERENCES dbo.DimDate (CalendarDate),
    CONSTRAINT FK_FactPurchaseOrderReceived_Product FOREIGN KEY (ProductKey) REFERENCES dbo.DimProduct (ProductKey),
    CONSTRAINT FK_FactPurchaseOrderReceived_Supplier FOREIGN KEY (SupplierKey) REFERENCES dbo.DimSupplier (SupplierKey),
    CONSTRAINT FK_FactPurchaseOrderReceived_Location FOREIGN KEY (LocationKey) REFERENCES dbo.DimLocation (LocationKey),
    CONSTRAINT CK_FactPurchaseOrderReceived_QuantityOrdered CHECK (QuantityOrdered > 0),
    CONSTRAINT CK_FactPurchaseOrderReceived_QuantityReceived CHECK (QuantityReceived >= 0),
    CONSTRAINT CK_FactPurchaseOrderReceived_NoOverReceipt CHECK (QuantityReceived <= QuantityOrdered),
    CONSTRAINT CK_FactPurchaseOrderReceived_DateOrder CHECK (ReceivedDate >= SentDate);

ALTER TABLE dbo.FactDailyStockSnapshot WITH CHECK ADD
    CONSTRAINT PK_FactDailyStockSnapshot PRIMARY KEY (SnapshotDate, ProductKey, LocationKey),
    CONSTRAINT FK_FactDailyStockSnapshot_SnapshotDate FOREIGN KEY (SnapshotDate) REFERENCES dbo.DimDate (CalendarDate),
    CONSTRAINT FK_FactDailyStockSnapshot_Product FOREIGN KEY (ProductKey) REFERENCES dbo.DimProduct (ProductKey),
    CONSTRAINT FK_FactDailyStockSnapshot_Location FOREIGN KEY (LocationKey) REFERENCES dbo.DimLocation (LocationKey),
    CONSTRAINT FK_FactDailyStockSnapshot_Supplier FOREIGN KEY (SupplierKey) REFERENCES dbo.DimSupplier (SupplierKey),
    CONSTRAINT CK_FactDailyStockSnapshot_QuantityOnHand CHECK (QuantityOnHand >= 0);

COMMIT TRANSACTION;

SELECT t.name AS TableName, tc.CONSTRAINT_NAME AS ConstraintName,
       tc.CONSTRAINT_TYPE AS ConstraintType,
       COALESCE(parent_col.name, kcu.COLUMN_NAME) AS KeyColumn,
       referenced_table.name AS ReferencedTable,
       referenced_col.name AS ReferencedColumn,
       checks.definition AS CheckExpression
FROM INFORMATION_SCHEMA.TABLE_CONSTRAINTS AS tc
JOIN sys.tables AS t ON t.name = tc.TABLE_NAME AND t.schema_id = SCHEMA_ID(tc.TABLE_SCHEMA)
LEFT JOIN sys.foreign_keys AS fk ON fk.parent_object_id = t.object_id AND fk.name = tc.CONSTRAINT_NAME
LEFT JOIN sys.foreign_key_columns AS fkc ON fkc.constraint_object_id = fk.object_id
LEFT JOIN sys.columns AS parent_col
    ON parent_col.object_id = t.object_id AND parent_col.column_id = fkc.parent_column_id
LEFT JOIN sys.tables AS referenced_table ON referenced_table.object_id = fkc.referenced_object_id
LEFT JOIN sys.columns AS referenced_col
    ON referenced_col.object_id = fkc.referenced_object_id AND referenced_col.column_id = fkc.referenced_column_id
LEFT JOIN sys.check_constraints AS checks
    ON checks.parent_object_id = t.object_id AND checks.name = tc.CONSTRAINT_NAME
LEFT JOIN INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS kcu
    ON kcu.CONSTRAINT_SCHEMA = tc.CONSTRAINT_SCHEMA AND kcu.CONSTRAINT_NAME = tc.CONSTRAINT_NAME
    AND tc.CONSTRAINT_TYPE IN (N'PRIMARY KEY', N'UNIQUE')
WHERE tc.TABLE_SCHEMA = N'dbo'
  AND t.name IN (N'DimDate', N'DimProduct', N'DimSupplier', N'DimLocation',
                 N'FactPurchaseOrderSent', N'FactPurchaseOrderReceived', N'FactDailyStockSnapshot')
ORDER BY t.name, tc.CONSTRAINT_NAME, COALESCE(fkc.constraint_column_id, kcu.ORDINAL_POSITION);
