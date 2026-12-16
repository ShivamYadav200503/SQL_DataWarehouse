/*
===============================================================================
Quality Checks: Silver Layer
===============================================================================
WHAT THIS DOES:
    Validates data integrity, standardization, and business rules across all 6
    Silver tables after `EXEC silver.load_silver;`. Every assertion query should
    return 0 anomalous rows; domain distribution checks confirm standardized
    values only.

WHY THIS MATTERS:
    Catches primary-key duplicates, unstripped whitespace, unmapped domain codes,
    broken date ordering, or mismatched `sales = quantity * price` math before
    data flows into Gold Star Schema views.
===============================================================================
*/

USE DataWarehouse;
GO

-- ============================================================================
-- 1. silver.crm_cust_info
-- ============================================================================
-- Expect 0 rows: no NULL or duplicate customer primary keys
SELECT 'crm_cust_info_pk_issues' AS check_name, COUNT(*) AS issue_count
FROM (
    SELECT cst_id
    FROM silver.crm_cust_info
    GROUP BY cst_id
    HAVING COUNT(*) > 1 OR cst_id IS NULL
) t;

-- Expect 0 rows: no leading/trailing spaces in keys or names
SELECT 'crm_cust_info_whitespace' AS check_name, COUNT(*) AS issue_count
FROM silver.crm_cust_info
WHERE cst_key != TRIM(cst_key)
   OR cst_firstname != TRIM(cst_firstname)
   OR cst_lastname != TRIM(cst_lastname);

-- Expect only standardized values: Single, Married, n/a | Male, Female, n/a
SELECT DISTINCT cst_marital_status FROM silver.crm_cust_info ORDER BY cst_marital_status;
SELECT DISTINCT cst_gndr FROM silver.crm_cust_info ORDER BY cst_gndr;

-- ============================================================================
-- 2. silver.crm_prd_info
-- ============================================================================
-- Expect 0 rows: unique non-null product IDs
SELECT 'crm_prd_info_pk_issues' AS check_name, COUNT(*) AS issue_count
FROM (
    SELECT prd_id
    FROM silver.crm_prd_info
    GROUP BY prd_id
    HAVING COUNT(*) > 1 OR prd_id IS NULL
) t;

-- Expect 0 rows: no whitespace, no negative/NULL costs, no inverted date ranges
SELECT 'crm_prd_info_data_issues' AS check_name, COUNT(*) AS issue_count
FROM silver.crm_prd_info
WHERE prd_nm != TRIM(prd_nm)
   OR prd_cost < 0
   OR prd_cost IS NULL
   OR prd_end_dt < prd_start_dt;

-- Expect only: Mountain, Road, Other Sales, Touring, n/a
SELECT DISTINCT prd_line FROM silver.crm_prd_info ORDER BY prd_line;

-- ============================================================================
-- 3. silver.crm_sales_details
-- ============================================================================
-- Expect 0 rows: order date must not exceed ship or due dates
SELECT 'crm_sales_date_order_issues' AS check_name, COUNT(*) AS issue_count
FROM silver.crm_sales_details
WHERE sls_order_dt > sls_ship_dt
   OR sls_order_dt > sls_due_dt;

-- Expect 0 rows: sales must equal quantity * price and all three must be positive non-null
SELECT 'crm_sales_math_issues' AS check_name, COUNT(*) AS issue_count
FROM silver.crm_sales_details
WHERE sls_sales != sls_quantity * sls_price
   OR sls_sales IS NULL
   OR sls_quantity IS NULL
   OR sls_price IS NULL
   OR sls_sales <= 0
   OR sls_quantity <= 0
   OR sls_price <= 0;

-- ============================================================================
-- 4. silver.erp_cust_az12
-- ============================================================================
-- Expect 0 rows: no unstripped 'NAS' prefixes and no future birthdates
SELECT 'erp_cust_az12_issues' AS check_name, COUNT(*) AS issue_count
FROM silver.erp_cust_az12
WHERE cid LIKE 'NAS%'
   OR bdate > GETDATE();

-- Expect only: Female, Male, n/a
SELECT DISTINCT gen FROM silver.erp_cust_az12 ORDER BY gen;

-- ============================================================================
-- 5. silver.erp_loc_a101
-- ============================================================================
-- Expect 0 rows: no hyphens left in cid
SELECT 'erp_loc_a101_hyphen_issues' AS check_name, COUNT(*) AS issue_count
FROM silver.erp_loc_a101
WHERE cid LIKE '%-%';

-- Expect normalized country names (no 'DE', 'US', 'USA', or blank strings)
SELECT DISTINCT cntry FROM silver.erp_loc_a101 ORDER BY cntry;

-- ============================================================================
-- 6. silver.erp_px_cat_g1v2
-- ============================================================================
-- Expect 0 rows: no leading/trailing spaces in category hierarchy
SELECT 'erp_px_cat_g1v2_whitespace' AS check_name, COUNT(*) AS issue_count
FROM silver.erp_px_cat_g1v2
WHERE cat != TRIM(cat)
   OR subcat != TRIM(subcat)
   OR maintenance != TRIM(maintenance);

SELECT DISTINCT maintenance FROM silver.erp_px_cat_g1v2 ORDER BY maintenance;
GO
