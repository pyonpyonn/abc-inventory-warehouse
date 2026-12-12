USE [ABCInventoryDW];
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF DB_NAME() <> N'ABCInventoryDW'
    THROW 50002, 'Select ABCInventoryDW before running this script.', 1;

BEGIN TRANSACTION;

CREATE TABLE dbo.DimDate (
    CalendarDate date NOT NULL,
    DayOfWeek tinyint NOT NULL,
    DayName varchar(10) NOT NULL,
    WeekStart date NOT NULL,
    WeekNumber tinyint NOT NULL,
    MonthStart date NOT NULL,
    MonthNumber tinyint NOT NULL,
    MonthName varchar(10) NOT NULL,
    Quarter tinyint NOT NULL,
    Year smallint NOT NULL,
    IsWeekend bit NOT NULL
);

CREATE TABLE dbo.DimProduct (
    ProductKey int IDENTITY(1,1) NOT NULL,
    ProductSKU varchar(20) NOT NULL,
    ProductName nvarchar(150) NOT NULL,
    ProductType nvarchar(50) NOT NULL,
    Brand nvarchar(50) NOT NULL,
    CostPrice decimal(10,2) NOT NULL,
    RetailPrice decimal(10,2) NOT NULL,
    MinimumStockLevel int NOT NULL,
    DateCreated date NOT NULL,
    DateDiscontinued date NULL,
    IsActive bit NOT NULL
);

CREATE TABLE dbo.DimSupplier (
    SupplierKey int IDENTITY(1,1) NOT NULL,
    SupplierID varchar(10) NOT NULL,
    SupplierName nvarchar(150) NOT NULL,
    ContactName nvarchar(100) NOT NULL,
    Phone varchar(30) NOT NULL,
    Email varchar(150) NOT NULL,
    AddressLine1 nvarchar(150) NOT NULL,
    City nvarchar(50) NOT NULL,
    PostCode varchar(15) NOT NULL,
    Country nvarchar(50) NOT NULL
);

CREATE TABLE dbo.DimLocation (
    LocationKey int NOT NULL,
    LocationCode varchar(20) NOT NULL,
    LocationName nvarchar(100) NOT NULL
);

COMMIT TRANSACTION;

SELECT TABLE_NAME AS TableName, COLUMN_NAME AS ColumnName,
       DATA_TYPE AS DataType, CHARACTER_MAXIMUM_LENGTH AS MaxLength,
       NUMERIC_PRECISION AS NumericPrecision, NUMERIC_SCALE AS NumericScale,
       IS_NULLABLE AS IsNullable
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = N'dbo'
  AND TABLE_NAME IN (N'DimDate', N'DimProduct', N'DimSupplier', N'DimLocation')
ORDER BY TABLE_NAME, ORDINAL_POSITION;
