"""Validate a SQL Server CSV export and write each warehouse table as Parquet."""

import argparse
import csv
import hashlib
import json
from pathlib import Path


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("export_directory", type=Path)
    parser.add_argument("parquet_directory", type=Path)
    args = parser.parse_args()

    schema = json.loads(Path(__file__).with_name("warehouse-schema.json").read_text(encoding="utf-8"))
    manifest = json.loads((args.export_directory / "manifest.json").read_text(encoding="utf-8"))
    if manifest["format"] != "abc-warehouse-csv-v1" or set(manifest["tables"]) != set(schema):
        raise ValueError("The export must contain the expected seven warehouse tables.")
    if args.parquet_directory.exists():
        raise FileExistsError("Choose a new output directory for this run.")

    source_files = {}
    for table, definition in schema.items():
        entry = manifest["tables"][table]
        expected_name = f"{table}.csv"
        if entry["file"] != expected_name:
            raise ValueError(f"{table}: unexpected file name")
        path = args.export_directory / expected_name
        with path.open("rb") as file:
            if hashlib.file_digest(file, "sha256").hexdigest() != entry["sha256"]:
                raise ValueError(f"{table}: checksum mismatch")
        with path.open(encoding="utf-8", newline="") as file:
            if next(csv.reader(file), None) != [field["name"] for field in definition["columns"]]:
                raise ValueError(f"{table}: CSV header differs from the contract")
        source_files[table] = path.resolve().as_uri()

    from pyspark.sql import SparkSession, functions as F, types as T

    spark = SparkSession.builder.appName("ABC Inventory Warehouse Ingestion").getOrCreate()
    spark.sparkContext.setLogLevel("WARN")
    data_types = {"int": T.IntegerType(), "date": T.DateType(), "string": T.StringType()}
    frames = {}
    try:
        for table, definition in schema.items():
            columns = definition["columns"]
            spark_schema = T.StructType([
                T.StructField(field["name"], data_types[field["type"]])
                for field in columns
            ])
            frame = (
                spark.read.schema(spark_schema)
                .options(header=True, mode="FAILFAST", multiLine=True, encoding="UTF-8",
                         quote='"', escape='"', nullValue=r"\N", dateFormat="yyyy-MM-dd")
                .csv(source_files[table])
            ).cache()
            frames[table] = frame
            required = [field for field in columns if not field["nullable"]]
            metrics = frame.agg(
                F.count("*").alias("rows"),
                *[F.count(F.col(field["name"])).alias(field["name"]) for field in required],
            ).first()
            if metrics["rows"] != manifest["tables"][table]["rows"]:
                raise ValueError(f"{table}: parsed row count differs from the SQL export")
            if any(metrics[field["name"]] != metrics["rows"] for field in required):
                raise ValueError(f"{table}: NULL found in a required column")
            duplicate = frame.groupBy(*definition["primaryKey"]).count().where("count > 1").take(1)
            if duplicate:
                raise ValueError(f"{table}: duplicate primary key")
            print(f"{table}: {metrics['rows']} rows validated")

        for table, definition in schema.items():
            for field, target in definition["foreignKeys"].items():
                dimension, key = target.split(".")
                parent_keys = frames[dimension].select(F.col(key).alias(field))
                orphan = frames[table].select(field).join(parent_keys, field, "left_anti").take(1)
                if orphan:
                    raise ValueError(f"{table}.{field}: missing {target}")

        receipts = frames["FactPurchaseOrderReceived"].alias("r")
        orders = frames["FactPurchaseOrderSent"].alias("o")
        matching_order = (
            (F.col("r.PurchaseOrderNo") == F.col("o.PurchaseOrderNo"))
            & (F.col("r.OrderLineNo") == F.col("o.OrderLineNo"))
            & (F.col("r.SupplierKey") == F.col("o.SupplierKey"))
            & (F.col("r.ProductKey") == F.col("o.ProductKey"))
            & (F.col("r.ReceivedDate") >= F.col("o.SentDate"))
        )
        if receipts.join(orders, matching_order, "left_anti").take(1):
            raise ValueError("A receipt has no matching sent order line or predates the order.")

        for table, frame in frames.items():
            target = (args.parquet_directory / table).resolve().as_uri()
            frame.write.mode("errorifexists").parquet(target)
            if spark.read.parquet(target).count() != manifest["tables"][table]["rows"]:
                raise ValueError(f"{table}: Parquet row count differs from the SQL export")

        print("Receipt quantities by month and supplier")
        (
            receipts.join(frames["DimSupplier"].alias("s"), "SupplierKey")
            .groupBy(F.trunc(F.col("ReceivedDate"), "month").alias("MonthStart"),
                     F.col("SupplierName"))
            .agg(F.sum("QuantityReceived").alias("UnitsReceived"))
            .orderBy("MonthStart", "SupplierName")
            .show(truncate=False)
        )
        (args.parquet_directory / "validated-export.json").write_text(
            json.dumps(manifest, indent=2) + "\n", encoding="utf-8"
        )
        print("Ingestion complete: seven Parquet datasets match the SQL export counts.")
    finally:
        spark.stop()


if __name__ == "__main__":
    main()
