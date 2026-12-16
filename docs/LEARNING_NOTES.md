# Learning Notes: Design Decisions, Transformations & Interview Prep

Plain-language notes explaining *why* every layer, transformation, and optimization in this data warehouse exists, followed by 15 likely interview questions and answers.

---

## 1. Core Architectural Decisions

### Why the Medallion Architecture (Bronze -> Silver -> Gold)?
Instead of cleaning CSV files on the fly while querying them, separating the warehouse into three layers gives each stage one clear responsibility:
- **Bronze (Raw Landing):** Copies source CSVs 1:1 with permissive column types (like `INT` for `YYYYMMDD` dates). If a source file has a dirty value like `0` or `USA`, ingestion does not crash—you preserve a faithful audit snapshot of what arrived.
- **Silver (Cleansed & Conformed):** Applies all data cleaning, deduplication, type conversion, and math reconciliation once, storing clean operational tables with a `dwh_create_date` timestamp.
- **Gold (Business Model):** Joins CRM and ERP entities into a business-friendly **Star Schema** (`dim_customers`, `dim_products`, `fact_sales`) so analysts write simple `SUM` / `GROUP BY` queries without worrying about duplicates or code tables.

### Why Surrogate Keys Instead of Natural Keys?
Source systems have messy keys: customer numbers look like `'AW00011000'` in CRM, `'NASAW00011000'` in ERP demographics, and `'AW-00011000'` in ERP location; product keys can repeat across historical price revisions (`prd_id` changes over time for the same `prd_key`).
- **Surrogate keys** (`customer_key`, `product_key`, `sales_key`) are warehouse-owned integers generated sequentially (`ROW_NUMBER()` or `IDENTITY`).
- They keep joins narrow and fast (`INT` vs `NVARCHAR(50)`), insulate BI reports if a source system changes ID formats, and allow multiple historical versions of a product or merged source records to have unambiguous keys.

### Star Schema vs. Snowflake Schema
- **Star Schema (used here):** Fact table (`fact_sales`) sits in the center and links directly to denormalized dimension tables (`dim_customers`, `dim_products`). For example, `dim_products` merges CRM product attributes with ERP category/subcategory/maintenance into one flat table.
- **Snowflake Schema:** Normalizes dimensions into sub-tables (e.g., `dim_products -> dim_subcategory -> dim_category`). That saves a few bytes of storage, but forces analysts and BI tools to write extra joins on every query.
- **Why Star wins for analytics:** Fewer joins, simpler SQL for business users, and faster query plans (especially with covering indexes on materialized Gold tables).

### Views vs. Materialized Tables in Gold
- **Gold Views (`dim_customers`, `dim_products`, `fact_sales`):** Store zero duplicated data and always reflect the latest Silver load automatically. Downside: every query re-executes `LEFT JOIN`s and `ROW_NUMBER()` window functions at read time, and views cannot enforce `PRIMARY KEY` / `FOREIGN KEY` constraints or carry nonclustered indexes.
- **Materialized Gold Tables (`*_tbl`):** Physical tables loaded atomically by `gold.load_gold` directly from the Gold views and Silver sales. They enforce `PRIMARY KEY` + `FOREIGN KEY` integrity, pre-compute `ROW_NUMBER()`, and provide clustered + covering indexes for fast BI queries.
- **Why keep both:** Views serve as the clean single source of truth for transformation logic, while `*_tbl` tables deliver indexed query speed and hard relational integrity—and `tests/quality_checks_gold.sql` verifies 100% parity between them via `EXCEPT`.

---

## 2. Key Transformations Explained

### Why `ROW_NUMBER()` for Customer Deduplication?
In `bronze.crm_cust_info`, 5 `cst_id` values appear multiple times because customers updated their records over time, and 4 rows have `cst_id IS NULL`.
Using `ROW_NUMBER() OVER (PARTITION BY cst_id ORDER BY cst_create_date DESC)` after filtering `WHERE cst_id IS NOT NULL` assigns `1` to the newest snapshot of each customer. Keeping `WHERE flag_last = 1` guarantees exactly 1 row per `cst_id`, reducing 18,493 raw rows to 18,484 unique customers and preventing fact-table fan-out.

### Why `LEAD()` for Product End Dates (`prd_end_dt`)?
Raw `crm_prd_info` tracks cost changes over time (e.g., a bike costing \$500 starting `2011-07-01`, then \$550 starting `2012-07-01`), but its source `prd_end_dt` column had missing or overlapping dates.
`LEAD(prd_start_dt) OVER (PARTITION BY prd_key ORDER BY prd_start_dt) - 1 day` looks forward to the next price version's start date and sets the current row's end date to the day before. The active (latest) version has `LEAD(...) = NULL`, making `WHERE prd_end_dt IS NULL` an exact filter for current products (`295` rows out of `397`).

