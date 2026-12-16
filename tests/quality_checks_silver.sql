/*
===============================================================================
Data Quality Checks: Silver Layer
===============================================================================
WHAT THIS DOES:
    Runs comprehensive data quality assertions across all 6 Silver tables to
    verify primary-key uniqueness, NULL constraints, whitespace trimming,
    code standardization, date ordering, and sales math reconciliation.

WHY THIS MATTERS:
    Ensures every Silver transformation rule succeeded before data enters Gold
    views and materialized Star Schema tables.
===============================================================================
*/

USE DataWarehouse;
GO

-- ============================================================================
-- 1. silver.crm_cust_info
-- ============================================================================

-- Check: Duplicate or NULL customer primary keys (cst_id)
-- Expected Result: No rows returned
SELECT
    cst_id,
    COUNT(*) AS row_count
FROM silver.crm_cust_info
GROUP BY cst_id
HAVING COUNT(*) > 1 OR cst_id IS NULL;

-- Check: Unwanted leading/trailing spaces in key or customer names
-- Expected Result: No rows returned
SELECT
    cst_id,
    cst_key,
    cst_firstname,
    cst_lastname
FROM silver.crm_cust_info
WHERE cst_key != TRIM(cst_key)
   OR cst_firstname != TRIM(cst_firstname)
   OR cst_lastname != TRIM(cst_lastname);

-- Check: Domain standardization for marital status and gender
-- Expected Result: Only standardized labels ('Married', 'Single', 'n/a' | 'Female', 'Male', 'n/a')
SELECT DISTINCT cst_marital_status FROM silver.crm_cust_info ORDER BY cst_marital_status;
SELECT DISTINCT cst_gndr FROM silver.crm_cust_info ORDER BY cst_gndr;

-- ============================================================================
-- 2. silver.crm_prd_info
-- ============================================================================

-- Check: Duplicate or NULL product primary keys (prd_id)
-- Expected Result: No rows returned
SELECT
    prd_id,
    COUNT(*) AS row_count
FROM silver.crm_prd_info
GROUP BY prd_id
HAVING COUNT(*) > 1 OR prd_id IS NULL;

-- Check: Unwanted spaces in product name, category ID, or product key
-- Expected Result: No rows returned
SELECT
    prd_id,
    cat_id,
    prd_key,
    prd_nm
FROM silver.crm_prd_info
WHERE prd_nm != TRIM(prd_nm)
   OR cat_id != TRIM(cat_id)
   OR prd_key != TRIM(prd_key);

-- Check: NULL or negative product cost
-- Expected Result: No rows returned
SELECT
    prd_id,
    prd_key,
    prd_cost
FROM silver.crm_prd_info
WHERE prd_cost < 0 OR prd_cost IS NULL;

-- Check: Invalid date order (end date earlier than start date)
-- Expected Result: No rows returned
SELECT
    prd_id,
    prd_key,
    prd_start_dt,
    prd_end_dt
FROM silver.crm_prd_info
WHERE prd_end_dt < prd_start_dt;

-- Check: Domain standardization for product line
-- Expected Result: Only 'Mountain', 'Road', 'Other Sales', 'Touring', 'n/a'
SELECT DISTINCT prd_line FROM silver.crm_prd_info ORDER BY prd_line;

-- ============================================================================
-- 3. silver.crm_sales_details
-- ============================================================================

-- Check: Invalid date order (order date after ship or due date, or ship after due date)
-- Expected Result: No rows returned
SELECT
    sls_ord_num,
    sls_prd_key,
    sls_order_dt,
    sls_ship_dt,
    sls_due_dt
FROM silver.crm_sales_details
WHERE sls_order_dt > sls_ship_dt
   OR sls_order_dt > sls_due_dt
   OR sls_ship_dt > sls_due_dt;

-- Check: Sales consistency (sales != quantity * price, or NULL/non-positive values)
-- Expected Result: No rows returned
SELECT
    sls_ord_num,
    sls_prd_key,
    sls_sales,
    sls_quantity,
    sls_price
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

-- Check: Unstripped 'NAS' prefixes, NULL customer IDs, or future birthdates
-- Expected Result: No rows returned
SELECT
    cid,
    bdate,
    gen
FROM silver.erp_cust_az12
WHERE cid IS NULL
   OR cid LIKE 'NAS%'
   OR bdate > GETDATE();

-- Check: Domain standardization for ERP gender
-- Expected Result: Only 'Female', 'Male', 'n/a'
SELECT DISTINCT gen FROM silver.erp_cust_az12 ORDER BY gen;

-- ============================================================================
-- 5. silver.erp_loc_a101
-- ============================================================================

-- Check: Unstripped hyphens in cid, NULL cid, unmapped country codes, or stray spaces
-- Expected Result: No rows returned
SELECT
    cid,
    cntry
FROM silver.erp_loc_a101
WHERE cid IS NULL
   OR cid LIKE '%-%'
   OR cntry IS NULL
   OR cntry != TRIM(cntry)
   OR cntry IN ('', 'DE', 'US', 'USA');

-- Check: Standardized country list
-- Expected Result: Clean full country names and 'n/a'
SELECT DISTINCT cntry FROM silver.erp_loc_a101 ORDER BY cntry;

-- ============================================================================
-- 6. silver.erp_px_cat_g1v2
-- ============================================================================

-- Check: Unwanted spaces in category hierarchy attributes
-- Expected Result: No rows returned
SELECT
    id,
    cat,
    subcat,
    maintenance
FROM silver.erp_px_cat_g1v2
WHERE id != TRIM(id)
   OR cat != TRIM(cat)
   OR subcat != TRIM(subcat)
   OR maintenance != TRIM(maintenance);

-- Check: Maintenance flag domain values
-- Expected Result: Only 'No', 'Yes'
SELECT DISTINCT maintenance FROM silver.erp_px_cat_g1v2 ORDER BY maintenance;
GO
