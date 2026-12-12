# Reproduce the ABC warehouse

Requirements: SQL Server Express 2017 or later, SQL Server Management Studio, Windows PowerShell, Python 3, Docker Desktop in Linux-container mode and the Hortonworks HDP 3.0.1 sandbox. The verified setup is documented in [HDP sandbox setup](hdp/DOCKER-SANDBOX.md).

## SQL Server

1. Place the five `data/source/*.csv` files in a directory readable by the SQL Server service account. The default path in `sql/06_load_staging_and_transform.sql` is `C:\ABCData\`; set `@SourceFolder` if you choose a different directory. Keep the final backslash.
2. Open SQL Server Management Studio and connect to your SQL Server Express instance (the tested server was `localhost\SQLEXPRESS`). Run scripts `01`–`04` in numerical order to create a fresh `ABCInventoryDW`, its tables and constraints. Script 01 creates the database if absent. If the database name is already in use, verify its contents before installing. The local archival transition used during testing is retained in `evidence/sql/00_prepare_final_database.sql` for evidence. It is specific to that installation and unnecessary for a fresh database.
3. Run `05_structure_tests.sql`; four controlled invalid inserts must report PASS.
4. Run `06_load_staging_and_transform.sql`; the five staging and seven warehouse row-count checks must report PASS, with 4,736 warehouse rows. A repeat run verifies the existing load.
5. Run `07_reporting_queries.sql`. R1–R5 are reported relative to the latest loaded snapshot, 25 October 2026.
6. Run `08_reconciliation_checks.sql`. All 28 checks must pass.

## Export

Open PowerShell in the repository root. Run the exporter using an unused output directory:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Export-ABCWarehouse.ps1 -OutputDirectory .\abc-csv-export
```

If using the SSMS export route that was verified during coursework, open `sql/09_export_for_ssms.sql`, select Results to File (`Ctrl+Shift+F`), execute and save `abc-final-sql-export.rpt` in the repository root. Then run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Export-ABCWarehouse.ps1 -SsmsReport .\abc-final-sql-export.rpt -OutputDirectory .\abc-csv-export
```

One export directory is created with seven files and `manifest.json`. `data/export` contains the already verified final export for convenient reproduction of the HDFS/Pig analysis.

```powershell
Get-ChildItem .\abc-csv-export
Get-Content .\abc-csv-export\FactPurchaseOrderSent.csv -TotalCount 5
```

## HDFS and Pig

With Docker Desktop running, follow [the HDP setup](hdp/DOCKER-SANDBOX.md) for the first container startup. In PowerShell at the repository root:

```powershell
python .\hdp\make_expected.py
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\hdp\Invoke-ABC-HdfsUpload.ps1 -ExportDirectory .\abc-csv-export
```

To use the checked-in final export, substitute `-ExportDirectory .\data\export`. The script waits for HDFS to leave safe mode and verifies all seven files byte for byte. Existing identical files are reused.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\hdp\Invoke-ABC-Pig.ps1
```

Check progress using the same script with `-Status`:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\hdp\Invoke-ABC-Pig.ps1 -Status
```

The run is complete when `PIG_EXIT=0` and all seven output comparisons pass. The status command copies the new log and actual result files into `hdp/evidence/pig-<run-id>/`. Compare with [the recorded final verification](hdp/HDP-VERIFICATION.md).