### Why `TRIM()`, Code Mapping, and CRM-over-ERP Precedence?
- **Whitespace (`TRIM`):** Names like `' Jon'` or `'Yang '` and codes like `'R '` had leading/trailing spaces that break `GROUP BY` and exact string filters.
- **Readable codes:** Turning `'S'`/`'M'` into `'Single'`/`'Married'`, `'DE'`/`'US'`/`'USA'` into `'Germany'`/`'United States'`, and blanks into `'n/a'` prevents dashboard legends from showing cryptic codes.
- **Gender conflict resolution:** Both CRM (`cst_gndr`) and ERP (`gen`) record gender. Treating CRM as the primary system of record and falling back to ERP (`COALESCE(ca.gen, 'n/a')`) only when CRM is `'n/a'` ensures consistent reporting.

### Why Fix Integer Dates and Recalculate Sales Math?
- **Dates:** `crm_sales_details` arrives with integer dates (`20101229`), `0`, and malformed integers like `32154`. Storing them as `INT` in Bronze avoids load failure, and Silver validates `> 0`, `LEN = 8`, and bounds before calling `CONVERT(DATE, CAST(col AS CHAR(8)), 112)`. Future birthdates (`bdate > GETDATE()`) in `erp_cust_az12` are set to `NULL`.
- **Sales math:** 35 raw sales rows had missing/zero/negative `sls_sales`, negative `sls_price` (e.g., `-769`), or mismatched totals. Recomputing `sls_sales = sls_quantity * ABS(sls_price)` when invalid and `sls_price = sls_sales / NULLIF(sls_quantity, 0)` when `<= 0` or `NULL` ensures `sales = quantity * price` holds on all 60,398 rows.

### Why Strip `'NAS'` and `'-'` from ERP Customer IDs, and Split `prd_key`?
- `erp_cust_az12.cid` prefixes 11,042 keys with `'NAS'` (`NASAW00011000`), and `erp_loc_a101.cid` includes hyphens (`AW-00011000`). Stripping `'NAS'` and `'-'` aligns every ERP record to CRM's `AW00011000` format so Gold joins succeed without orphans.
- `crm_prd_info.prd_key` (`CO-RF-FR-R92B-58`) packs both the ERP category (`CO-RF` -> `CO_RF`) and the sales product key (`FR-R92B-58`). Splitting it into `cat_id` and `prd_key` lets Silver join cleanly to both ERP categories and CRM sales.

### Why `ROWTERMINATOR = '0x0d0a'` in Docker SQL Server (Linux)?
Because the source CSVs use Windows CRLF (`\r\n`) endings while the Docker container runs SQL Server on **Linux**. On Linux, SQL Server expects `\n` by default—meaning `\r` leaks into the last column (`'Yes\r'`, `'United States\r'`, or breaking integer parsing). Explicitly specifying `ROWTERMINATOR = '0x0d0a'` strips `\r\n` cleanly (`0` stray `\r` characters verified).

### Why `dwh_audit.etl_log` and `dbo.run_full_etl`?
- `PRINT` statements vanish after a session ends. Logging `run_id`, `layer`, `table_name`, `rows_loaded`, timestamps, `status`, and `error_message` to `dwh_audit.etl_log` gives persistent observability across every execution.
- `dbo.run_full_etl` coordinates Bronze -> Silver -> Gold in one transactionally safe order under a single `run_id`, and `gold.load_gold` clears child `fact_sales_tbl` via `TRUNCATE` before `DELETE` on parent dimension tables so `FOREIGN KEY` constraints never have to be dropped.

---

## 3. Top 15 Interview Questions & Answers

1. **Q: Why use a Medallion Architecture instead of loading CSVs directly into Star Schema tables?**
   **A:** Separating raw ingestion (Bronze), cleansing/conformance (Silver), and dimensional modeling (Gold) isolates failures, preserves raw source snapshots for audit/reprocessing, and keeps business logic modular and testable.

2. **Q: Why is `crm_sales_details.sls_order_dt` stored as `INT` in Bronze instead of `DATE`?**
   **A:** The CSV contains invalid values like `0` and `32154`. Using `DATE` in Bronze would crash `BULK INSERT`; landing raw `INT` in Bronze lets ingestion succeed and shifts safe validation/conversion to Silver.

3. **Q: How did you handle duplicate customers in `crm_cust_info`?**
   **A:** I filtered out rows with `cst_id IS NULL`, then used `ROW_NUMBER() OVER (PARTITION BY cst_id ORDER BY cst_create_date DESC)` and kept only `flag_last = 1`, retaining the most recent record per customer.

