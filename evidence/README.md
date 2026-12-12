# Evidence index

The screenshots show the final database and HDFS/Pig implementation. Some captures are cropped to the relevant command and output areas. Selected SSMS account cells are obscured. The original SQL and Pig commands and actual results are also recorded as source files and logs.

| Screenshot | Report section |
| --- | --- |
| 01-database.png | 3.1 Database creation |
| 02-dimensions.png | 3.2 Dimension tables |
| 03-facts.png | 3.3 Fact tables |
| 04-constraints.png | 3.4 Keys and constraints |
| 05-structure-tests.png | 3.5 Four invalid-insert tests |
| 06-population.png | 4.1 Source import and row counts |
| 07-r1-stock.png | 4.1 R1 rolling-month daily stock |
| 08-r2-low-stock.png | 4.1 R2 weekly low-stock analysis |
| 09-r3-stock-groups.png | 4.1 R3 brand, type and supplier stock |
| 10-r4-order-movements.png | 4.1 R4 daily and weekly movements |
| 11-r5-supplier-month.png | 4.1 R5 receipt quantities and performance |
| 12-reconciliation.png | 4.1 Twenty-eight reconciliation checks |
| 13-sql-export.png | 4.2 Final CSV export |
| 14-hdfs-upload.png | 4.3 HDFS upload and byte comparison |
| 15-pig-start.png | 4.5 HDP and YARN start |
| 16-pig-mapreduce.png | 4.5 MapReduce execution |
| 17-pig-results.png | 4.5 Pig results and readback |
| 18-pig-final.png | 4.6 Complete passing run |

The [full Pig run log](../hdp/evidence/ABC-Pig-Run.log) contains the actual `DESCRIBE` outputs, all seven sets of results, the `_SUCCESS` listings, `fsck` and `DUMP` results. The [actual CSV export manifest](../data/export/manifest.json) identifies the canonical SQL database.
