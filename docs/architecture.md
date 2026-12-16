# Data Warehouse Architecture

This warehouse implements the **Medallion Architecture** (`Bronze -> Silver -> Gold`) on **SQL Server 2022** running in Docker, consolidating operational **CRM** and **ERP** CSV exports into an analytical Star Schema.

## Layer Responsibilities

```
Source CSVs (datasets/)
   ├── source_crm: cust_info.csv, prd_info.csv, sales_details.csv
   └── source_erp: CUST_AZ12.csv, LOC_A101.csv, PX_CAT_G1V2.csv
         │
         ▼  [bronze.load_bronze: TRUNCATE + BULK INSERT]
Bronze Layer (Raw Landing Tables)
   └── Exact 1:1 structural copies with permissive source types
         │
         ▼  [silver.load_silver: Cleanse, Dedupe, Standardize, Derive]
Silver Layer (Conformed Operational Tables + dwh_create_date)
   └── Deduplicated, trimmed, typed, and mathematically reconciled tables
         │
         ▼  [SQL Views: Join CRM + ERP, Generate Surrogate Keys]
Gold Layer (Analytical Star Schema Views)
   ├── gold.dim_customers
   ├── gold.dim_products
   └── gold.fact_sales
```

### 1. Bronze Layer (`bronze.*`)
- **Purpose:** Faithful raw snapshot of incoming CRM and ERP CSV files.
- **Loading Pattern:** Full truncate-and-reload via `bronze.load_bronze` using `BULK INSERT` with `ROWTERMINATOR = '0x0d0a'` (stripping CRLF endings inside Linux SQL Server), per-table duration logging, and `TRY/CATCH` error propagation.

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
- **Purpose:** Business-aligned dimensional model (Star Schema) implemented as SQL views.
- **Design:** Generates deterministic surrogate keys (`customer_key`, `product_key`) with `ROW_NUMBER()`, resolves CRM vs. ERP gender precedence, restricts `dim_products` to current active records (`prd_end_dt IS NULL`), and connects `fact_sales` via surrogate keys.
