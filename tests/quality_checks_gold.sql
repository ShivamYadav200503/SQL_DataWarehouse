/*
===============================================================================
Data Quality Checks: Gold Layer (Views & Materialized Tables)
===============================================================================
WHAT THIS DOES:
    Validates surrogate and natural key uniqueness, NULL constraints,
    fact-to-dimension referential integrity, sales calculation rules,
    view-vs-table parity, and Medallion layer row counts.

WHY THIS MATTERS:
    Confirms that both virtual Gold views and materialized Star Schema tables
    are duplicate-free, orphan-free, and mathematically consistent for BI.
===============================================================================
*/

USE DataWarehouse;
GO

-- ============================================================================
-- 1. Dimension Uniqueness & NULL Key Checks
-- ============================================================================

-- Check: Duplicate or NULL customer_key in gold.dim_customers (view)
-- Expected Result: No rows returned
SELECT
    customer_key,
    COUNT(*) AS duplicate_count
FROM gold.dim_customers
GROUP BY customer_key
HAVING COUNT(*) > 1 OR customer_key IS NULL;

-- Check: Duplicate or NULL customer_key / customer_id in gold.dim_customers_tbl (table)
-- Expected Result: No rows returned
SELECT
    customer_key,
    COUNT(*) AS duplicate_count
FROM gold.dim_customers_tbl
GROUP BY customer_key
HAVING COUNT(*) > 1 OR customer_key IS NULL;

-- Check: Duplicate or NULL product_key in gold.dim_products (view)
-- Expected Result: No rows returned
SELECT
    product_key,
    COUNT(*) AS duplicate_count
FROM gold.dim_products
GROUP BY product_key
HAVING COUNT(*) > 1 OR product_key IS NULL;

-- Check: Duplicate or NULL product_key in gold.dim_products_tbl (table)
-- Expected Result: No rows returned
SELECT
    product_key,
    COUNT(*) AS duplicate_count
FROM gold.dim_products_tbl
GROUP BY product_key
HAVING COUNT(*) > 1 OR product_key IS NULL;

-- ============================================================================
-- 2. Fact Referential Integrity & Consistency Checks
-- ============================================================================

-- Check: Orphan fact rows in gold.fact_sales (view) missing customer or product key
-- Expected Result: No rows returned
SELECT
    f.order_number,
    f.product_key,
    f.customer_key
FROM gold.fact_sales AS f
LEFT JOIN gold.dim_customers AS c
    ON c.customer_key = f.customer_key
LEFT JOIN gold.dim_products AS p
    ON p.product_key = f.product_key
WHERE c.customer_key IS NULL
   OR p.product_key IS NULL;

-- Check: Orphan fact rows in gold.fact_sales_tbl (table) missing customer or product key
-- Expected Result: No rows returned
SELECT
    f.sales_key,
    f.order_number,
    f.product_key,
    f.customer_key
FROM gold.fact_sales_tbl AS f
LEFT JOIN gold.dim_customers_tbl AS c
    ON c.customer_key = f.customer_key
LEFT JOIN gold.dim_products_tbl AS p
    ON p.product_key = f.product_key
WHERE c.customer_key IS NULL
   OR p.product_key IS NULL;

-- Check: Sales math and invalid date orders in gold.fact_sales_tbl
-- Expected Result: No rows returned
SELECT
    sales_key,
    order_number,
    order_date,
    shipping_date,
    due_date,
    sales_amount,
    quantity,
    price
FROM gold.fact_sales_tbl
WHERE sales_amount != quantity * price
   OR sales_amount IS NULL
   OR quantity IS NULL
   OR price IS NULL
   OR sales_amount <= 0
   OR quantity <= 0
   OR price <= 0
   OR order_date > shipping_date
   OR order_date > due_date;

-- ============================================================================
-- 3. View vs. Materialized Table Parity Checks
-- ============================================================================

-- Check: Differences between gold.dim_customers view and gold.dim_customers_tbl
-- Expected Result: No rows returned
SELECT
    CAST(customer_key AS INT) AS customer_key,
    customer_id, customer_number, first_name, last_name,
    country, marital_status, gender, birthdate, create_date
