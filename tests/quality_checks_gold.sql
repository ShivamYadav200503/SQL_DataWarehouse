/*
===============================================================================
Quality Checks & Row Count Verification: Gold Layer & Full Pipeline
===============================================================================
WHAT THIS DOES:
    1. Validates surrogate key uniqueness in `gold.dim_customers` and
       `gold.dim_products`.
    2. Validates Star Schema referential integrity (every fact row in
       `gold.fact_sales` resolves cleanly to valid customer & product keys).
    3. Prints row counts across every Bronze, Silver, and Gold table/view so
       ingestion and deduplication ratios can be audited end-to-end.

WHY THIS MATTERS:
    Broken joins or duplicate dimension keys inflate fact metrics via fan-out
    or drop revenue into NULL dimension buckets. Running these checks verifies
    analytical trustworthiness across the entire Medallion pipeline.
===============================================================================
*/

USE DataWarehouse;
GO

-- ============================================================================
-- 1. Surrogate Key Uniqueness Checks (Expect 0 issues)
-- ============================================================================
SELECT 'dim_customers_duplicate_keys' AS check_name, COUNT(*) AS issue_count
FROM (
    SELECT customer_key
    FROM gold.dim_customers
    GROUP BY customer_key
    HAVING COUNT(*) > 1 OR customer_key IS NULL
) t;

SELECT 'dim_products_duplicate_keys' AS check_name, COUNT(*) AS issue_count
FROM (
    SELECT product_key
    FROM gold.dim_products
    GROUP BY product_key
    HAVING COUNT(*) > 1 OR product_key IS NULL
) t;

-- ============================================================================
-- 2. Fact-to-Dimension Referential Integrity (Expect 0 orphan fact rows)
-- ============================================================================
SELECT 'fact_sales_orphan_keys' AS check_name, COUNT(*) AS issue_count
FROM gold.fact_sales AS f
LEFT JOIN gold.dim_customers AS c
    ON c.customer_key = f.customer_key
LEFT JOIN gold.dim_products AS p
    ON p.product_key = f.product_key
WHERE c.customer_key IS NULL
   OR p.product_key IS NULL;

-- ============================================================================
-- 3. Medallion Layer Row Count Summary (Bronze -> Silver -> Gold)
-- ============================================================================
SELECT 'bronze' AS layer, 'bronze.crm_cust_info'     AS object_name, COUNT(*) AS row_count FROM bronze.crm_cust_info
UNION ALL
SELECT 'bronze', 'bronze.crm_prd_info',      COUNT(*) FROM bronze.crm_prd_info
UNION ALL
SELECT 'bronze', 'bronze.crm_sales_details', COUNT(*) FROM bronze.crm_sales_details
UNION ALL
SELECT 'bronze', 'bronze.erp_cust_az12',     COUNT(*) FROM bronze.erp_cust_az12
UNION ALL
SELECT 'bronze', 'bronze.erp_loc_a101',      COUNT(*) FROM bronze.erp_loc_a101
UNION ALL
SELECT 'bronze', 'bronze.erp_px_cat_g1v2',   COUNT(*) FROM bronze.erp_px_cat_g1v2
UNION ALL
SELECT 'silver', 'silver.crm_cust_info',     COUNT(*) FROM silver.crm_cust_info
UNION ALL
SELECT 'silver', 'silver.crm_prd_info',      COUNT(*) FROM silver.crm_prd_info
UNION ALL
SELECT 'silver', 'silver.crm_sales_details', COUNT(*) FROM silver.crm_sales_details
UNION ALL
SELECT 'silver', 'silver.erp_cust_az12',     COUNT(*) FROM silver.erp_cust_az12
UNION ALL
SELECT 'silver', 'silver.erp_loc_a101',      COUNT(*) FROM silver.erp_loc_a101
UNION ALL
SELECT 'silver', 'silver.erp_px_cat_g1v2',   COUNT(*) FROM silver.erp_px_cat_g1v2
UNION ALL
SELECT 'gold',   'gold.dim_customers',       COUNT(*) FROM gold.dim_customers
UNION ALL
SELECT 'gold',   'gold.dim_products',        COUNT(*) FROM gold.dim_products
UNION ALL
SELECT 'gold',   'gold.fact_sales',          COUNT(*) FROM gold.fact_sales;
GO
