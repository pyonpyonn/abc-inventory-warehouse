# ABC inventory warehouse migration verification

**Result: PASS.** Ran the client-provided inventory sample through SQL Server, Apache HDFS and Apache Pig on Hortonworks Data Platform Sandbox 3.0.1. Pig ran in MapReduce mode on YARN. The successful run started on 10 December 2026 UTC.

| Check | Observed result |
| --- | --- |
| SQL Server export from ABCInventoryDW_Client | Seven CSV files with 4,736 data rows |
| HDFS storage | All seven files read back and matched the SQL Server export byte for byte |
| Pig execution | All five HDFS outputs contained _SUCCESS markers and matched independently calculated reference results |
| Ordered and received quantities | 5,204 units ordered and 4,628 received |
| Units received by month | August 1,336, September 1,680, October through 25 October 1,612 |
| Stock on 25 October 2026 | 20 SKUs at or below their reference minimum |

See `START-HERE.md` for reproduction steps and `02-inventory-analysis.pig` for the typed load schemas and Pig transformations. The complete run log is `evidence/ABC-HDP-Pig-Verified.log`. It shows the HDFS file listing, the Pig command and job outcomes, the verified data, and the final exit code of zero. The five `evidence/actual/` TSV files reproduce the results printed by the completed run. `evidence/HDP-Pig-Verification.png` shows the final terminal result.

The run wrote its outputs to `hdfs://sandbox-hdp.hortonworks.com:8020/user/root/abc-inventory-client/runs/20261210T212655Z-17462`.

This run covers the supplied sample through 25 October 2026.
