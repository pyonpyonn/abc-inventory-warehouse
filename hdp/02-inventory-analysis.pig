-- Pig 0.16 compatible. Read the SQL Server CSVs directly from HDFS.
-- Supply input, output, piggybank, and stock_date through -param.
REGISTER '$piggybank';

dates = LOAD '$input/DimDate.csv'
    USING org.apache.pig.piggybank.storage.CSVExcelStorage(',', 'NO_MULTILINE', 'NOCHANGE', 'SKIP_INPUT_HEADER')
    AS (calendar_date:chararray, week_start:chararray, month_start:chararray);

products = LOAD '$input/DimProduct.csv'
    USING org.apache.pig.piggybank.storage.CSVExcelStorage(',', 'NO_MULTILINE', 'NOCHANGE', 'SKIP_INPUT_HEADER')
    AS (product_key:int, sku:chararray, product_name:chararray, brand:chararray, product_type:chararray);

suppliers = LOAD '$input/DimSupplier.csv'
    USING org.apache.pig.piggybank.storage.CSVExcelStorage(',', 'NO_MULTILINE', 'NOCHANGE', 'SKIP_INPUT_HEADER')
    AS (supplier_key:int, supplier_code:chararray, supplier_name:chararray);

locations = LOAD '$input/DimLocation.csv'
    USING org.apache.pig.piggybank.storage.CSVExcelStorage(',', 'NO_MULTILINE', 'NOCHANGE', 'SKIP_INPUT_HEADER')
    AS (location_key:int, location_code:chararray, location_name:chararray);

orders_sent = LOAD '$input/FactPurchaseOrderSent.csv'
    USING org.apache.pig.piggybank.storage.CSVExcelStorage(',', 'NO_MULTILINE', 'NOCHANGE', 'SKIP_INPUT_HEADER')
    AS (purchase_order_no:chararray, order_line_no:int, sent_date:chararray,
        product_key:int, supplier_key:int, quantity_ordered:int);

receipts = LOAD '$input/FactPurchaseOrderReceived.csv'
    USING org.apache.pig.piggybank.storage.CSVExcelStorage(',', 'NO_MULTILINE', 'NOCHANGE', 'SKIP_INPUT_HEADER')
    AS (receipt_no:chararray, receipt_line_no:int, purchase_order_no:chararray,
        order_line_no:int, received_date:chararray, product_key:int,
        supplier_key:int, location_key:int, quantity_received:int);

stock = LOAD '$input/FactDailyStockSnapshot.csv'
    USING org.apache.pig.piggybank.storage.CSVExcelStorage(',', 'NO_MULTILINE', 'NOCHANGE', 'SKIP_INPUT_HEADER')
    AS (snapshot_date:chararray, product_key:int, location_key:int,
        supplier_key:int, quantity_on_hand:int, minimum_stock_level:int);

-- Count every data row after the CSV loader skips headers.
all_dates = GROUP dates ALL;
all_products = GROUP products ALL;
all_suppliers = GROUP suppliers ALL;
all_locations = GROUP locations ALL;
all_orders = GROUP orders_sent ALL;
all_receipts = GROUP receipts ALL;
all_stock = GROUP stock ALL;

date_count = FOREACH all_dates GENERATE 'DimDate' AS table_name, COUNT_STAR(dates) AS row_count;
product_count = FOREACH all_products GENERATE 'DimProduct' AS table_name, COUNT_STAR(products) AS row_count;
supplier_count = FOREACH all_suppliers GENERATE 'DimSupplier' AS table_name, COUNT_STAR(suppliers) AS row_count;
location_count = FOREACH all_locations GENERATE 'DimLocation' AS table_name, COUNT_STAR(locations) AS row_count;
sent_count = FOREACH all_orders GENERATE 'FactPurchaseOrderSent' AS table_name, COUNT_STAR(orders_sent) AS row_count;
received_count = FOREACH all_receipts GENERATE 'FactPurchaseOrderReceived' AS table_name, COUNT_STAR(receipts) AS row_count;
stock_count = FOREACH all_stock GENERATE 'FactDailyStockSnapshot' AS table_name, COUNT_STAR(stock) AS row_count;
table_counts = UNION date_count, product_count, supplier_count, location_count,
    sent_count, received_count, stock_count;

-- Join to suppliers and sum received units for each supplier and month.
named_receipts = JOIN receipts BY supplier_key, suppliers BY supplier_key;
receipt_values = FOREACH named_receipts GENERATE
    SUBSTRING(receipts::received_date, 0, 7) AS receipt_month,
    suppliers::supplier_code AS supplier_code,
    suppliers::supplier_name AS supplier_name,
    receipts::quantity_received AS units;

supplier_groups = GROUP receipt_values BY (receipt_month, supplier_code, supplier_name);
supplier_monthly = FOREACH supplier_groups GENERATE
    FLATTEN(group) AS (receipt_month, supplier_code, supplier_name),
    SUM(receipt_values.units) AS units_received;

month_groups = GROUP receipt_values BY receipt_month;
month_totals = FOREACH month_groups GENERATE group AS receipt_month,
    SUM(receipt_values.units) AS units_received;
total_ordered = FOREACH all_orders GENERATE 'UnitsOrdered' AS metric, SUM(orders_sent.quantity_ordered) AS total;
total_received = FOREACH all_receipts GENERATE 'UnitsReceived' AS metric, SUM(receipts.quantity_received) AS total;
quantity_totals = UNION total_ordered, total_received;

-- Find products at or below their reference minimum on the latest supplied day.
latest_low = FILTER stock BY snapshot_date == '$stock_date'
    AND minimum_stock_level IS NOT NULL AND quantity_on_hand <= minimum_stock_level;
low_named = JOIN latest_low BY product_key, products BY product_key;
low_stock = FOREACH low_named GENERATE products::sku AS sku,
    latest_low::quantity_on_hand AS quantity_on_hand,
    latest_low::minimum_stock_level AS minimum_stock_level;

STORE table_counts INTO '$output/table_counts' USING PigStorage('\t');
STORE quantity_totals INTO '$output/quantity_totals' USING PigStorage('\t');
STORE supplier_monthly INTO '$output/supplier_monthly' USING PigStorage('\t');
STORE month_totals INTO '$output/month_totals' USING PigStorage('\t');
STORE low_stock INTO '$output/low_stock' USING PigStorage('\t');
