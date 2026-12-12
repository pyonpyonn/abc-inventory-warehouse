USE master;
GO

IF DB_ID(N'ABCInventoryDW') IS NULL
    CREATE DATABASE ABCInventoryDW;
GO

USE ABCInventoryDW;
GO

SET NOCOUNT ON;
IF DB_NAME() <> N'ABCInventoryDW'
    THROW 50001, 'Could not select ABCInventoryDW.', 1;

SELECT DB_NAME() AS CurrentDatabase;