4. **Q: Why did you use `LEAD()` on `crm_prd_info`, and what does `prd_end_dt IS NULL` mean?**
   **A:** Raw product end dates overlapped or were missing across historical cost updates. `LEAD(prd_start_dt) - 1 day` creates contiguous non-overlapping date ranges, and `prd_end_dt IS NULL` identifies the single current active version of each SKU.

5. **Q: Why use surrogate keys in `dim_customers` and `dim_products`?**
   **A:** They decouple the warehouse from source-system key formats (`AW000...` vs `NAS...`), support multiple historical product versions cleanly, and speed up fact-to-dimension joins with compact `INT` keys.

6. **Q: What is the difference between a Star Schema and a Snowflake Schema, and which did you build?**
   **A:** I built a Star Schema: a central fact table (`fact_sales`) joined directly to denormalized dimensions (`dim_customers`, `dim_products`). Snowflake normalizes dimensions into sub-tables (like separate category tables), which adds join overhead at query time.

7. **Q: Why keep both Gold views and materialized Gold tables (`*_tbl`)?**
   **A:** Views hold the single source of truth for transformation logic without duplicating code, while materialized `*_tbl` tables add `PRIMARY KEY`, `FOREIGN KEY`, and covering nonclustered indexes so BI queries run fast without re-evaluating joins and window functions.

8. **Q: In SQL Server, why couldn't `gold.load_gold` run `TRUNCATE TABLE` on `gold.dim_customers_tbl`?**
   **A:** SQL Server blocks `TRUNCATE TABLE` on any table referenced by a `FOREIGN KEY` constraint (`fact_sales_tbl -> dim_customers_tbl`), even when empty. `gold.load_gold` truncates `fact_sales_tbl` first, then uses `DELETE` inside a transaction on the dimensions.

9. **Q: How does your `gold.fact_sales` handle missing or inconsistent sales amounts and prices?**
   **A:** In Silver, if `sls_sales` is `NULL`, `<= 0`, or doesn't equal `sls_quantity * ABS(sls_price)`, it is recalculated from `sls_quantity * ABS(sls_price)`. If `sls_price` is `NULL` or `<= 0`, it is derived from `sls_sales / NULLIF(sls_quantity, 0)`.

10. **Q: What problem happens when running `BULK INSERT` of Windows CSVs inside SQL Server on Linux Docker?**
    **A:** Windows CSVs use `\r\n` (CRLF), while Linux SQL Server expects `\n`. Without `ROWTERMINATOR = '0x0d0a'`, trailing `\r` characters stay attached to the last column. Also, Linux paths are case-sensitive (`CUST_AZ12.csv`, not `cust_az12.csv`).

11. **Q: How does your ETL audit logging track end-to-end runs and failures?**
    **A:** `dbo.run_full_etl` creates one `UNIQUEIDENTIFIER` `@run_id` and passes it to Bronze, Silver, and Gold procedures. Each table logs `rows_loaded` (`@@ROWCOUNT`), start/end times, and `SUCCESS` to `dwh_audit.etl_log`; on error, `BEGIN CATCH` rolls back open transactions, logs `FAILED` + `ERROR_MESSAGE()`, and re-throws via `THROW`.

12. **Q: What happens in SQL Server if a table referenced by a stored procedure doesn't exist when the procedure starts?**
    **A:** Deferred name resolution raises a compile error at the procedure's scope, which skips that procedure's own `BEGIN CATCH` and bubbles to the caller. That is why `dbo.run_full_etl` also checks and logs unrecorded failures in its outer `CATCH` block.

13. **Q: How did you validate that materialized Gold tables match the Gold views?**
    **A:** In `tests/quality_checks_gold.sql`, I ran bidirectional/set-difference `EXCEPT` queries comparing `gold.dim_customers`, `gold.dim_products`, and `gold.fact_sales` against their `*_tbl` counterparts (expecting `0 rows`), alongside orphan-FK and math checks.

14. **Q: How did you segment customers in `customer_analysis.sql`?**
    **A:** Using a CTE to compute each customer's `total_spend` and `lifespan_months` (`DATEDIFF(MONTH, MIN(order_date), MAX(order_date))`), classifying `>= 12 months & > $5,000` as `VIP` (1,655 customers), `>= 12 months & <= $5,000` as `Regular` (2,198), and `< 12 months` as `New` (14,631).

15. **Q: How did you prevent database passwords from leaking into Git?**
    **A:** The `MSSQL_SA_PASSWORD` lives only in `.env`, which is excluded in `.gitignore` (`git status --ignored` confirms it is untracked), while `.env.example` provides safe placeholder values and `docker-compose.yml` interpolates `${MSSQL_SA_PASSWORD}` at runtime.
