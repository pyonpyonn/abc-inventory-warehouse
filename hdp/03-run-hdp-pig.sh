#!/usr/bin/env bash
# Run in the Linux shell of a running HDP cluster.
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "$0")" && pwd)"
csv_dir="./abc-csv-client"
hdfs_base="abc-inventory-client"
if [[ $# -ge 1 ]]; then csv_dir="$1"; fi
if [[ $# -ge 2 ]]; then hdfs_base="$2"; fi

command -v hdfs >/dev/null || { echo 'HDFS command missing. Open the HDP Linux shell.' >&2; exit 1; }
command -v pig >/dev/null || { echo 'Pig command missing on this host.' >&2; exit 1; }

filesystem="$(hdfs getconf -confKey fs.defaultFS)"
case "$filesystem" in
    hdfs://?*) ;;
    *) printf 'Expected an HDFS default filesystem, got %s.\n' "$filesystem" >&2; exit 1 ;;
esac
hdfs_user="$(id -un)"
if [[ -n "${HADOOP_USER_NAME:-}" ]]; then hdfs_user="$HADOOP_USER_NAME"; fi
case "$hdfs_base" in
    hdfs://?*) base="$hdfs_base" ;;
    *://*) echo 'Use an HDFS path for the destination.' >&2; exit 1 ;;
    /*) base="${filesystem%/}$hdfs_base" ;;
    *) base="${filesystem%/}/user/$hdfs_user/$hdfs_base" ;;
esac

jar="${PIGGYBANK_JAR:-}"
if [[ -z "$jar" ]]; then
    for directory in /usr/hdp/current/pig-client /usr/lib/pig "${PIG_HOME:-/opt/pig}"; do
        if [[ -d "$directory" ]]; then
            jar="$(find -L "$directory" -type f -iname 'piggybank*.jar' -print -quit)"
            if [[ -n "$jar" ]]; then break; fi
        fi
    done
fi
if [[ ! -f "$jar" ]]; then
    echo 'Set PIGGYBANK_JAR to the path of the Piggybank JAR installed for this cluster.' >&2
    exit 1
fi

timestamp="$(date -u +%Y%m%dT%H%M%SZ)-$$"
input="${base%/}/csv"
output="${base%/}/runs/$timestamp"
if hdfs dfs -test -e "$output"; then
    printf 'Choose a new run path. %s already exists.\n' "$output" >&2
    exit 1
fi

test -f "$csv_dir/manifest.json" || { echo 'SQL Server export manifest missing.' >&2; exit 1; }
if ! grep -Eq '"database"[[:space:]]*:[[:space:]]*"ABCInventoryDW_Client"' "$csv_dir/manifest.json"; then
    echo 'Use the export from ABCInventoryDW_Client.' >&2
    exit 1
fi

printf '%s\n' '=== Environment ==='
if command -v hdp-select >/dev/null; then hdp-select status hadoop-client; fi
hadoop version
pig -version
printf 'Default HDFS: %s\n\n' "$filesystem"

printf '%s\n' '=== HDFS upload and byte-for-byte readback ==='
bash "$script_dir/01-upload-abc-hdfs.sh" "$csv_dir" "$input"

printf '\n%s\n' '=== Pig commands ==='
cat "$script_dir/02-inventory-analysis.pig"
pig_command=(pig -x mapreduce -param "piggybank=$jar" -param "input=$input"
             -param "output=$output" -param 'stock_date=2026-10-25'
             "$script_dir/02-inventory-analysis.pig")
printf 'Command: '
printf '%q ' "${pig_command[@]}"
printf '\n'
"${pig_command[@]}"

printf '\n%s\n' '=== Pig output files on HDFS ==='
hdfs dfs -ls -R "$output"

check_dir="$(mktemp -d)"
trap 'for temp_file in "$check_dir"/*; do if [[ -f "$temp_file" ]]; then rm -- "$temp_file"; fi; done; rmdir -- "$check_dir"' EXIT
for result in table_counts quantity_totals supplier_monthly month_totals low_stock; do
    printf '\n=== Actual Pig output %s ===\n' "$result"
    hdfs dfs -cat "$output/$result/part-*" | LC_ALL=C sort > "$check_dir/actual.tsv"
    LC_ALL=C sort "$script_dir/expected/$result.tsv" > "$check_dir/expected.tsv"
    cat "$check_dir/actual.tsv"
    diff -u "$check_dir/expected.tsv" "$check_dir/actual.tsv"
    printf 'PASS: %s matches the independent source calculation.\n' "$result"
done
printf '\nPASS: HDFS readback and all five Pig output comparisons succeeded.\nHDFS results: %s\n' "$output"
