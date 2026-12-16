# Data Warehouse Catalog (Gold Layer & Audit)

Complete column-level specification for all Gold Star Schema views, materialized Gold tables, and ETL audit logging tables in `DataWarehouse`.

---

## 1. `gold.dim_customers` (View) & `gold.dim_customers_tbl` (Table)

Integrates deduplicated CRM customer master data (`silver.crm_cust_info`) with ERP demographics (`silver.erp_cust_az12`) and ERP geography (`silver.erp_loc_a101`).

- **Table Primary Key:** `PK_gold_dim_customers_tbl` (`customer_key`)
- **Table Indexes:** `UX_gold_dim_customers_tbl_customer_id` (Unique), `UX_gold_dim_customers_tbl_customer_number` (Unique), `IX_gold_dim_customers_tbl_country`

| Column Name | View Type | Table Type | Nullable | Description |
|---|---|---|---|---|
| `customer_key` | `BIGINT` | `INT` | No | Surrogate key generated deterministically via `ROW_NUMBER() OVER (ORDER BY cst_id)` |
| `customer_id` | `INT` | `INT` | No | Natural numeric CRM customer identifier (`cst_id`) |
| `customer_number` | `NVARCHAR(50)` | `NVARCHAR(50)` | No | Natural alphanumeric CRM/ERP customer key (`cst_key`, e.g., `AW00011000`) |
| `first_name` | `NVARCHAR(50)` | `NVARCHAR(50)` | Yes | Trimmed customer first name |
| `last_name` | `NVARCHAR(50)` | `NVARCHAR(50)` | Yes | Trimmed customer last name |
| `country` | `NVARCHAR(50)` | `NVARCHAR(50)` | Yes | Standardized country name from ERP (`United States`, `Germany`, `n/a`, etc.) |
| `marital_status` | `NVARCHAR(50)` | `NVARCHAR(50)` | Yes | Standardized marital status (`Married`, `Single`, `n/a`) |
| `gender` | `NVARCHAR(50)` | `NVARCHAR(50)` | Yes | Standardized gender (`Male`, `Female`, `n/a`), prioritizing CRM with ERP fallback |
| `birthdate` | `DATE` | `DATE` | Yes | Customer birth date (`NULL` if source held an impossible future date) |
| `create_date` | `DATE` | `DATE` | Yes | Date customer record was created in CRM |
| `dwh_load_date` | *(N/A)* | `DATETIME2` | No | Timestamp when row was materialized by `gold.load_gold` (`SYSDATETIME()`) |

---

## 2. `gold.dim_products` (View) & `gold.dim_products_tbl` (Table)

Current active product catalog (`prd_end_dt IS NULL`) enriching CRM product attributes (`silver.crm_prd_info`) with ERP category hierarchies (`silver.erp_px_cat_g1v2`).

- **Table Primary Key:** `PK_gold_dim_products_tbl` (`product_key`)
- **Table Indexes:** `UX_gold_dim_products_tbl_product_number` (Unique), `IX_gold_dim_products_tbl_category`

| Column Name | View Type | Table Type | Nullable | Description |
|---|---|---|---|---|
| `product_key` | `BIGINT` | `INT` | No | Surrogate key generated via `ROW_NUMBER() OVER (ORDER BY prd_start_dt, prd_key)` |
| `product_id` | `INT` | `INT` | No | Natural CRM numeric product identifier (`prd_id`) |
| `product_number` | `NVARCHAR(50)` | `NVARCHAR(50)` | No | Extracted product SKU key matching sales lines (`sls_prd_key`) |
| `product_name` | `NVARCHAR(50)` | `NVARCHAR(50)` | Yes | Trimmed product display name |
| `category_id` | `NVARCHAR(50)` | `NVARCHAR(50)` | Yes | Category identifier normalized to `XX_XX` format |
| `category` | `NVARCHAR(50)` | `NVARCHAR(50)` | Yes | Top-level product category from ERP (`Bikes`, `Accessories`, `Clothing`) |
| `subcategory` | `NVARCHAR(50)` | `NVARCHAR(50)` | Yes | Detailed product subcategory from ERP (e.g., `Mountain Bikes`, `Helmets`) |
| `maintenance` | `NVARCHAR(50)` | `NVARCHAR(50)` | Yes | Maintenance flag (`Yes` / `No`) |
| `cost` | `INT` | `INT` | Yes | Standard unit cost (`0` when missing in CRM source) |
| `product_line` | `NVARCHAR(50)` | `NVARCHAR(50)` | Yes | Standardized product line (`Mountain`, `Road`, `Other Sales`, `Touring`, `n/a`) |
| `start_date` | `DATE` | `DATE` | Yes | Effective start date of the active product version |
| `dwh_load_date` | *(N/A)* | `DATETIME2` | No | Timestamp when row was materialized by `gold.load_gold` (`SYSDATETIME()`) |

