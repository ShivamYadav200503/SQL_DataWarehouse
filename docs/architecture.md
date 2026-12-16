# Data Warehouse Architecture

This warehouse implements the **Medallion Architecture** (`Bronze -> Silver -> Gold`) on **SQL Server 2022** running in Docker, extended with **ETL audit telemetry (`dwh_audit`)**, **materialized Gold Star Schema tables**, and a **unified orchestration procedure (`dbo.run_full_etl`)**.

## Pipeline Flow

```
Source CSVs (datasets/)
   ├── source_crm: cust_info.csv, prd_info.csv, sales_details.csv
   └── source_erp: CUST_AZ12.csv, LOC_A101.csv, PX_CAT_G1V2.csv
         │
         ▼  [bronze.load_bronze: TRUNCATE + BULK INSERT + Audit Log]
Bronze Layer (Raw Landing Tables)
   └── Exact 1:1 structural copies with permissive source types
         │
         ▼  [silver.load_silver: Cleanse, Dedupe, Standardize, Derive + Audit Log]
Silver Layer (Conformed Operational Tables + dwh_create_date)
   └── Deduplicated, trimmed, typed, and mathematically reconciled tables
         │
         ├──▶ Gold Views (`dim_customers`, `dim_products`, `fact_sales`)
         │         │
         ▼         ▼  [gold.load_gold: Transactional Refresh + Audit Log]
Materialized Gold Tables (`*_tbl` with PKs, FKs, & Covering Indexes)
   ├── gold.dim_customers_tbl
   ├── gold.dim_products_tbl
   └── gold.fact_sales_tbl
         │
         └──▶ Audit Telemetry (`dwh_audit.etl_log` correlated by `run_id`)
```

### 1. Bronze Layer (`bronze.*`)
- **Purpose:** Faithful raw snapshot of incoming CRM and ERP CSV files.
- **Loading Pattern:** Full truncate-and-reload via `bronze.load_bronze` using `BULK INSERT` with `ROWTERMINATOR = '0x0d0a'` (stripping CRLF endings inside Linux SQL Server), row-count and timing capture into `dwh_audit.etl_log`, and `TRY/CATCH` failure logging + re-throw.

### 2. Silver Layer (`silver.*`)
- **Purpose:** Clean, standardized, and auditable enterprise entities (`dwh_create_date` audit timestamp).
- **Transformations Implemented in `silver.load_silver`:**
  - **Deduplication:** `ROW_NUMBER()` over `cst_id` ordered by `cst_create_date DESC` keeps the latest record and excludes `NULL` primary keys.
  - **Whitespace Cleanup:** `TRIM()` applied to customer names, keys, product names, and category labels.
  - **Code Normalization:** Maps short codes to readable labels for marital status (`S`/`M`), gender (`F`/`M`/`Female`/`Male`), product line (`M`/`R`/`S`/`T`), and country (`DE`, `US`, `USA`, blanks -> `n/a`).
  - **Date Validation:** Safely parses valid 8-digit `YYYYMMDD` integers into `DATE` (`NULL` for `0` or malformed ints like `32154`) and nullifies future birthdates (`bdate > GETDATE()`).
  - **Financial Reconciliation:** Recomputes `sls_sales = sls_quantity * ABS(sls_price)` whenever sales is `NULL`, `<= 0`, or inconsistent, and derives positive `sls_price` from `sls_sales / NULLIF(sls_quantity, 0)` when missing or non-positive.
  - **Product History Intervals:** Splits `prd_key` into `cat_id` (`XX_XX`) and product key, and derives `prd_end_dt` via `LEAD(prd_start_dt) - 1 day`.
  - **Cross-System Key Alignment:** Strips the `'NAS'` prefix from `erp_cust_az12.cid` and hyphens (`'-'`) from `erp_loc_a101.cid` to match `crm_cust_info.cst_key`.

### 3. Gold Layer (`gold.*`)
- **Views:** `gold.dim_customers`, `gold.dim_products`, and `gold.fact_sales` define the Star Schema business logic, deterministic surrogate keys (`ROW_NUMBER()`), CRM-over-ERP gender precedence, and active product filtering (`prd_end_dt IS NULL`).
- **Materialized Tables (`gold.load_gold`):** `gold.dim_customers_tbl`, `gold.dim_products_tbl`, and `gold.fact_sales_tbl` materialize the Star Schema inside an atomic transaction with `PRIMARY KEY`, `FOREIGN KEY`, unique natural-key indexes, and covering nonclustered analytical indexes.

### 4. Orchestration & Audit (`dbo.run_full_etl`, `dwh_audit.etl_log`)
- `dbo.run_full_etl` generates a single `UNIQUEIDENTIFIER` (`@run_id`) and executes `bronze.load_bronze`, `silver.load_silver`, and `gold.load_gold` in sequence.
- Every table load writes one row to `dwh_audit.etl_log` recording `run_id`, `layer`, `table_name`, `rows_loaded`, `start_time`, `end_time`, `status`, and `error_message` (logged on `FAILED` inside `CATCH`).
