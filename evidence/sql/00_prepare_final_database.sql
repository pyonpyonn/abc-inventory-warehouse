USE [master];
GO

SET NOCOUNT ON;
SET LOCK_TIMEOUT 5000;

IF @@TRANCOUNT > 0 OR (2 & @@OPTIONS) = 2
    THROW 50100, 'Open a new SSMS query with no transaction and run this script again.', 1;

IF COL_LENGTH(N'ABCInventoryDW_Revised.dbo.FactPurchaseOrderReceived', N'LeadTimeDays') IS NULL
    THROW 50101, 'The tested revised warehouse was not found. No database was changed.', 1;

IF DB_ID(N'ABCInventoryDW') IS NOT NULL
   AND COL_LENGTH(N'ABCInventoryDW.dbo.FactPurchaseOrderReceived', N'ReceiptNo') IS NULL
    THROW 50102, 'ABCInventoryDW does not match the old fixture. No database was changed.', 1;

IF DB_ID(N'ABCInventoryDW') IS NOT NULL AND DB_ID(N'ABCInventoryDW_Legacy') IS NOT NULL
    THROW 50103, 'The archive name is already in use. No database was changed.', 1;

DECLARE @ArchivedFixture bit = 0;

BEGIN TRY
    IF DB_ID(N'ABCInventoryDW') IS NOT NULL
    BEGIN
        ALTER DATABASE [ABCInventoryDW] MODIFY NAME = [ABCInventoryDW_Legacy];
        SET @ArchivedFixture = 1;
    END;

    EXEC (N'CREATE DATABASE [ABCInventoryDW_FinalBuild];');
    EXEC (N'ALTER DATABASE [ABCInventoryDW_FinalBuild] MODIFY NAME = [ABCInventoryDW];');
END TRY
BEGIN CATCH
    IF @ArchivedFixture = 1 AND DB_ID(N'ABCInventoryDW') IS NULL
        ALTER DATABASE [ABCInventoryDW_Legacy] MODIFY NAME = [ABCInventoryDW];
    THROW;
END CATCH;

EXEC (N'USE [ABCInventoryDW];
SELECT DB_NAME() AS CurrentDatabase,
       CASE WHEN DB_ID(N''ABCInventoryDW_Legacy'') IS NULL THEN ''No old fixture existed''
            ELSE ''Old fixture preserved'' END AS LegacyStatus,
       ''Revised warehouse preserved'' AS RevisedStatus;');