---

## 3. `gold.fact_sales` (View) & `gold.fact_sales_tbl` (Table)

Sales order line items reconciled in Silver and joined to Gold customer and product surrogate keys.

- **Table Primary Key:** `PK_gold_fact_sales_tbl` (`sales_key`)
- **Table Foreign Keys:** `FK_gold_fact_sales_tbl_customers` (`customer_key` -> `gold.dim_customers_tbl`), `FK_gold_fact_sales_tbl_products` (`product_key` -> `gold.dim_products_tbl`)
- **Table Indexes:** `IX_gold_fact_sales_tbl_order_date`, `IX_gold_fact_sales_tbl_customer_key`, `IX_gold_fact_sales_tbl_product_key`, `IX_gold_fact_sales_tbl_order_number`

| Column Name | View Type | Table Type | Nullable | Description |
|---|---|---|---|---|
| `sales_key` | *(N/A)* | `BIGINT` | No | Auto-incrementing (`IDENTITY(1,1)`) surrogate primary key for fact line items |
| `order_number` | `NVARCHAR(50)` | `NVARCHAR(50)` | No | Sales order identifier (`sls_ord_num`, e.g., `SO43697`) |
| `product_key` | `BIGINT` | `INT` | No (table) | Foreign key referencing `gold.dim_products_tbl(product_key)` |
| `customer_key` | `BIGINT` | `INT` | No (table) | Foreign key referencing `gold.dim_customers_tbl(customer_key)` |
| `order_date` | `DATE` | `DATE` | Yes | Validated order placement date (`NULL` if source integer was `0` or malformed) |
| `shipping_date` | `DATE` | `DATE` | Yes | Validated shipping date |
| `due_date` | `DATE` | `DATE` | Yes | Validated payment due date |
| `sales_amount` | `INT` | `INT` | Yes | Reconciled line-item revenue (`quantity * price`) |
| `quantity` | `INT` | `INT` | Yes | Units ordered |
| `price` | `INT` | `INT` | Yes | Positive unit price |
| `dwh_load_date` | *(N/A)* | `DATETIME2` | No | Timestamp when row was materialized by `gold.load_gold` (`SYSDATETIME()`) |

---

## 4. `dwh_audit.etl_log` (Audit Table)

Per-table execution log populated automatically by `bronze.load_bronze`, `silver.load_silver`, and `gold.load_gold`.

| Column Name | Type | Nullable | Description |
|---|---|---|---|
| `log_id` | `BIGINT` | No | Auto-incrementing (`IDENTITY(1,1)`) primary key |
| `run_id` | `UNIQUEIDENTIFIER` | No | Correlation ID shared across all 3 layers during `dbo.run_full_etl` |
| `layer` | `NVARCHAR(20)` | No | Pipeline layer (`bronze`, `silver`, `gold`, or `orchestrator`) |
| `table_name` | `NVARCHAR(100)` | No | Fully qualified target table name |
| `rows_loaded` | `INT` | Yes | Inserted row count from `@@ROWCOUNT` (`0` on failure) |
| `start_time` | `DATETIME2` | No | Table load start timestamp |
| `end_time` | `DATETIME2` | Yes | Table load finish or failure timestamp |
| `status` | `NVARCHAR(20)` | No | Execution status (`SUCCESS` or `FAILED`) |
| `error_message` | `NVARCHAR(MAX)` | Yes | `ERROR_MESSAGE()` details captured on failure, else `NULL` |
