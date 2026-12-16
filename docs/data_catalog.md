# Data Warehouse Catalog (Gold Layer & Audit)

Schema reference for analytical Star Schema views, materialized Gold tables, and ETL audit logging in `DataWarehouse`.

## 1. `gold.dim_customers` / `gold.dim_customers_tbl`
Integrates CRM customer master data with ERP birthdates, fallback gender, and country attributes.
Materialized table constraints & indexes: `PK_gold_dim_customers_tbl (customer_key)`, unique indexes on `customer_id` and `customer_number`, and covering index on `country`.

| Column | Data Type | Description |
|--------|-----------|-------------|
| `customer_key` | `INT` (view: `BIGINT`) | Surrogate primary key generated via `ROW_NUMBER()` |
| `customer_id` | `INT` | Natural CRM numeric customer identifier (`cst_id`) |
| `customer_number` | `NVARCHAR(50)` | Natural alphanumeric key (`cst_key`, e.g., `AW00011000`) |
| `first_name` | `NVARCHAR(50)` | Trimmed customer first name |
| `last_name` | `NVARCHAR(50)` | Trimmed customer last name |
| `country` | `NVARCHAR(50)` | Standardized country name from ERP (`n/a` when unknown) |
| `marital_status` | `NVARCHAR(50)` | Standardized status (`Single`, `Married`, `n/a`) |
| `gender` | `NVARCHAR(50)` | Standardized gender (`Male`, `Female`, `n/a`), preferring CRM with ERP fallback |
| `birthdate` | `DATE` | Customer birth date (`NULL` if future date in ERP source) |
| `create_date` | `DATE` | Customer creation date in CRM |
| `dwh_load_date` | `DATETIME2` | *(Table only)* Timestamp when materialized by `gold.load_gold` |

## 2. `gold.dim_products` / `gold.dim_products_tbl`
Current active product catalog combining CRM product attributes and ERP category hierarchies (`prd_end_dt IS NULL`).
Materialized table constraints & indexes: `PK_gold_dim_products_tbl (product_key)`, unique index on `product_number`, and nonclustered index on `(category, subcategory)`.

| Column | Data Type | Description |
|--------|-----------|-------------|
| `product_key` | `INT` (view: `BIGINT`) | Surrogate primary key generated via `ROW_NUMBER()` |
| `product_id` | `INT` | Natural CRM product identifier (`prd_id`) |
| `product_number` | `NVARCHAR(50)` | Product key extracted from `prd_key` (joins to `sls_prd_key`) |
| `product_name` | `NVARCHAR(50)` | Trimmed product display name |
| `category_id` | `NVARCHAR(50)` | Category identifier formatted as `XX_XX` |
| `category` | `NVARCHAR(50)` | Top-level product category (from ERP) |
| `subcategory` | `NVARCHAR(50)` | Product subcategory (from ERP) |
| `maintenance` | `NVARCHAR(50)` | Maintenance indicator (`Yes` / `No`) |
| `cost` | `INT` | Unit product cost (`0` when missing in source) |
| `product_line` | `NVARCHAR(50)` | Standardized product line (`Mountain`, `Road`, `Other Sales`, `Touring`, `n/a`) |
| `start_date` | `DATE` | Effective start date of the active product version |
| `dwh_load_date` | `DATETIME2` | *(Table only)* Timestamp when materialized by `gold.load_gold` |

## 3. `gold.fact_sales` / `gold.fact_sales_tbl`
Sales order line items linked to customer and product dimensions via surrogate keys.
Materialized table constraints & indexes: `PK_gold_fact_sales_tbl (sales_key)`, `FOREIGN KEY` constraints referencing `gold.dim_customers_tbl` and `gold.dim_products_tbl`, and nonclustered indexes on `order_date`, `customer_key`, `product_key`, and `order_number`.

| Column | Data Type | Description |
|--------|-----------|-------------|
| `sales_key` | `BIGINT IDENTITY` | *(Table only)* Surrogate primary key for fact line items |
| `order_number` | `NVARCHAR(50)` | Sales order identifier (`sls_ord_num`) |
| `product_key` | `INT` | Foreign key referencing `gold.dim_products_tbl(product_key)` |
| `customer_key` | `INT` | Foreign key referencing `gold.dim_customers_tbl(customer_key)` |
| `order_date` | `DATE` | Validated order placement date (`NULL` if source integer invalid) |
| `shipping_date` | `DATE` | Order ship date |
| `due_date` | `DATE` | Order payment due date |
| `sales_amount` | `INT` | Reconciled line revenue (`quantity * price`) |
| `quantity` | `INT` | Units ordered |
| `price` | `INT` | Positive unit price |
| `dwh_load_date` | `DATETIME2` | *(Table only)* Timestamp when materialized by `gold.load_gold` |

## 4. `dwh_audit.etl_log`
Per-table ETL execution log written by `bronze.load_bronze`, `silver.load_silver`, and `gold.load_gold`.

| Column | Data Type | Description |
|--------|-----------|-------------|
| `log_id` | `BIGINT IDENTITY` | Auto-incrementing primary key |
| `run_id` | `UNIQUEIDENTIFIER` | Shared execution ID across Bronze, Silver, and Gold in `dbo.run_full_etl` |
| `layer` | `NVARCHAR(20)` | Layer identifier (`bronze`, `silver`, `gold`, or `orchestrator`) |
| `table_name` | `NVARCHAR(100)` | Fully qualified target table name |
| `rows_loaded` | `INT` | Number of rows inserted (`@@ROWCOUNT`, `0` on failure) |
| `start_time` | `DATETIME2` | Table load start timestamp |
| `end_time` | `DATETIME2` | Table load completion or failure timestamp |
| `status` | `NVARCHAR(20)` | `SUCCESS` or `FAILED` |
| `error_message` | `NVARCHAR(MAX)` | SQL Server `ERROR_MESSAGE()` when `status = 'FAILED'`, else `NULL` |
