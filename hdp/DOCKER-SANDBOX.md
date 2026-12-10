# Run the HDP sandbox on Windows

Use Docker Desktop in Linux-container mode. These PowerShell commands use the Hortonworks HDP 3.0.1 sandbox and the `abc-hdp` container name from the verified run.

## 1. Start the sandbox

On the first run, create the container.

```powershell
docker run -d --name abc-hdp --hostname sandbox-hdp.hortonworks.com --privileged hortonworks/sandbox-hdp:3.0.1
```

On subsequent runs, start the existing container with `docker start abc-hdp` if it has stopped.

## 2. Start the Hadoop services

Start ZooKeeper before YARN. The `install -d` commands prepare the service accounts' runtime and log directories inside the container.

```powershell
docker exec -u root abc-hdp install -d -m 0755 -o zookeeper -g hadoop /var/run/zookeeper /var/log/zookeeper
docker exec abc-hdp su -l zookeeper -c "export ZOOCFGDIR=/usr/hdp/current/zookeeper-server/conf ZOOCFG=zoo.cfg; source /usr/hdp/current/zookeeper-server/conf/zookeeper-env.sh && /usr/hdp/current/zookeeper-server/bin/zkServer.sh start"
docker exec -u root abc-hdp install -d -m 0755 -o hdfs -g hadoop /var/run/hadoop/hdfs /var/log/hadoop/hdfs
docker exec abc-hdp su -l hdfs -c "hdfs --daemon start namenode"
docker exec abc-hdp su -l hdfs -c "hdfs --daemon start datanode"
docker exec -u root abc-hdp install -d -m 0755 -o yarn -g hadoop /var/run/hadoop-yarn/yarn /var/log/hadoop-yarn/yarn
docker exec -u root abc-hdp install -d -m 0755 -o mapred -g hadoop /var/run/hadoop-mapreduce/mapred /var/log/hadoop-mapreduce/mapred
docker exec abc-hdp su -l yarn -c "yarn --daemon start resourcemanager"
docker exec abc-hdp su -l yarn -c "yarn --daemon start nodemanager"
docker exec abc-hdp su -l mapred -c "mapred --daemon start historyserver"
docker exec abc-hdp su -l yarn -c "yarn --daemon start timelineserver"
```

After startup, look for `Live datanodes (1)` and a YARN node with state `RUNNING`.

```powershell
docker exec abc-hdp su -l hdfs -c "hdfs dfsadmin -report -live"
docker exec abc-hdp timeout 15s yarn node -list
```

## 3. Copy the package and run Pig

Open PowerShell in the root of this repository. The `hdp` directory includes the seven verified CSVs in `abc-csv-client`. Use the SQL and export steps in [the runbook](START-HERE.md) to regenerate the export from the client sample.

```powershell
docker cp .\hdp abc-hdp:/tmp/
docker exec abc-hdp su -l hdfs -c "hdfs dfs -mkdir -p /user/root/abc-inventory-client && hdfs dfs -chown root /user/root/abc-inventory-client"
docker exec -d -w /tmp/hdp abc-hdp bash -c 'bash ./03-run-hdp-pig.sh ./abc-csv-client /user/root/abc-inventory-client > /tmp/abc-pig-validation.log 2>&1; echo PIG_EXIT=$? >> /tmp/abc-pig-validation.log'
```

Check progress with `docker exec abc-hdp tail -n 30 /tmp/abc-pig-validation.log`. Once the log shows `PIG_EXIT=0` and all five comparisons passed, copy it to Windows.

```powershell
docker cp abc-hdp:/tmp/abc-pig-validation.log .\ABC-HDP-Pig-Verified.log
```
