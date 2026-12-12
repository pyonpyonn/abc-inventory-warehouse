# ABC Inventory Data Warehouse

Dimensional modelling, relational implementation in Microsoft SQL Server, and a verified HDFS and Apache Pig migration of the provided inventory sample. The final warehouse database is `ABCInventoryDW`. The final Hadoop run was completed on **12 December 2026** using HDP 3.0.1, Hadoop 3.1.1 and Apache Pig 0.16 in MapReduce mode on YARN.

## Coursework report

- [PDF report](report/ABC-Inventory-Warehouse-Final.pdf) — numbered sections, dimensional model, SQL and HDFS/Pig evidence, references and complete SQL/Pig appendices.
- [Editable Word report](report/ABC-Inventory-Warehouse-Final.docx).
- [Getting started](START-HERE.md), [HDP sandbox setup](hdp/DOCKER-SANDBOX.md) and [final verification](hdp/HDP-VERIFICATION.md).

Student identity details have been omitted. The reflective conclusion is marked for the student to review and personalise before submission.

## Dimensional design

| Fact | Grain | Dimensions |
| --- | --- | --- |
| FactPurchaseOrderSent | One sent purchase order line | Date (Sent Date), Product, Supplier |
| FactPurchaseOrderReceived | One received purchase order line | Date (Sent Date and Received Date), Product, Supplier, Location |
| FactDailyStockSnapshot | One product, location and date | Date (Snapshot Date), Product, Supplier, Location |

The location dimension uses `UNSPECIFIED` because the extract has no location identifiers. Stock balances are semi-additive over time. All three stars use conformed dimensions. The two order facts retain their PO line identifiers.

- [Sent orders star](diagrams/01-purchase-orders-sent.svg)
- [Received orders star](diagrams/02-purchase-orders-received.svg)
- [Daily stock star](diagrams/03-daily-stock-snapshot.svg)
- [Dimensional bus matrix](diagrams/dimensional-bus-matrix.md)

## Implementation

1. [SQL scripts](sql/) create the database, define dimension and fact tables, add integrity constraints, test invalid inserts, load the staging data, run R1–R5 and perform reconciliation. Script 09 exports the warehouse through SSMS.
2. [Original five sample CSV files](data/source/) provide the staging data. [Final SQL export](data/export/) contains seven CSV files and the SHA-256 manifest.
3. [PowerShell exporter](Export-ABCWarehouse.ps1) creates quoted UTF-8 CSV and a manifest from SQL Server or a validated SSMS Results to File report.
4. [HDFS and Pig scripts](hdp/) verify the exported CSVs against HDFS, declare typed Pig relations, analyse the warehouse, store the results and compare them against independent Python computations from the source CSVs.
5. [Final screenshots](evidence/screenshots/) document the actual SQL Server and HDP runs. [HDFS upload log](hdp/evidence/ABC-HDFS-Upload.log), [Pig run log](hdp/evidence/ABC-Pig-Run.log) and [actual Pig TSV files](hdp/evidence/actual/) retain detailed results.

## Final verification

| Test | Result |
| --- | --- |
| SQL constraint tests | 4 passed |
| SQL staging and warehouse counts | 12 passed |
| SQL reconciliation | 28 passed, 0 failed |
| Warehouse total | 4,736 rows |
| HDFS readback | All seven CSVs identical to the final export |
| Pig comparison | All seven output relations matched source calculations |
| HDFS fsck | HEALTHY |
| Pig exit code | 0 |

The report uses the most recent snapshot date, 25 October 2026. There are 5,204 ordered units and 4,628 received units in the provided sample.
