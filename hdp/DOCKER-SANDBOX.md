# Hortonworks Data Platform sandbox on Windows

Use Docker Desktop with Linux containers and WSL 2 or another supported Linux engine. The coursework used the HDP 3.0.1 sandbox. On the first run:

```powershell
docker run -d --name abc-hdp --hostname sandbox-hdp.hortonworks.com --privileged hortonworks/sandbox-hdp:3.0.1
```

On later runs:

```powershell
docker start abc-hdp
```

The upload wrapper starts the required HDFS daemons when they are absent, prepares the runtime/log directories and waits up to four minutes for the NameNode to leave safe mode. The Pig runner prepares ZooKeeper, YARN and MapReduce history service directories, starts missing services and waits for a running YARN node.

```powershell
docker exec abc-hdp hdfs getconf -confKey fs.defaultFS
docker exec abc-hdp su -l hdfs -c "hdfs dfsadmin -report -live"
docker exec abc-hdp timeout 15s yarn node -list
docker exec abc-hdp pig -version
```

The tested HDFS URI is `hdfs://sandbox-hdp.hortonworks.com:8020`. A running DataNode and NodeManager are required. The upload and Pig wrappers run from the repository root as described in [START-HERE.md](../START-HERE.md). The final run used Hadoop 3.1.1.3.0.1.0-187 and Pig 0.16.0.3.0.1.0-187.
