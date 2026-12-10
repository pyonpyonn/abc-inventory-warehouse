# ABC warehouse migration to HDP

This run starts with the client-supplied inventory dataset. It covers the SQL Server load and CSV export, HDFS migration, Pig analysis, and verification. The included abc-csv-client folder is the verified export from the live SQL Server warehouse. Start at section 3 for the first HDP run. Sections 1 and 2 reproduce the SQL Server steps.

The expected TSV files are reference results calculated from the source dataset. The run produces actual evidence on the HDP environment.

## 1. Load the warehouse in SQL Server

Open ABC-Client-Dataset-Load.sql in SSMS and press F5. It creates ABCInventoryDW_Client and loads the supplied inventory records with the five warehouse reports. Look for 11 PASS rows in the last result grid and save a screenshot of the verification queries and output.

## 2. Export the SQL Server tables

From PowerShell in the extracted package folder, run:

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Export-ABCWarehouse.ps1 -Database ABCInventoryDW_Client -OutputDirectory .\abc-csv-client

The output folder should contain seven CSVs and manifest.json. Expect 4,736 rows across the seven warehouse tables. The export includes a date dimension and a location placeholder because the supplied data has no location field. Use a new local export folder if rerunning.

## 3. Run on the Hortonworks cluster

Copy this extracted package and the abc-csv-client folder into the Linux filesystem of your HDP Sandbox or cluster. Open its terminal and run the checks below:

    hdfs getconf -confKey fs.defaultFS
    pig -version

The filesystem should point at an HDFS NameNode. Confirm that HDFS and YARN are running in the sandbox or cluster so that Pig can run in MapReduce mode. If Piggybank is installed outside the usual HDP Pig directories, set PIGGYBANK_JAR to that cluster's compatible local jar.

From the extracted package directory, run:

    set -o pipefail
    bash 03-run-hdp-pig.sh ./abc-csv-client 2>&1 | tee HDP-Pig-Evidence.log

To use an assigned writable directory, supply it after the local CSV folder. For example, supply /user/warehouse_user/abc-inventory-client.

The runner uploads the seven CSVs and reads them back to compare against the export. Pig loads them through declared CSV schemas, counts rows, groups receipt units by supplier and month, and filters low stock. The receiver report includes the 13 recorded zero-quantity rows. The low-stock comparison uses the reference thresholds supplied in Products.csv. All five Pig outputs are stored on HDFS and compared with the independent source calculation.

## 4. Verify the outcome

Keep the actual HDP-Pig-Evidence.log and screenshots of its HDFS listing, Pig commands, results, and final PASS. Expected totals are 5,204 units ordered and 4,628 received. Monthly receipt totals are 1,336 in August, 1,680 in September, and 1,612 through 25 October 2026.
