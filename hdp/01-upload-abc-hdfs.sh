#!/usr/bin/env bash
set -euo pipefail
exec 2>&1

source_dir="${1:-/tmp/abc-inventory-revised/csv}"
destination=/user/root/abc_inventory/warehouse
files=(
    DimDate.csv DimLocation.csv DimProduct.csv DimSupplier.csv
    FactDailyStockSnapshot.csv FactPurchaseOrderReceived.csv FactPurchaseOrderSent.csv
)

for name in "${files[@]}"; do
    if [[ ! -f "$source_dir/$name" ]]; then
        printf 'CSV not found: %s\n' "$source_dir/$name" >&2
        exit 1
    fi
done

filesystem="$(hdfs getconf -confKey fs.defaultFS)"
if [[ "$filesystem" != hdfs://* ]]; then
    printf 'Expected HDFS as the default filesystem. Found %s.\n' "$filesystem" >&2
    exit 1
fi
printf 'Default filesystem: %s\n' "$filesystem"

if ! su -l hdfs -c 'hdfs --daemon status namenode' >/dev/null 2>&1; then
    install -d -m 0755 -o hdfs -g hadoop /var/run/hadoop/hdfs /var/log/hadoop/hdfs
    su -l hdfs -c 'hdfs --daemon start namenode'
fi
if ! su -l hdfs -c 'hdfs --daemon status datanode' >/dev/null 2>&1; then
    install -d -m 0755 -o hdfs -g hadoop /var/run/hadoop/hdfs /var/log/hadoop/hdfs
    su -l hdfs -c 'hdfs --daemon start datanode'
fi
printf 'Waiting up to four minutes for the NameNode to leave safe mode.\n'
if ! timeout 240s su -l hdfs -c 'hdfs dfsadmin -safemode wait'; then
    printf 'HDFS is not ready for writes. Check the NameNode and DataNode startup logs.\n' >&2
    timeout 10s su -l hdfs -c 'hdfs dfsadmin -safemode get' || true
    exit 1
fi

if ! hdfs dfs -test -d /user/root/abc_inventory; then
    su -l hdfs -c 'hdfs dfs -mkdir -p /user/root/abc_inventory && hdfs dfs -chown root /user/root/abc_inventory'
fi

printf '$ hdfs dfs -mkdir -p %s\n' "$destination"
hdfs dfs -mkdir -p "$destination"
for name in "${files[@]}"; do
    path="$destination/$name"
    if ! hdfs dfs -test -e "$path"; then
        printf '$ hdfs dfs -put %s %s\n' "$source_dir/$name" "$path"
        hdfs dfs -put "$source_dir/$name" "$path"
    fi
    if ! hdfs dfs -cat "$path" | cmp -s "$source_dir/$name" -; then
        printf 'HDFS readback differs for %s.\n' "$name" >&2
        exit 1
    fi
    printf 'Verified byte-for-byte: %s\n' "$name"
done

printf '\n$ hdfs dfs -ls -h %s\n' "$destination"
hdfs dfs -ls -h "$destination"
printf '\n$ hdfs dfs -cat %s/FactPurchaseOrderSent.csv | sed -n '\''1,5p'\''\n' "$destination"
hdfs dfs -cat "$destination/FactPurchaseOrderSent.csv" | sed -n '1,5p'
printf '\n$ hdfs dfs -du -h %s\n' "$destination"
hdfs dfs -du -h "$destination"
printf '\nPASS: All seven revised warehouse CSVs match the SQL Server export.\n'
