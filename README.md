# SQL Server Data Warehouse (Medallion Architecture)

A SQL Server 2022 data warehouse project implementing the **Medallion Architecture** (`Bronze -> Silver -> Gold`) in Docker, extended with structured **ETL audit logging**, **materialized Gold Star Schema tables** (with primary keys, foreign keys, and indexes), a **single-command orchestrator** (`dbo.run_full_etl`), business analytics suites, and automated data quality checks.

> Built on the open-source MIT-licensed foundation by **Baraa Khatib Salkini** ([DataWithBaraa/sql-data-warehouse-project](https://github.com/DataWithBaraa/sql-data-warehouse-project)).

## Project Structure

```text
├── datasets/
│   ├── source_crm/               # Raw CRM CSV exports (cust_info, prd_info, sales_details)
│   └── source_erp/               # Raw ERP CSV exports (CUST_AZ12, LOC_A101, PX_CAT_G1V2)
├── docs/
│   ├── architecture.md           # Medallion pipeline, audit logging, and materialization design
│   ├── data_catalog.md           # Gold layer views, materialized tables, and audit catalog
│   └── naming_conventions.md     # Schema, table, view, and column naming standards
├── scripts/
│   ├── init_database.sql         # Creates DataWarehouse DB and bronze/silver/gold/dwh_audit schemas
│   ├── run_full_etl.sql          # Master procedure dbo.run_full_etl (Bronze -> Silver -> Gold)
│   ├── audit/
│   │   └── ddl_audit.sql         # Audit table dwh_audit.etl_log and helper usp_log_etl
│   ├── bronze/
│   │   ├── ddl_bronze.sql
│   │   └── proc_load_bronze.sql  # TRUNCATE + BULK INSERT with audit logging & TRY/CATCH
│   ├── silver/
│   │   ├── ddl_silver.sql
│   │   └── proc_load_silver.sql  # Cleansing/conforming ETL with audit logging & TRY/CATCH
│   ├── gold/
│   │   ├── ddl_gold.sql          # Virtual Star Schema views (dim_customers, dim_products, fact_sales)
│   │   ├── ddl_gold_tables.sql   # Materialized *_tbl tables with PKs, FKs, and indexes
│   │   └── proc_load_gold.sql    # Atomic transactional refresh + audit logging
│   └── analytics/
│       ├── customer_analysis.sql # Top customers, VIP/Regular/New segments, country & age cohorts
│       ├── product_analysis.sql  # Category share, top/bottom 5 SKUs, vs-category benchmarks
│       └── sales_trends.sql      # Monthly revenue, running totals, 3M moving avg, YoY growth
├── tests/
│   ├── quality_checks_silver.sql # PK, whitespace, domain, date order, and math checks
│   └── quality_checks_gold.sql   # Surrogate key, orphan FK, view-vs-table parity, row counts
├── docker-compose.yml            # SQL Server 2022 container with mounted datasets/
├── .env.example                  # Template for local SA password configuration
└── .gitignore
```

## Quick Start (Docker + SQL Server 2022)

1. **Configure environment secrets** (never commit `.env`):
   ```bash
   cp .env.example .env
   # Edit .env and set a strong MSSQL_SA_PASSWORD
   ```

2. **Start SQL Server 2022**:
   ```bash
   docker compose up -d
   ```

3. **Deploy DDL & stored procedures**:
   Execute in order:
   - `scripts/init_database.sql`
   - `scripts/audit/ddl_audit.sql`
   - `scripts/bronze/ddl_bronze.sql`, `scripts/bronze/proc_load_bronze.sql`
   - `scripts/silver/ddl_silver.sql`, `scripts/silver/proc_load_silver.sql`
   - `scripts/gold/ddl_gold.sql`, `scripts/gold/ddl_gold_tables.sql`, `scripts/gold/proc_load_gold.sql`
   - `scripts/run_full_etl.sql`

4. **Run the end-to-end ETL pipeline**:
   ```sql
   EXEC dbo.run_full_etl;
   ```

5. **Validate quality & run analytics**:
   - Run `tests/quality_checks_silver.sql` and `tests/quality_checks_gold.sql`
   - Run `scripts/analytics/customer_analysis.sql`, `product_analysis.sql`, and `sales_trends.sql`
