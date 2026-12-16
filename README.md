# SQL Server Data Warehouse (Medallion Architecture)

A SQL Server 2022 data warehouse project implementing the **Medallion Architecture** (`Bronze -> Silver -> Gold`) in Docker, built from CRM and ERP CSV datasets and modeled into an analytical Star Schema.

> Built following the open-source MIT-licensed tutorial by **Baraa Khatib Salkini** ([DataWithBaraa/sql-data-warehouse-project](https://github.com/DataWithBaraa/sql-data-warehouse-project)).

## Project Structure

```text
├── datasets/
│   ├── source_crm/            # Raw CRM CSV exports (cust_info, prd_info, sales_details)
│   └── source_erp/            # Raw ERP CSV exports (CUST_AZ12, LOC_A101, PX_CAT_G1V2)
├── docs/
│   ├── architecture.md        # Medallion pipeline design and transformation summary
│   ├── data_catalog.md        # Gold layer Star Schema field definitions
│   └── naming_conventions.md  # Schema, table, view, and column naming standards
├── scripts/
│   ├── init_database.sql      # Creates DataWarehouse DB and bronze/silver/gold schemas
│   ├── bronze/
│   │   ├── ddl_bronze.sql
│   │   └── proc_load_bronze.sql
│   ├── silver/
│   │   ├── ddl_silver.sql
│   │   └── proc_load_silver.sql
│   ├── gold/
│   │   └── ddl_gold.sql
│   └── analytics/
│       └── sales_analytics.sql
├── tests/
│   ├── quality_checks_silver.sql
│   └── quality_checks_gold.sql
├── docker-compose.yml         # SQL Server 2022 container with mounted datasets/
├── .env.example               # Template for local SA password configuration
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

3. **Run the pipeline end-to-end** using `sqlcmd` inside the container:
   - Execute `scripts/init_database.sql`
   - Execute `scripts/bronze/ddl_bronze.sql` and `scripts/bronze/proc_load_bronze.sql`, then `EXEC bronze.load_bronze;`
   - Execute `scripts/silver/ddl_silver.sql` and `scripts/silver/proc_load_silver.sql`, then `EXEC silver.load_silver;`
   - Execute `scripts/gold/ddl_gold.sql`
   - Run `tests/quality_checks_silver.sql`, `tests/quality_checks_gold.sql`, and `scripts/analytics/sales_analytics.sql`
