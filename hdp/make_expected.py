"""Calculate the expected Pig outputs from the original supplied CSVs."""

import argparse
import csv
from collections import Counter, defaultdict
from datetime import date, timedelta
from decimal import Decimal, ROUND_HALF_UP
from pathlib import Path


def read_csv(directory, name):
    with (directory / f"{name}.csv").open(encoding="utf-8-sig", newline="") as source:
        return list(csv.DictReader(source))


def write_tsv(destination, name, rows):
    with (destination / f"{name}.tsv").open("w", encoding="utf-8", newline="") as output:
        csv.writer(output, delimiter="\t", lineterminator="\n").writerows(rows)


def main():
    hdp_dir = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=hdp_dir.parent / "data" / "source")
    parser.add_argument("--output", type=Path, default=hdp_dir / "expected")
    options = parser.parse_args()

    source = options.source
    products = {row["ProductSKU"]: row for row in read_csv(source, "Products")}
    suppliers = {row["SupplierID"]: row["SupplierName"] for row in read_csv(source, "Suppliers")}
    sent = read_csv(source, "SentPurchaseOrders")
    receipts = read_csv(source, "ReceivedPurchaseOrders")
    stock = read_csv(source, "DailyStockLevels")
    first_date = date.fromisoformat(min(row["SnapshotDate"] for row in stock))
    stock_date = date.fromisoformat(max(row["SnapshotDate"] for row in stock))
    calendar_end = stock_date + timedelta(days=7)

    table_counts = [
        ("DimDate", (calendar_end - first_date).days + 1),
        ("DimProduct", len(products)),
        ("DimSupplier", len(suppliers)),
        ("DimLocation", 1),
        ("FactPurchaseOrderSent", len(sent)),
        ("FactPurchaseOrderReceived", len(receipts)),
        ("FactDailyStockSnapshot", len(stock)),
    ]

    receipts_by_supplier = defaultdict(list)
    supplier_month_totals = Counter()
    monthly_totals = Counter()
    shortfalls_by_sku = Counter()
    for row in receipts:
        supplier = row["SupplierID"]
        sku = row["ProductSKU"]
        month = row["ReceivedDate"][:7]
        ordered = int(row["OrderedQty"])
        received = int(row["ReceivedQty"])
        lead = (date.fromisoformat(row["ReceivedDate"]) - date.fromisoformat(row["SentDate"])).days
        receipts_by_supplier[supplier].append((ordered, received, lead))
        supplier_month_totals[month, supplier] += received
        monthly_totals[month] += received
        shortfalls_by_sku[sku] += ordered - received

    supplier_performance = []
    for supplier, rows in sorted(receipts_by_supplier.items()):
        ordered = sum(row[0] for row in rows)
        received = sum(row[1] for row in rows)
        total_lead = sum(row[2] for row in rows)
        fill_rate = (100 * Decimal(received) / ordered).quantize(Decimal("0.1"), ROUND_HALF_UP)
        lead = (Decimal(total_lead) / len(rows)).quantize(Decimal("0.01"), ROUND_HALF_UP)
        supplier_performance.append(
            (supplier, suppliers[supplier], len(rows), ordered, received, ordered - received,
             float(fill_rate), float(lead))
        )

    low_stock = []
    stock_by_type = Counter()
    for row in stock:
        if row["SnapshotDate"] != stock_date.isoformat():
            continue
        sku = row["ProductSKU"]
        product = products[sku]
        balance = int(row["StockLevel"])
        minimum = int(product["MinimumStockLevel"])
        stock_by_type[product["ProductType"]] += balance
        if balance <= minimum:
            low_stock.append((sku, product["ProductName"], balance, minimum))

    supplier_monthly = [
        (month, supplier, suppliers[supplier], units)
        for (month, supplier), units in sorted(supplier_month_totals.items())
    ]
    top_shortfalls = [
        (sku, products[sku]["ProductName"], units)
        for sku, units in sorted(shortfalls_by_sku.items(), key=lambda pair: (-pair[1], pair[0]))[:5]
        if units > 0
    ]
    outputs = {
        "table_counts": table_counts,
        "supplier_performance": supplier_performance,
        "supplier_monthly": supplier_monthly,
        "month_totals": sorted(monthly_totals.items()),
        "low_stock": sorted(low_stock),
        "stock_by_type": sorted(stock_by_type.items()),
        "top_shortfalls": top_shortfalls,
    }
    options.output.mkdir(parents=True, exist_ok=True)
    for name, rows in outputs.items():
        write_tsv(options.output, name, rows)
        print(f"{name}: {len(rows)} expected rows")
    (options.output / "stock_date.txt").write_bytes(f"{stock_date.isoformat()}\n".encode("ascii"))


if __name__ == "__main__":
    main()