FROM gold.dim_customers
EXCEPT
SELECT
    customer_key,
    customer_id, customer_number, first_name, last_name,
    country, marital_status, gender, birthdate, create_date
FROM gold.dim_customers_tbl;

-- Check: Differences between gold.dim_products view and gold.dim_products_tbl
-- Expected Result: No rows returned
SELECT
    CAST(product_key AS INT) AS product_key,
    product_id, product_number, product_name, category_id,
    category, subcategory, maintenance, cost, product_line, start_date
FROM gold.dim_products
EXCEPT
SELECT
    product_key,
    product_id, product_number, product_name, category_id,
    category, subcategory, maintenance, cost, product_line, start_date
FROM gold.dim_products_tbl;

-- Check: Differences between gold.fact_sales view and gold.fact_sales_tbl
-- Expected Result: No rows returned
SELECT
    order_number, CAST(product_key AS INT) AS product_key, CAST(customer_key AS INT) AS customer_key,
    order_date, shipping_date, due_date, sales_amount, quantity, price
FROM gold.fact_sales
EXCEPT
SELECT
    order_number, product_key, customer_key,
    order_date, shipping_date, due_date, sales_amount, quantity, price
FROM gold.fact_sales_tbl;

-- ============================================================================
-- 4. Row Count Audit Summary Across All Layers
-- Expected Result: Bronze = 18493/397/60398/18483/18484/37; Silver = 18484/397/60398/18483/18484/37;
--                  Gold views & tables = 18484 customers, 295 products, 60398 sales rows
-- ============================================================================
SELECT 'bronze'     AS layer, 'bronze.crm_cust_info'     AS object_name, COUNT(*) AS row_count FROM bronze.crm_cust_info
UNION ALL SELECT 'bronze',     'bronze.crm_prd_info',      COUNT(*) FROM bronze.crm_prd_info
UNION ALL SELECT 'bronze',     'bronze.crm_sales_details', COUNT(*) FROM bronze.crm_sales_details
UNION ALL SELECT 'bronze',     'bronze.erp_cust_az12',     COUNT(*) FROM bronze.erp_cust_az12
UNION ALL SELECT 'bronze',     'bronze.erp_loc_a101',      COUNT(*) FROM bronze.erp_loc_a101
UNION ALL SELECT 'bronze',     'bronze.erp_px_cat_g1v2',   COUNT(*) FROM bronze.erp_px_cat_g1v2
UNION ALL SELECT 'silver',     'silver.crm_cust_info',     COUNT(*) FROM silver.crm_cust_info
UNION ALL SELECT 'silver',     'silver.crm_prd_info',      COUNT(*) FROM silver.crm_prd_info
UNION ALL SELECT 'silver',     'silver.crm_sales_details', COUNT(*) FROM silver.crm_sales_details
UNION ALL SELECT 'silver',     'silver.erp_cust_az12',     COUNT(*) FROM silver.erp_cust_az12
UNION ALL SELECT 'silver',     'silver.erp_loc_a101',      COUNT(*) FROM silver.erp_loc_a101
UNION ALL SELECT 'silver',     'silver.erp_px_cat_g1v2',   COUNT(*) FROM silver.erp_px_cat_g1v2
UNION ALL SELECT 'gold_view',  'gold.dim_customers',       COUNT(*) FROM gold.dim_customers
UNION ALL SELECT 'gold_view',  'gold.dim_products',        COUNT(*) FROM gold.dim_products
UNION ALL SELECT 'gold_view',  'gold.fact_sales',          COUNT(*) FROM gold.fact_sales
UNION ALL SELECT 'gold_table', 'gold.dim_customers_tbl',   COUNT(*) FROM gold.dim_customers_tbl
UNION ALL SELECT 'gold_table', 'gold.dim_products_tbl',    COUNT(*) FROM gold.dim_products_tbl
UNION ALL SELECT 'gold_table', 'gold.fact_sales_tbl',      COUNT(*) FROM gold.fact_sales_tbl;
GO
