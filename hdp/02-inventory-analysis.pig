-- Pig 0.16 on HDP. The load field order follows the SQL Server export headers.
REGISTER '$piggybank';

dates = LOAD '$input/DimDate.csv'
    USING org.apache.pig.piggybank.storage.CSVExcelStorage(',', 'NO_MULTILINE', 'NOCHANGE', 'SKIP_INPUT_HEADER')
    AS (calendar_date:chararray, day_of_week:int, day_name:chararray, week_start:chararray,
        week_number:int, month_start:chararray, month_number:int, month_name:chararray,
        quarter_number:int, calendar_year:int, is_weekend:int);

-- The export reserves \N for a missing date_discontinued.
products = LOAD '$input/DimProduct.csv'
    USING org.apache.pig.piggybank.storage.CSVExcelStorage(',', 'NO_MULTILINE', 'NOCHANGE', 'SKIP_INPUT_HEADER')
    AS (product_key:int, sku:chararray, product_name:chararray, product_type:chararray,
        brand:chararray, cost_price:double, retail_price:double, minimum_stock_level:int,
        date_created:chararray, date_discontinued:chararray, is_active:int);

suppliers = LOAD '$input/DimSupplier.csv'
    USING org.apache.pig.piggybank.storage.CSVExcelStorage(',', 'NO_MULTILINE', 'NOCHANGE', 'SKIP_INPUT_HEADER')
    AS (supplier_key:int, supplier_code:chararray, supplier_name:chararray, contact_name:chararray,
        phone:chararray, email:chararray, address_line_1:chararray, city:chararray,
        post_code:chararray, country:chararray);

locations = LOAD '$input/DimLocation.csv'
    USING org.apache.pig.piggybank.storage.CSVExcelStorage(',', 'NO_MULTILINE', 'NOCHANGE', 'SKIP_INPUT_HEADER')
    AS (location_key:int, location_code:chararray, location_name:chararray);

orders_sent = LOAD '$input/FactPurchaseOrderSent.csv'
    USING org.apache.pig.piggybank.storage.CSVExcelStorage(',', 'NO_MULTILINE', 'NOCHANGE', 'SKIP_INPUT_HEADER')
    AS (purchase_order_no:chararray, order_line_no:int, sent_date:chararray,
        product_key:int, supplier_key:int, quantity_ordered:int, unit_cost:double, ordered_value:double);

receipts = LOAD '$input/FactPurchaseOrderReceived.csv'
    USING org.apache.pig.piggybank.storage.CSVExcelStorage(',', 'NO_MULTILINE', 'NOCHANGE', 'SKIP_INPUT_HEADER')
    AS (purchase_order_no:chararray, order_line_no:int, received_date:chararray, sent_date:chararray,
        product_key:int, supplier_key:int, location_key:int, quantity_ordered:int,
        quantity_received:int, quantity_shortfall:int, lead_time_days:int);

stock = LOAD '$input/FactDailyStockSnapshot.csv'
    USING org.apache.pig.piggybank.storage.CSVExcelStorage(',', 'NO_MULTILINE', 'NOCHANGE', 'SKIP_INPUT_HEADER')
    AS (snapshot_date:chararray, product_key:int, location_key:int, supplier_key:int,
        quantity_on_hand:int, minimum_stock_level:int, is_at_or_below_minimum:int);

DESCRIBE dates;
DESCRIBE products;
DESCRIBE suppliers;
DESCRIBE locations;
DESCRIBE orders_sent;
DESCRIBE receipts;
DESCRIBE stock;

-- Count data rows after the CSV loader skips each file's header.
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

-- Compute supplier fulfillment from recorded receipts, including zero-quantity receipts.
named_receipts = JOIN receipts BY supplier_key, suppliers BY supplier_key;
receipt_values = FOREACH named_receipts GENERATE
    SUBSTRING(receipts::received_date, 0, 7) AS receipt_month,
    suppliers::supplier_code AS supplier_code, suppliers::supplier_name AS supplier_name,
    receipts::quantity_ordered AS units_ordered, receipts::quantity_received AS units_received,
    receipts::quantity_shortfall AS shortfall, receipts::lead_time_days AS lead_days;

supplier_groups = GROUP receipt_values BY (supplier_code, supplier_name);
supplier_totals = FOREACH supplier_groups GENERATE
    FLATTEN(group) AS (supplier_code, supplier_name), COUNT_STAR(receipt_values) AS receipt_lines,
    SUM(receipt_values.units_ordered) AS ordered, SUM(receipt_values.units_received) AS received,
    SUM(receipt_values.shortfall) AS shortfall, AVG(receipt_values.lead_days) AS avg_lead_days;
supplier_performance = FOREACH supplier_totals GENERATE supplier_code, supplier_name, receipt_lines,
    ordered, received, shortfall, ROUND(1000.0 * received / ordered) / 10.0 AS fill_rate_percent,
    ROUND(100.0 * avg_lead_days) / 100.0 AS average_lead_days;

supplier_month_groups = GROUP receipt_values BY (receipt_month, supplier_code, supplier_name);
supplier_monthly = FOREACH supplier_month_groups GENERATE
    FLATTEN(group) AS (receipt_month, supplier_code, supplier_name),
    SUM(receipt_values.units_received) AS received;
month_groups = GROUP receipt_values BY receipt_month;
month_totals = FOREACH month_groups GENERATE group AS receipt_month,
    SUM(receipt_values.units_received) AS received;

-- Sum inventory only across products on the latest snapshot date.
latest_stock = FILTER stock BY snapshot_date == '$stock_date';
latest_named = JOIN latest_stock BY product_key, products BY product_key;
below_minimum = FILTER latest_named BY latest_stock::is_at_or_below_minimum == 1;
low_stock = FOREACH below_minimum GENERATE products::sku AS sku, products::product_name AS product_name,
    latest_stock::quantity_on_hand AS on_hand, latest_stock::minimum_stock_level AS minimum_stock_level;

stock_by_product = FOREACH latest_named GENERATE products::product_type AS product_type,
    latest_stock::quantity_on_hand AS on_hand;
type_groups = GROUP stock_by_product BY product_type;
stock_by_type = FOREACH type_groups GENERATE group AS product_type, SUM(stock_by_product.on_hand) AS on_hand;

product_receipts = GROUP receipts BY product_key;
product_shortfalls = FOREACH product_receipts GENERATE group AS product_key,
    SUM(receipts.quantity_shortfall) AS shortfall;
named_shortfalls = JOIN product_shortfalls BY product_key, products BY product_key;
shortfalls = FOREACH named_shortfalls GENERATE products::sku AS sku, products::product_name AS product_name,
    product_shortfalls::shortfall AS shortfall;
positive_shortfalls = FILTER shortfalls BY shortfall > 0;
ranked_shortfalls = ORDER positive_shortfalls BY shortfall DESC, sku ASC;
top_shortfalls = LIMIT ranked_shortfalls 5;

STORE table_counts INTO '$output/table_counts' USING PigStorage('\t');
STORE supplier_performance INTO '$output/supplier_performance' USING PigStorage('\t');
STORE supplier_monthly INTO '$output/supplier_monthly' USING PigStorage('\t');
STORE month_totals INTO '$output/month_totals' USING PigStorage('\t');
STORE low_stock INTO '$output/low_stock' USING PigStorage('\t');
STORE stock_by_type INTO '$output/stock_by_type' USING PigStorage('\t');
STORE top_shortfalls INTO '$output/top_shortfalls' USING PigStorage('\t');
