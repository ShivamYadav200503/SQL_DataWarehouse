# Naming Conventions

Consistent naming standards used across schemas, tables, views, columns, constraints, indexes, and stored procedures in `DataWarehouse`.

## 1. General Rules
- **Case & Separator:** Use `snake_case` (lowercase letters and underscores `_`) for all database object and column identifiers.
- **Language:** Use descriptive English names aligned with business terminology in the Gold layer and source terminology in Bronze/Silver.
- **Keywords:** Avoid SQL Server reserved keywords for table, view, and column names.

## 2. Schema & Object Patterns

| Layer / Schema | Object Type | Pattern | Examples |
|---|---|---|---|
| `bronze` | Raw Landing Table | `bronze.<sourcesystem>_<entity>` | `bronze.crm_cust_info`, `bronze.erp_loc_a101` |
| `silver` | Cleansed Table | `silver.<sourcesystem>_<entity>` | `silver.crm_cust_info`, `silver.erp_cust_az12` |
| `gold` | Dimension View | `gold.dim_<entity>` | `gold.dim_customers`, `gold.dim_products` |
| `gold` | Fact View | `gold.fact_<entity>` | `gold.fact_sales` |
| `gold` | Materialized Table | `gold.<view_name>_tbl` | `gold.dim_customers_tbl`, `gold.fact_sales_tbl` |
| `dwh_audit` | Audit Table | `dwh_audit.<purpose>` | `dwh_audit.etl_log` |
| Procedures | Layer Load Proc | `<schema>.load_<layer>` | `bronze.load_bronze`, `silver.load_silver`, `gold.load_gold` |
| Procedures | Utility / Master Proc | `<schema>.usp_<action>` / `dbo.run_full_etl` | `dwh_audit.usp_log_etl`, `dbo.run_full_etl` |

## 3. Column Conventions
- **Surrogate Keys:** `<singular_entity>_key` (e.g., `customer_key`, `product_key`, `sales_key`).
- **Natural / Source Keys:** Preserved as `<entity>_id` or `<entity>_number` in Gold (`customer_id`, `customer_number`, `product_number`).
- **Technical Metadata Columns:** Prefixed with `dwh_` (`dwh_create_date` in Silver tables, `dwh_load_date` in materialized Gold tables).

## 4. Constraint & Index Conventions
- **Primary Keys:** `PK_<schema>_<table>` (e.g., `PK_gold_dim_customers_tbl`)
- **Foreign Keys:** `FK_<child_table>_<parent_entity>` (e.g., `FK_gold_fact_sales_tbl_customers`)
- **Default Constraints:** `DF_<schema>_<table>_<purpose>` (e.g., `DF_gold_fact_sales_tbl_load_date`)
- **Unique Indexes:** `UX_<schema>_<table>_<column>` (e.g., `UX_gold_dim_products_tbl_product_number`)
- **Nonclustered Indexes:** `IX_<schema>_<table>_<column>` (e.g., `IX_gold_fact_sales_tbl_order_date`)
