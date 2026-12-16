# Gold Layer Data Catalog

Business-level schema reference for analytical views in the `gold` schema.

## 1. `gold.dim_customers`
Integrates CRM customer master data with ERP birthdates, fallback gender, and country attributes.

| Column | Data Type | Description |
|--------|-----------|-------------|
| `customer_key` | `BIGINT` / `INT` | Surrogate primary key generated via `ROW_NUMBER()` |
| `customer_id` | `INT` | Natural CRM numeric customer identifier (`cst_id`) |
| `customer_number` | `NVARCHAR(50)` | Natural alphanumeric key (`cst_key`, e.g., `AW00011000`) |
| `first_name` | `NVARCHAR(50)` | Trimmed customer first name |
| `last_name` | `NVARCHAR(50)` | Trimmed customer last name |
| `country` | `NVARCHAR(50)` | Standardized country name from ERP (`n/a` when unknown) |
| `marital_status` | `NVARCHAR(50)` | Standardized status (`Single`, `Married`, `n/a`) |
| `gender` | `NVARCHAR(50)` | Standardized gender (`Male`, `Female`, `n/a`), preferring CRM with ERP fallback |
| `birthdate` | `DATE` | Customer birth date (`NULL` if future date in ERP source) |
| `create_date` | `DATE` | Customer creation date in CRM |

## 2. `gold.dim_products`
Current active product catalog combining CRM product attributes and ERP category hierarchies (`prd_end_dt IS NULL`).

| Column | Data Type | Description |
|--------|-----------|-------------|
| `product_key` | `BIGINT` / `INT` | Surrogate primary key generated via `ROW_NUMBER()` |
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

## 3. `gold.fact_sales`
Sales order line items linked to `gold.dim_customers` and `gold.dim_products` via surrogate keys.

| Column | Data Type | Description |
|--------|-----------|-------------|
| `order_number` | `NVARCHAR(50)` | Sales order identifier (`sls_ord_num`) |
| `product_key` | `BIGINT` / `INT` | Foreign key referencing `gold.dim_products(product_key)` |
| `customer_key` | `BIGINT` / `INT` | Foreign key referencing `gold.dim_customers(customer_key)` |
| `order_date` | `DATE` | Validated order placement date (`NULL` if source integer invalid) |
| `shipping_date` | `DATE` | Order ship date |
| `due_date` | `DATE` | Order payment due date |
| `sales_amount` | `INT` | Reconciled line revenue (`quantity * price`) |
| `quantity` | `INT` | Units ordered |
| `price` | `INT` | Positive unit price |
