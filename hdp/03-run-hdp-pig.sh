#!/usr/bin/env bash
# Run as root inside the existing HDP sandbox container.
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "$0")" && pwd)"
if [[ "${1:-}" == --background ]]; then
    exec > "$script_dir/run.log" 2>&1
    trap 'code=$?; printf "\nPIG_EXIT=%s\n" "$code"' EXIT
fi

base=/user/root/abc_inventory
filesystem="$(hdfs getconf -confKey fs.defaultFS)"
if [[ "$filesystem" != hdfs://* ]]; then
    printf 'Expected HDFS, found %s.\n' "$filesystem" >&2
    exit 1
fi
input="${filesystem%/}$base/warehouse"
output="${filesystem%/}$base/runs/$(date -u +%Y%m%dT%H%M%SZ)-$$"
results=(table_counts supplier_performance supplier_monthly month_totals low_stock stock_by_type top_shortfalls)
stock_date="$(cat "$script_dir/expected/stock_date.txt")"

if ! timeout 15s hdfs dfs -test -f "$input/FactDailyStockSnapshot.csv"; then
    bash /tmp/abc-inventory-revised/01-upload-abc-hdfs.sh /tmp/abc-inventory-revised/csv
fi

printf '\n=== Starting YARN services when needed ===\n'
zk_command='export ZOOCFGDIR=/usr/hdp/current/zookeeper-server/conf ZOOCFG=zoo.cfg; . "$ZOOCFGDIR/zookeeper-env.sh" && /usr/hdp/current/zookeeper-server/bin/zkServer.sh'
if ! timeout 10s su -s /bin/bash -l zookeeper -c "$zk_command status" >/dev/null 2>&1; then
    install -d -m 0755 -o zookeeper -g hadoop /var/run/zookeeper /var/log/zookeeper
    su -s /bin/bash -l zookeeper -c "$zk_command start"
fi

start_service() {
    local account="$1" command="$2" service="$3" family="$4"
    if ! su -l "$account" -c "$command --daemon status $service" >/dev/null 2>&1; then
        install -d -m 0755 -o "$account" -g hadoop "/var/run/$family/$account" "/var/log/$family/$account"
        su -l "$account" -c "$command --daemon start $service"
    fi
}

start_service yarn yarn timelineserver hadoop-yarn
start_service yarn yarn resourcemanager hadoop-yarn
start_service yarn yarn nodemanager hadoop-yarn
start_service mapred mapred historyserver hadoop-mapreduce

printf 'Waiting for a running YARN NodeManager.\n'
node_list=''
for attempt in {1..12}; do
    node_list="$(timeout 12s yarn node -list 2>&1 || true)"
    if grep -Eq 'Total Nodes:[[:space:]]*[1-9][0-9]*' <<< "$node_list"; then
        break
    fi
    printf 'YARN readiness check %s/12\n' "$attempt"
    sleep 3
done
printf '%s\n' "$node_list"
if ! grep -Eq 'Total Nodes:[[:space:]]*[1-9][0-9]*' <<< "$node_list"; then
    printf '\nNo running YARN node registered.\n' >&2
    exit 1
fi

jar="${PIGGYBANK_JAR:-}"
if [[ -z "$jar" ]]; then
    for directory in /usr/hdp/current/pig-client /usr/lib/pig "${PIG_HOME:-/opt/pig}"; do
        if [[ -d "$directory" ]]; then
            jar="$(find -L "$directory" -type f -iname 'piggybank*.jar' -print -quit)"
            [[ -z "$jar" ]] || break
        fi
    done
fi
if [[ ! -f "$jar" ]]; then
    printf 'Set PIGGYBANK_JAR to the local Piggybank JAR for this cluster.\n' >&2
    exit 1
fi

printf '\n=== Platform and input ===\n'
hdp-select status hadoop-client
hadoop version
pig -version
printf 'Input: %s\nOutput: %s\nLatest stock date: %s\n' "$input" "$output" "$stock_date"

printf '\n=== Pig commands and schemas ===\n'
cat "$script_dir/02-inventory-analysis.pig"
pig_command=(pig -x mapreduce -param "piggybank=$jar" -param "input=$input"
             -param "output=$output" -param "stock_date=$stock_date" "$script_dir/02-inventory-analysis.pig")
printf '$ '
printf '%q ' "${pig_command[@]}"
printf '\n'
"${pig_command[@]}"

printf '\n$ hdfs dfs -ls -R %s\n' "$output"
hdfs dfs -ls -R "$output"
mkdir -p "$script_dir/actual"
for result in "${results[@]}"; do
    hdfs dfs -test -e "$output/$result/_SUCCESS"
    printf '\n$ hdfs dfs -cat %s/%s/part-*\n' "$output" "$result"
    hdfs dfs -cat "$output/$result/part-*" > "$script_dir/actual/$result.tsv"
    cat "$script_dir/actual/$result.tsv"
    diff -u <(LC_ALL=C sort "$script_dir/expected/$result.tsv") \
        <(LC_ALL=C sort "$script_dir/actual/$result.tsv")
    printf 'PASS: %s matches the independent source calculation.\n' "$result"
done

printf '\n$ hdfs fsck %s -files -blocks -locations\n' "$base"
hdfs fsck "$base" -files -blocks -locations

# Display the saved rows with DUMP without recomputing the transformations.
dump_script="$script_dir/dump-results.pig"
for result in "${results[@]}"; do
    printf "%s = LOAD '%s/%s/part-*' USING PigStorage('\\\\t');\nDUMP %s;\n" \
        "$result" '$output' "$result" "$result"
done > "$dump_script"
printf '\n=== Pig DUMP of stored results ===\n'
cat "$dump_script"
pig -x mapreduce -param "output=$output" "$dump_script"

printf '\nPASS: All seven Pig outputs match the source calculations.\nHDFS results: %s\n' "$output"
