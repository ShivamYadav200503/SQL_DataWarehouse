# Naming Conventions

Standard conventions applied across schemas, tables, views, columns, and stored procedures in `DataWarehouse`.

## General Rules
- Use `snake_case` (lowercase letters and underscores `_`).
- Use clear, business-readable English identifiers and avoid SQL reserved keywords.

## Object Naming by Layer

| Layer | Object Type | Pattern | Examples |
|-------|-------------|---------|----------|
| Bronze | Staging Table | `bronze.<source>_<entity>` | `bronze.crm_cust_info`, `bronze.erp_loc_a101` |
| Silver | Cleansed Table | `silver.<source>_<entity>` | `silver.crm_cust_info`, `silver.erp_loc_a101` |
| Gold | Dimension View | `gold.dim_<entity>` | `gold.dim_customers`, `gold.dim_products` |
| Gold | Fact View | `gold.fact_<entity>` | `gold.fact_sales` |
| ETL | Load Procedure | `<schema>.load_<layer>` | `bronze.load_bronze`, `silver.load_silver` |

## Column Conventions
- **Surrogate Keys:** `<entity>_key` (e.g., `customer_key`, `product_key`) generated in Gold dimension views.
- **Warehouse Metadata:** `dwh_<name>` (e.g., `dwh_create_date`) reserved for pipeline audit columns in Silver.
