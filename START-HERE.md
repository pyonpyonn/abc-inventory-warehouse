# ABC Inventory Warehouse

## Completed demonstration

Start with ABC-Inventory-Warehouse-Report.pdf. The demonstration ran from SQL Server through CSV export and Apache Spark ingestion in a Linux Colab runtime. All 134 rows across the seven tables matched the SQL export when the Parquet files were independently read back. The client Vend dataset and deployment target remain to be confirmed.

- abc-csv-demo contains the seven SQL Server CSV exports and manifest.json.
- abc-parquet-demo contains the seven Parquet datasets and validated-export.json.
- spark-ingestion.log captures the completed Spark run, including the November receipt totals.
- ABC-Spark-Ingestion-Demo.ipynb reproduces the Spark run on the embedded fictional SQL Server export.

## SQL Server demo

ABC-Inventory-Warehouse.sql contains the original SQL Server schema, fictional records, five reports and integrity tests. It has already been exercised in SSMS. For a fresh demo run, use an empty development database. You can also rerun the full script on the populated demo database. It creates missing tables, then skips the fictional data load if any warehouse table already contains rows.

The demo has 31 dates, 2 products, 2 suppliers, 2 locations, 3 sent purchase order lines, 4 receipt lines, and 90 daily stock snapshots. The samples cover November 2026 with an as-of date of 1 December 2026.

For a separate table-and-key screenshot, highlight only the two SELECT statements at the end of Section 3. Start at SELECT name AS TableName and end at the last GO before Section 4. The two grids list the seven tables and their primary and foreign keys. Keep this with the report and constraint evidence.

## Export the demo from your PC

Extract the whole ZIP into one folder. Open Windows PowerShell in that folder and run:

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Export-ABCWarehouse.ps1 -OutputDirectory .\abc-csv-demo

The execution-policy setting applies to the child PowerShell process. The script reads only ABCInventoryDW on localhost\SQLEXPRESS using your Windows login. It creates seven UTF-8 CSVs and a count and SHA-256 manifest. A complete export always includes manifest.json. Use a new directory if repeating the export. The exporter holds a serializable read transaction and is intended for a controlled demo or quiet extraction window. Schedule an agreed consistent snapshot for production use.

## Ingest the export in Apache Spark

Apache Spark is the example platform. Confirm the client's actual runtime and access before deployment. For a local demonstration, run the command below from the extracted folder after setting up an Apache Spark environment with PySpark and a supported JDK. See https://spark.apache.org/docs/latest/api/python/getting_started/install.html for current prerequisites.

    spark-submit --master local[2] ingest_abc_spark.py abc-csv-demo abc-parquet-demo

The example accepts local paths. On a managed cluster, stage the CSVs and manifest in storage accessible to the Spark workers and adapt the path and publication code to that platform. Use a new output directory for each run. Treat a result as complete once validated-export.json exists and the logs show the seven CSV-to-Parquet row counts matched.

The completed Spark run returned 110 units for London Audio Supply and 15 units for Tech Parts UK in November 2026. These totals match the SQL Server report.

## Complete the client data run

Obtain a Vend export and its field definitions for products, suppliers, orders sent, receipt lines, warehouse locations, and stock balances or movements. Confirm historical low-stock thresholds, designated supplier rules, date boundaries and the target Big Data platform. The fictional load in Section 4 is for development only. Load confirmed Vend fields into staging and map them to the warehouse in a separate deployment. Reconcile source and warehouse figures before the client export.
