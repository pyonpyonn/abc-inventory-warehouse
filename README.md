# ABC Inventory Warehouse

A SQL Server inventory warehouse with a verified Apache Spark ingestion demo. The demo follows purchase orders sent, goods received, and end-of-day stock by product and location.

## Start here

- [Project report](ABC-Inventory-Warehouse-Report.pdf) contains the SQL Server screenshots, tests, and Spark reconciliation.
- [Star-schema diagrams](ABC-Star-Schema-Diagrams.pdf) show the three fact tables and their dimensions.
- [Run instructions](START-HERE.md) cover SQL Server, CSV export, and Spark ingestion.
- [Handover ZIP](ABC-Inventory-Warehouse-Handover.zip) packages the reproducible demo and its evidence.

## Reproduce the demo

1. Run [the full warehouse script](ABC-Inventory-Warehouse.sql) in SSMS to create and test the sample warehouse. Use [the reports-only script](ABC-Inventory-Warehouse-Reports.sql) to rerun the five reports.
2. Use [the export script](Export-ABCWarehouse.ps1) to produce the seven CSVs and their manifest.
3. Run [the Spark notebook](ABC-Spark-Ingestion-Demo.ipynb) in Colab for the embedded demo export, or use [the ingestion script](ingest_abc_spark.py) in a Linux Spark environment with the exported CSVs.

The completed run matched all **134 fictional records across seven tables** between [the CSV export](abc-csv-demo) and [the Parquet output](abc-parquet-demo). [The Spark log](spark-ingestion.log) records matching November supplier totals.

The client-data run requires the Vend export, source mapping, and confirmation of the target platform.
