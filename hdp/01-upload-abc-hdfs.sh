#!/usr/bin/env bash
# Run from the Linux shell of an HDP Sandbox or an HDP cluster.
set -euo pipefail

source_dir="./abc-csv-demo"
destination="abc-inventory/demo-csv"
if [[ $# -ge 1 ]]; then source_dir="$1"; fi
if [[ $# -ge 2 ]]; then destination="$2"; fi

files=(
    DimDate.csv
    DimLocation.csv
    DimProduct.csv
    DimSupplier.csv
    FactDailyStockSnapshot.csv
    FactPurchaseOrderReceived.csv
    FactPurchaseOrderSent.csv
)

for name in "${files[@]}"; do
    if [[ ! -f "$source_dir/$name" ]]; then
        printf 'CSV not found: %s\n' "$source_dir/$name" >&2
        exit 1
    fi
done

filesystem="$(hdfs getconf -confKey fs.defaultFS)"
case "$destination" in
    hdfs://*) ;;
    *://*) printf 'Choose a destination on HDFS.\n' >&2; exit 1 ;;
    *)
        case "$filesystem" in
            hdfs://*) ;;
            *)
                printf 'The active filesystem is %s. Open the HDP shell or supply an HDFS URI.\n' "$filesystem" >&2
                exit 1
                ;;
        esac
        ;;
esac

printf 'Default filesystem: %s\nHDFS destination: %s\n' "$filesystem" "$destination"
hdfs dfs -mkdir -p "$destination"

for name in "${files[@]}"; do
    path="$destination/$name"
    if ! hdfs dfs -test -e "$path"; then
        hdfs dfs -put "$source_dir/$name" "$path"
    fi
    if ! hdfs dfs -cat "$path" | cmp -s "$source_dir/$name" -; then
        printf 'HDFS comparison failed for %s. Check access or use a fresh destination.\n' "$name" >&2
        exit 1
    fi
    printf 'Verified: %s matches the SQL Server export.\n' "$name"
done

hdfs dfs -ls "$destination"
printf 'PASS: all seven warehouse CSVs are readable from HDFS and match their source files.\n'
