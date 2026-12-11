# ABC Inventory Warehouse

SQL Server warehouse for purchase orders sent, goods received, and daily stock. The client-supplied sample was exported from SQL Server, verified on Apache HDFS, and processed with Apache Pig in MapReduce mode on Hortonworks Data Platform (HDP) 3.0.1.

## Start here

- [Final written report](ABC-Inventory-Data-Warehouse-Report.pdf) covers the numbered design, SQL Server, and HDP requirements. It includes the three star schemas and explains the steps, choices, and results shown in the test screenshots.
- [Client warehouse SQL](hdp/ABC-Client-Dataset-Load.sql) creates `ABCInventoryDW_Client`, loads the supplied sample, defines primary and foreign keys, runs the five inventory reports, and checks counts, quantities, and receipt matching.
- [Star-schema diagrams](ABC-Star-Schema-Diagrams.pdf) show the three fact tables and their dimensions.
- [Implementation and run instructions](hdp/START-HERE.md) cover SQL Server, the CSV export, HDFS, and Pig. [Windows Docker setup](hdp/DOCKER-SANDBOX.md) shows the sandbox startup used in the verified run.
- [Verification summary](hdp/HDP-VERIFICATION.md), [full run log](hdp/evidence/ABC-HDP-Pig-Verified.log), and [final screenshot](hdp/evidence/HDP-Pig-Verification.png) document the completed run.
- [Verified handover ZIP](hdp/ABC-Client-HDP-Pig-Verified.zip) contains the client SQL, exported CSVs, scripts, actual output files, and verification evidence.

## Warehouse design

| Fact table | Grain | Dimensions | Main measure |
| --- | --- | --- | --- |
| `FactPurchaseOrderSent` | One line per purchase order sent | Sent date, product, supplier | Units ordered |
| `FactPurchaseOrderReceived` | One line per recorded receipt | Received date, product, supplier, location | Units received |
| `FactDailyStockSnapshot` | One day per product and location | Snapshot date, product, designated supplier, location | Units on hand and reference minimum stock level |

The date dimension supplies week and month groupings. The product dimension supplies SKU, product name, brand, and product type. The shared dimensions let managers use the same categories across inventory reports. Stock on hand is a snapshot, so stock totals should be compared by date.

The warehouse reports cover daily stock, weekly low stock, stock by brand, product type or supplier, daily and weekly orders sent and received, and monthly receipts by supplier.

## How the HDP test works

1. [Export from SQL Server](hdp/Export-ABCWarehouse.ps1). The [verified export](hdp/abc-csv-client) contains seven CSVs and a manifest.
2. [Upload to HDFS](hdp/01-upload-abc-hdfs.sh) and read each file back for a byte-for-byte comparison with the export.
3. [Run Pig Latin](hdp/02-inventory-analysis.pig). Typed `LOAD` statements define the CSV schemas. Pig joins receipts to suppliers, groups and sums quantities, filters low stock, and saves five outputs to HDFS.
4. [Verify the outputs](hdp/03-run-hdp-pig.sh) against the independently calculated [expected TSVs](hdp/expected). The [observed TSVs](hdp/evidence/actual) come from the completed HDP run.

| Verified result | Value |
| --- | ---: |
| CSV files matching after HDFS readback | 7 |
| Data rows across the warehouse tables | 4,736 |
| Units ordered | 5,204 |
| Units received | 4,628 |
| SKUs at or below minimum on 25 October 2026 | 20 |
| Pig outputs matching the independent calculations | 5 of 5 |

The source sample supplies no warehouse location IDs, so the warehouse uses one `UNSPECIFIED` location. Historical stock comparisons use the minimum levels supplied in the product file. October results reflect the supplied data through 25 October 2026.
## SSMS screenshot tests

The report's SSMS screenshots use the `ABCInventoryDW` test database. The [SQL Server test script](hdp/evidence/ABC-Inventory-Warehouse-SSMS-Test.sql) creates this fixture and runs the primary and foreign key tests. The HDFS and Pig evidence uses the client sample from `ABCInventoryDW_Client`.
