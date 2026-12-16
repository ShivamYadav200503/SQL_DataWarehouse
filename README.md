[![Built with Data With Baraa](https://img.shields.io/badge/Built_with-Data_With_Baraa-F5B301?style=for-the-badge)](https://github.com/DataWithBaraa/sql-data-warehouse-project)

# SQL Server Data Warehouse (Medallion Architecture)

An end-to-end SQL Server 2022 data warehouse built in Docker using the **Medallion Architecture** (`Bronze -> Silver -> Gold`). It ingests raw CRM and ERP CSV exports, cleans and reconciles operational data quality issues, exposes both virtual Star Schema views and indexed materialized Gold tables, logs every table load to an audit table, and provides business analytics queries.

---

## Architecture Diagram

```mermaid
flowchart LR
    subgraph Sources["Source CSV Datasets"]
        CRM["CRM CSVs (cust_info, prd_info, sales_details)"]
        ERP["ERP CSVs (CUST_AZ12, LOC_A101, PX_CAT_G1V2)"]
    end

    subgraph Bronze["Bronze Layer (Raw Landing)"]
        B["6 Raw Staging Tables (bronze.*)"]
    end

    subgraph Silver["Silver Layer (Cleansed & Standardized)"]
        S["6 Cleaned Tables (silver.* + dwh_create_date)"]
    end

    subgraph Gold["Gold Layer (Star Schema)"]
        GV["Virtual Views (dim_customers, dim_products, fact_sales)"]
        GT["Materialized Tables (*_tbl with PKs, FKs, Indexes)"]
    end

    subgraph Analytics["Analytics & Quality"]
        AN["Customer, Product & Sales Trend Queries"]
        QA["Silver & Gold Quality Checks"]
    end

    AUDIT["Audit Log (dwh_audit.etl_log)"]
    ORCH["Master ETL (dbo.run_full_etl)"]

    CRM -->|"bronze.load_bronze (BULK INSERT)"| B
    ERP -->|"bronze.load_bronze (BULK INSERT)"| B
    B -->|"silver.load_silver (Dedupe, Trim, Cast, Reconcile)"| S
    S --> GV
    GV -->|"gold.load_gold (Atomic Refresh)"| GT
    GT --> AN
    S --> QA
    GV --> QA
    GT --> QA
    ORCH -.->|"Shared run_id"| B
    ORCH -.->|"Shared run_id"| S
    ORCH -.->|"Shared run_id"| GT
    B -.->|"SUCCESS / FAILED"| AUDIT
    S -.->|"SUCCESS / FAILED"| AUDIT
    GT -.->|"SUCCESS / FAILED"| AUDIT
```

---

## Star Schema Diagram

```mermaid
erDiagram
    gold_dim_customers_tbl ||--o{ gold_fact_sales_tbl : "places orders"
    gold_dim_products_tbl ||--o{ gold_fact_sales_tbl : "sold in line items"

    gold_dim_customers_tbl {
        INT customer_key PK
        INT customer_id UK
        NVARCHAR customer_number UK
        NVARCHAR first_name
        NVARCHAR last_name
        NVARCHAR country
        NVARCHAR marital_status
        NVARCHAR gender
        DATE birthdate
        DATE create_date
        DATETIME2 dwh_load_date
    }

    gold_dim_products_tbl {
        INT product_key PK
        INT product_id
        NVARCHAR product_number UK
        NVARCHAR product_name
        NVARCHAR category_id
        NVARCHAR category
        NVARCHAR subcategory
        NVARCHAR maintenance
        INT cost
        NVARCHAR product_line
        DATE start_date
        DATETIME2 dwh_load_date
    }

    gold_fact_sales_tbl {
        BIGINT sales_key PK
        NVARCHAR order_number
        INT product_key FK
        INT customer_key FK
        DATE order_date
        DATE shipping_date
        DATE due_date
        INT sales_amount
        INT quantity
        INT price
        DATETIME2 dwh_load_date
    }
```

---

## Tech Stack

- **Database Engine:** Microsoft SQL Server 2022 (`mcr.microsoft.com/mssql/server:2022-latest` Developer Edition)
- **Containerization:** Docker & Docker Compose (read-only `./datasets` mount + `.env` secret management)
- **Language:** T-SQL (Stored Procedures, Window Functions, CTEs, Views, Constraints, Covering Indexes)
- **Tooling:** `sqlcmd` (`mssql-tools18`), Git

---

## Folder Structure

```text
├── datasets/
│   ├── source_crm/               # Raw CRM CSV files (cust_info, prd_info, sales_details)
│   └── source_erp/               # Raw ERP CSV files (CUST_AZ12, LOC_A101, PX_CAT_G1V2)
├── docs/
│   ├── architecture.md           # Layer responsibilities, ETL flow, and constraints
│   ├── data_catalog.md           # Full column catalog for Gold views, tables, and audit log
│   ├── naming_conventions.md     # Naming standards for objects, keys, indexes, and procs
│   └── LEARNING_NOTES.md         # Plain-English design notes and 15 interview Q&As
├── scripts/
│   ├── init_database.sql         # Recreates DataWarehouse DB + bronze/silver/gold/dwh_audit schemas
│   ├── run_full_etl.sql          # Master procedure dbo.run_full_etl
│   ├── audit/
│   │   └── ddl_audit.sql         # Creates dwh_audit.etl_log and dwh_audit.usp_log_etl
│   ├── bronze/
│   │   ├── ddl_bronze.sql        # 6 raw landing tables
│   │   └── proc_load_bronze.sql  # TRUNCATE + BULK INSERT with audit & TRY/CATCH logging
│   ├── silver/
│   │   ├── ddl_silver.sql        # 6 cleansed tables with dwh_create_date
│   │   └── proc_load_silver.sql  # Cleaning, deduplication, math fixes, and audit logging
│   ├── gold/
│   │   ├── ddl_gold.sql          # Virtual Star Schema views
│   │   ├── ddl_gold_tables.sql   # Materialized *_tbl tables with PKs, FKs, and indexes
│   │   └── proc_load_gold.sql    # Transactional refresh for Gold materialized tables
│   └── analytics/
│       ├── customer_analysis.sql # Top customers, VIP/Regular/New segments, country & age cohorts
│       ├── product_analysis.sql  # Category share, Top/Bottom 5 SKUs, vs-category benchmarks
│       └── sales_trends.sql      # Monthly revenue, running totals, 3M moving avg, YoY growth
├── tests/
│   ├── quality_checks_silver.sql # Row-level anomaly assertions on Silver tables
│   └── quality_checks_gold.sql   # Key uniqueness, orphan FK, view-vs-table parity, row counts
├── docker-compose.yml
├── .env.example
├── .gitattributes
├── .gitignore
└── LICENSE
```

---

## How to Run It

1. **Create `.env` from `.env.example`** (never commit `.env` to git):
   ```bash
   cp .env.example .env
   # Set a strong MSSQL_SA_PASSWORD in .env
   ```

2. **Start SQL Server 2022 in Docker**:
   ```bash
   docker compose up -d
   ```
   Wait until `docker compose ps` reports `healthy`.

3. **Run the DDL and procedure scripts in order** (using `sqlcmd` inside the container, e.g. via PowerShell or bash stdin):
   1. `scripts/init_database.sql`
   2. `scripts/audit/ddl_audit.sql`
   3. `scripts/bronze/ddl_bronze.sql`
   4. `scripts/bronze/proc_load_bronze.sql`
   5. `scripts/silver/ddl_silver.sql`
   6. `scripts/silver/proc_load_silver.sql`
   7. `scripts/gold/ddl_gold.sql`
   8. `scripts/gold/ddl_gold_tables.sql`
   9. `scripts/gold/proc_load_gold.sql`
   10. `scripts/run_full_etl.sql`

4. **Execute the entire pipeline in one command**:
   ```sql
   EXEC dbo.run_full_etl;
   ```

5. **Run data quality tests and analytics**:
   - Execute `tests/quality_checks_silver.sql` and `tests/quality_checks_gold.sql` (every anomaly check returns 0 rows).
   - Execute `scripts/analytics/customer_analysis.sql`, `scripts/analytics/product_analysis.sql`, and `scripts/analytics/sales_trends.sql`.

---

## What I Added Beyond the Tutorial

- **Structured Audit Logging (`dwh_audit.etl_log`):** Persists `run_id`, `layer`, `table_name`, `rows_loaded`, `start_time`, `end_time`, `status`, and `error_message` for every table load across Bronze, Silver, and Gold, including `FAILED` rows captured inside `BEGIN CATCH`.
- **Materialized Gold Layer (`*_tbl`):** Added `gold.dim_customers_tbl`, `gold.dim_products_tbl`, and `gold.fact_sales_tbl` with `PRIMARY KEY`, `FOREIGN KEY`, unique natural-key indexes, and covering nonclustered indexes refreshed atomically via `gold.load_gold` (while keeping the original views intact).
- **Master ETL Orchestrator (`dbo.run_full_etl`):** Runs `bronze.load_bronze -> silver.load_silver -> gold.load_gold` in strict order under one shared `run_id` and returns an execution summary.
- **Modular Business Analytics (`scripts/analytics/`):** Separate SQL scripts for customer segmentation/cohorts (`customer_analysis.sql`), SKU/category benchmarking (`product_analysis.sql`), and time-series window metrics (`sales_trends.sql`).
- **Extended Quality & Parity Tests (`tests/`):** Added view-vs-table `EXCEPT` parity assertions, `fact_sales_tbl` constraint checks, and unified Bronze/Silver/Gold row-count audits.
- **Dockerized Local Environment:** Configured `docker-compose.yml` for SQL Server 2022 on Linux with read-only `./datasets` volume mounting, `ROWTERMINATOR = '0x0d0a'` handling for CRLF CSVs, healthchecks, and `.env` secret isolation.

---

## Sample Insights (From Verified Pipeline Run)

Observed from running `EXEC dbo.run_full_etl;`, `tests/quality_checks_gold.sql`, and the three analytics scripts (`5,009 ms` end-to-end pipeline runtime; `0` quality check failures):

- **Warehouse Volume:** `18,484` conformed customers (`gold.dim_customers_tbl`), `295` active products (`gold.dim_products_tbl`), and `60,398` sales line items (`gold.fact_sales_tbl`).
- **Total Revenue:** **\$29,351,258** cumulative across `2010-12` through `2014-01`.
- **Category Mix:** **Bikes** drive **96.46%** of total revenue (**\$28,316,272**), followed by **Accessories** (**\$700,262**, 2.39%) and **Clothing** (**\$339,716**, 1.16%).
- **Top & Bottom Products:** Top SKU is `Mountain-200 Black- 46` (**\$1,373,454** across 620 units); lowest revenue sold SKU is `Racing Socks- L` (**\$2,430** across 270 units).
- **Customer Segments:** **VIP** customers (`1,655` customers, 8.95% of base) generated **\$10,773,322** (avg **\$6,509.56** over 21.8 months), **Regular** (`2,198`, 11.89%) generated **\$7,495,783**, and **New** (`14,631`, 79.15%) generated **\$11,087,145**. Top lifetime spenders (`Nichole Nara` and `Kaitlyn Henderson`, France) tied at **\$13,294** each.
- **Growth Trend:** Peak annual revenue occurred in **2013** at **\$16,344,878** (+**179.77%** YoY over 2012's \$5,842,231).

---

## Acknowledgements

This project is based on the SQL Data Warehouse tutorial by Baraa Khatib Salkini (Data With Baraa): https://github.com/DataWithBaraa/sql-data-warehouse-project
The datasets and the base architecture come from that project (MIT License).
