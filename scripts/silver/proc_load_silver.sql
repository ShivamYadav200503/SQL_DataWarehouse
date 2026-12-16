/*
===============================================================================
Stored Procedure: Load Silver Layer (Bronze -> Silver)
===============================================================================
WHAT THIS DOES:
    Defines `silver.load_silver`, which truncates and reloads all 6 Silver
    tables from their corresponding Bronze landing tables while applying
    deduplication, trimming, code normalization, date conversion, financial
    reconciliation, and key alignment. Writes one audit row per table to
    `dwh_audit.etl_log` and records failures in `TRY...CATCH`.

WHY THIS MATTERS:
    Source CRM and ERP files contain dirty operational artifacts (duplicate
    customer IDs, leading/trailing spaces, single-letter codes, integer dates
    with '0' or malformed lengths, missing/negative sales or prices,
    overlapping product histories, and mismatched customer key formats).
    Cleaning and conforming them once in Silver keeps Gold star-schema views
    and tables simple, fast, and reliable.

USAGE:
    EXEC silver.load_silver;
===============================================================================
*/

USE DataWarehouse;
GO

CREATE OR ALTER PROCEDURE silver.load_silver
    @run_id UNIQUEIDENTIFIER = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE
        @start_time       DATETIME2,
        @end_time         DATETIME2,
        @batch_start_time DATETIME2,
        @batch_end_time   DATETIME2,
        @rows_loaded      INT,
        @current_table    NVARCHAR(100),
        @err_msg          NVARCHAR(MAX),
        @err_num          INT,
        @err_state        INT,
        @err_line         INT;

    SET @run_id = ISNULL(@run_id, NEWID());

    BEGIN TRY
        SET @batch_start_time = SYSDATETIME();
        PRINT '================================================';
        PRINT 'Loading Silver Layer (run_id: ' + CAST(@run_id AS NVARCHAR(36)) + ')';
        PRINT '================================================';

        -- ====================================================================
        -- Load Cleansed CRM Tables
        -- ====================================================================
        PRINT '------------------------------------------------';
        PRINT 'Loading CRM Tables';
        PRINT '------------------------------------------------';

        -- --------------------------------------------------------------------
        -- 1. silver.crm_cust_info
        -- WHAT: Deduplicates customers by `cst_id` keeping the latest
        --       `cst_create_date`, filters out NULL `cst_id` garbage rows,
        --       trims whitespace from string fields, and expands marital status
        --       ('S'/'M') and gender ('F'/'M') codes into readable labels.
        -- WHY : Bronze contains 4 rows with NULL customer IDs and 5 duplicate
        --       customer IDs from historical updates; Gold dim_customers needs
        --       exactly one clean row per customer primary key.
        -- --------------------------------------------------------------------
        SET @current_table = 'silver.crm_cust_info';
        SET @start_time = SYSDATETIME();
        PRINT '>> Truncating Table: ' + @current_table;
        TRUNCATE TABLE silver.crm_cust_info;

        PRINT '>> Inserting Data Into: ' + @current_table;
        INSERT INTO silver.crm_cust_info (
            cst_id,
            cst_key,
            cst_firstname,
            cst_lastname,
            cst_marital_status,
            cst_gndr,
            cst_create_date
        )
        SELECT
            cst_id,
            TRIM(cst_key)       AS cst_key,       -- Remove stray whitespace from natural customer key
            TRIM(cst_firstname) AS cst_firstname, -- Trim leading/trailing spaces in first name
            TRIM(cst_lastname)  AS cst_lastname,  -- Trim leading/trailing spaces in last name
            CASE
                WHEN UPPER(TRIM(cst_marital_status)) = 'S' THEN 'Single'
                WHEN UPPER(TRIM(cst_marital_status)) = 'M' THEN 'Married'
                ELSE 'n/a'
            END AS cst_marital_status, -- Map short marital codes to full business labels
            CASE
                WHEN UPPER(TRIM(cst_gndr)) = 'F' THEN 'Female'
                WHEN UPPER(TRIM(cst_gndr)) = 'M' THEN 'Male'
                ELSE 'n/a'
            END AS cst_gndr,           -- Map gender codes to full readable values
            cst_create_date
        FROM (
            SELECT
                *,
                ROW_NUMBER() OVER (
                    PARTITION BY cst_id
                    ORDER BY cst_create_date DESC
                ) AS flag_last         -- Rank customer versions newest-first
            FROM bronze.crm_cust_info
            WHERE cst_id IS NOT NULL   -- Exclude corrupt source rows lacking primary key
        ) AS ranked_customers
        WHERE flag_last = 1;           -- Keep only the latest record per customer
        SET @rows_loaded = @@ROWCOUNT;
        SET @end_time = SYSDATETIME();
        EXEC dwh_audit.usp_log_etl @run_id, 'silver', @current_table, @rows_loaded, @start_time, @end_time, 'SUCCESS', NULL;
        PRINT '>> Rows Loaded  : ' + CAST(@rows_loaded AS NVARCHAR(20));
        PRINT '>> Load Duration: ' + CAST(DATEDIFF(MILLISECOND, @start_time, @end_time) AS NVARCHAR(20)) + ' ms';
        PRINT '>> -------------';

        -- --------------------------------------------------------------------
        -- 2. silver.crm_prd_info
        -- WHAT: Splits composite `prd_key` into `cat_id` (first 5 chars with
        --       '-' replaced by '_') and sales-matching `prd_key` (chars 7+),
        --       replaces NULL `prd_cost` with 0, normalizes `prd_line` codes,
        --       casts `prd_start_dt` to DATE, and derives `prd_end_dt` using
        --       `LEAD(prd_start_dt) - 1 day`.
        -- WHY : Source `prd_key` combines ERP category ID and CRM product key,
        --       and raw `prd_end_dt` values in CRM are missing/inconsistent
        --       across product cost revisions. Deriving `prd_end_dt` via LEAD
        --       creates clean, non-overlapping validity intervals where NULL
        --       identifies the active product version.
        -- --------------------------------------------------------------------
        SET @current_table = 'silver.crm_prd_info';
        SET @start_time = SYSDATETIME();
        PRINT '>> Truncating Table: ' + @current_table;
        TRUNCATE TABLE silver.crm_prd_info;

        PRINT '>> Inserting Data Into: ' + @current_table;
        INSERT INTO silver.crm_prd_info (
            prd_id,
            cat_id,
            prd_key,
            prd_nm,
            prd_cost,
            prd_line,
            prd_start_dt,
            prd_end_dt
        )
        SELECT
            prd_id,
            REPLACE(SUBSTRING(prd_key, 1, 5), '-', '_') AS cat_id,   -- Align category ID with ERP format (e.g., CO-RF -> CO_RF)
            SUBSTRING(prd_key, 7, LEN(prd_key))         AS prd_key,  -- Extract product key matching crm_sales_details.sls_prd_key
            TRIM(prd_nm)                                AS prd_nm,   -- Remove any accidental padding around product name
            ISNULL(prd_cost, 0)                         AS prd_cost, -- Treat missing product cost as 0 for numeric aggregations
            CASE
                WHEN UPPER(TRIM(prd_line)) = 'M' THEN 'Mountain'
                WHEN UPPER(TRIM(prd_line)) = 'R' THEN 'Road'
                WHEN UPPER(TRIM(prd_line)) = 'S' THEN 'Other Sales'
                WHEN UPPER(TRIM(prd_line)) = 'T' THEN 'Touring'
                ELSE 'n/a'
            END AS prd_line,                                         -- Expand product line abbreviations into descriptive names
            CAST(prd_start_dt AS DATE)                  AS prd_start_dt,
            CAST(
                DATEADD(
                    DAY,
                    -1,
                    LEAD(prd_start_dt) OVER (
                        PARTITION BY prd_key
                        ORDER BY prd_start_dt
                    )
                ) AS DATE
            ) AS prd_end_dt -- End date is 1 day before next version's start date; NULL marks current product
        FROM bronze.crm_prd_info;
        SET @rows_loaded = @@ROWCOUNT;
        SET @end_time = SYSDATETIME();
        EXEC dwh_audit.usp_log_etl @run_id, 'silver', @current_table, @rows_loaded, @start_time, @end_time, 'SUCCESS', NULL;
        PRINT '>> Rows Loaded  : ' + CAST(@rows_loaded AS NVARCHAR(20));
        PRINT '>> Load Duration: ' + CAST(DATEDIFF(MILLISECOND, @start_time, @end_time) AS NVARCHAR(20)) + ' ms';
        PRINT '>> -------------';

        -- --------------------------------------------------------------------
        -- 3. silver.crm_sales_details
        -- WHAT: Converts valid 8-digit YYYYMMDD integer dates (`sls_order_dt`,
        --       `sls_ship_dt`, `sls_due_dt`) into DATE (setting '0' or malformed
        --       values to NULL), recalculates `sls_sales = sls_quantity *
        --       ABS(sls_price)` when NULL/non-positive/mismatched, and derives
        --       `sls_price = sls_sales / NULLIF(sls_quantity, 0)` when NULL or
        --       non-positive.
        -- WHY : Raw sales data contains '0' and 5-digit invalid order dates
        --       (which fail direct DATE casts), negative prices, NULL sales,
        --       and inconsistent totals that would corrupt revenue reporting.
        -- --------------------------------------------------------------------
        SET @current_table = 'silver.crm_sales_details';
        SET @start_time = SYSDATETIME();
        PRINT '>> Truncating Table: ' + @current_table;
        TRUNCATE TABLE silver.crm_sales_details;

        PRINT '>> Inserting Data Into: ' + @current_table;
        INSERT INTO silver.crm_sales_details (
            sls_ord_num,
            sls_prd_key,
            sls_cust_id,
            sls_order_dt,
            sls_ship_dt,
            sls_due_dt,
            sls_sales,
            sls_quantity,
            sls_price
        )
        SELECT
            sls_ord_num,
            sls_prd_key,
            sls_cust_id,
            CASE
                WHEN sls_order_dt <= 0
                  OR LEN(sls_order_dt) != 8
                  OR sls_order_dt < 19000101
                  OR sls_order_dt > 20500101 THEN NULL
                ELSE CONVERT(DATE, CAST(sls_order_dt AS CHAR(8)), 112)
            END AS sls_order_dt, -- Parse YYYYMMDD integer into DATE; null out invalid ints like 0 or 32154
            CASE
                WHEN sls_ship_dt <= 0
                  OR LEN(sls_ship_dt) != 8
                  OR sls_ship_dt < 19000101
                  OR sls_ship_dt > 20500101 THEN NULL
                ELSE CONVERT(DATE, CAST(sls_ship_dt AS CHAR(8)), 112)
            END AS sls_ship_dt,  -- Parse YYYYMMDD integer into DATE safely
            CASE
                WHEN sls_due_dt <= 0
                  OR LEN(sls_due_dt) != 8
                  OR sls_due_dt < 19000101
                  OR sls_due_dt > 20500101 THEN NULL
                ELSE CONVERT(DATE, CAST(sls_due_dt AS CHAR(8)), 112)
            END AS sls_due_dt,   -- Parse YYYYMMDD integer into DATE safely
            CASE
                WHEN sls_sales IS NULL
                  OR sls_sales <= 0
                  OR sls_sales != sls_quantity * ABS(sls_price)
                    THEN sls_quantity * ABS(sls_price)
                ELSE sls_sales
            END AS sls_sales,    -- Reconcile missing, negative, or mathematically inconsistent sales totals
            sls_quantity,
            CASE
                WHEN sls_price IS NULL OR sls_price <= 0
                    THEN sls_sales / NULLIF(sls_quantity, 0)
                ELSE sls_price
            END AS sls_price     -- Derive positive unit price from sales/quantity when missing or negative
        FROM bronze.crm_sales_details;
        SET @rows_loaded = @@ROWCOUNT;
        SET @end_time = SYSDATETIME();
        EXEC dwh_audit.usp_log_etl @run_id, 'silver', @current_table, @rows_loaded, @start_time, @end_time, 'SUCCESS', NULL;
        PRINT '>> Rows Loaded  : ' + CAST(@rows_loaded AS NVARCHAR(20));
        PRINT '>> Load Duration: ' + CAST(DATEDIFF(MILLISECOND, @start_time, @end_time) AS NVARCHAR(20)) + ' ms';
        PRINT '>> -------------';

        -- ====================================================================
        -- Load Cleansed ERP Tables
        -- ====================================================================
        PRINT '------------------------------------------------';
        PRINT 'Loading ERP Tables';
        PRINT '------------------------------------------------';

        -- --------------------------------------------------------------------
        -- 4. silver.erp_cust_az12
        -- WHAT: Strips the legacy 'NAS' prefix from `cid`, replaces future
        --       birthdates (`bdate > GETDATE()`) with NULL, and standardizes
        --       `gen` ('F'/'FEMALE' -> 'Female', 'M'/'MALE' -> 'Male', else 'n/a').
        -- WHY : Over 11,000 ERP customer IDs carry a 'NAS' prefix that prevents
        --       joining against CRM `cst_key` ('AW000...'), future birthdates are
        --       data entry errors, and gender values mix full words and codes.
        -- --------------------------------------------------------------------
        SET @current_table = 'silver.erp_cust_az12';
        SET @start_time = SYSDATETIME();
        PRINT '>> Truncating Table: ' + @current_table;
        TRUNCATE TABLE silver.erp_cust_az12;

        PRINT '>> Inserting Data Into: ' + @current_table;
        INSERT INTO silver.erp_cust_az12 (
            cid,
            bdate,
            gen
        )
        SELECT
            CASE
                WHEN cid LIKE 'NAS%' THEN SUBSTRING(cid, 4, LEN(cid))
                ELSE cid
            END AS cid,   -- Strip 'NAS' system prefix so cid aligns with crm_cust_info.cst_key
            CASE
                WHEN bdate > GETDATE() THEN NULL
                ELSE bdate
            END AS bdate, -- Nullify impossible future birthdates
            CASE
                WHEN UPPER(TRIM(gen)) IN ('F', 'FEMALE') THEN 'Female'
                WHEN UPPER(TRIM(gen)) IN ('M', 'MALE')   THEN 'Male'
                ELSE 'n/a'
            END AS gen    -- Standardize mixed gender codes/labels and blanks to 'Male'/'Female'/'n/a'
        FROM bronze.erp_cust_az12;
        SET @rows_loaded = @@ROWCOUNT;
        SET @end_time = SYSDATETIME();
        EXEC dwh_audit.usp_log_etl @run_id, 'silver', @current_table, @rows_loaded, @start_time, @end_time, 'SUCCESS', NULL;
        PRINT '>> Rows Loaded  : ' + CAST(@rows_loaded AS NVARCHAR(20));
        PRINT '>> Load Duration: ' + CAST(DATEDIFF(MILLISECOND, @start_time, @end_time) AS NVARCHAR(20)) + ' ms';
        PRINT '>> -------------';

        -- --------------------------------------------------------------------
        -- 5. silver.erp_loc_a101
        -- WHAT: Strips '-' from `cid` ('AW-00011000' -> 'AW00011000') and
        --       normalizes country codes ('DE' -> 'Germany', 'US'/'USA' ->
        --       'United States', blank/NULL -> 'n/a').
        -- WHY : ERP location IDs embed a hyphen that breaks joins to CRM
        --       `cst_key`, and country values mix ISO codes with full names.
        -- --------------------------------------------------------------------
        SET @current_table = 'silver.erp_loc_a101';
        SET @start_time = SYSDATETIME();
        PRINT '>> Truncating Table: ' + @current_table;
        TRUNCATE TABLE silver.erp_loc_a101;

        PRINT '>> Inserting Data Into: ' + @current_table;
        INSERT INTO silver.erp_loc_a101 (
            cid,
            cntry
        )
        SELECT
            REPLACE(cid, '-', '') AS cid, -- Remove hyphen separator to match crm_cust_info.cst_key
            CASE
                WHEN TRIM(cntry) = 'DE'             THEN 'Germany'
                WHEN TRIM(cntry) IN ('US', 'USA')   THEN 'United States'
                WHEN TRIM(cntry) = '' OR cntry IS NULL THEN 'n/a'
                ELSE TRIM(cntry)
            END AS cntry -- Standardize country codes and whitespace-only values
        FROM bronze.erp_loc_a101;
        SET @rows_loaded = @@ROWCOUNT;
        SET @end_time = SYSDATETIME();
        EXEC dwh_audit.usp_log_etl @run_id, 'silver', @current_table, @rows_loaded, @start_time, @end_time, 'SUCCESS', NULL;
        PRINT '>> Rows Loaded  : ' + CAST(@rows_loaded AS NVARCHAR(20));
        PRINT '>> Load Duration: ' + CAST(DATEDIFF(MILLISECOND, @start_time, @end_time) AS NVARCHAR(20)) + ' ms';
        PRINT '>> -------------';

        -- --------------------------------------------------------------------
        -- 6. silver.erp_px_cat_g1v2
        -- WHAT: Copies ERP product categories into Silver while trimming text
        --       columns to protect against trailing whitespace.
        -- WHY : Ensures clean, exact category/subcategory/maintenance values
        --       for Gold product enrichment and adds `dwh_create_date` lineage.
        -- --------------------------------------------------------------------
        SET @current_table = 'silver.erp_px_cat_g1v2';
        SET @start_time = SYSDATETIME();
        PRINT '>> Truncating Table: ' + @current_table;
        TRUNCATE TABLE silver.erp_px_cat_g1v2;

        PRINT '>> Inserting Data Into: ' + @current_table;
        INSERT INTO silver.erp_px_cat_g1v2 (
            id,
            cat,
            subcat,
            maintenance
        )
        SELECT
            TRIM(id)          AS id,
            TRIM(cat)         AS cat,
            TRIM(subcat)      AS subcat,
            TRIM(maintenance) AS maintenance
        FROM bronze.erp_px_cat_g1v2;
        SET @rows_loaded = @@ROWCOUNT;
        SET @end_time = SYSDATETIME();
        EXEC dwh_audit.usp_log_etl @run_id, 'silver', @current_table, @rows_loaded, @start_time, @end_time, 'SUCCESS', NULL;
        PRINT '>> Rows Loaded  : ' + CAST(@rows_loaded AS NVARCHAR(20));
        PRINT '>> Load Duration: ' + CAST(DATEDIFF(MILLISECOND, @start_time, @end_time) AS NVARCHAR(20)) + ' ms';
        PRINT '>> -------------';

        SET @batch_end_time = SYSDATETIME();
        PRINT '================================================';
        PRINT 'Silver Layer Load Completed';
        PRINT '   - Total Load Duration: ' + CAST(DATEDIFF(MILLISECOND, @batch_start_time, @batch_end_time) AS NVARCHAR(20)) + ' ms';
        PRINT '================================================';
    END TRY
    BEGIN CATCH
        SET @err_msg   = ERROR_MESSAGE();
        SET @err_num   = ERROR_NUMBER();
        SET @err_state = ERROR_STATE();
        SET @err_line  = ERROR_LINE();
        SET @end_time  = SYSDATETIME();
        SET @current_table = ISNULL(@current_table, 'silver.load_silver');
        SET @start_time    = ISNULL(@start_time, ISNULL(@batch_start_time, @end_time));

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        EXEC dwh_audit.usp_log_etl @run_id, 'silver', @current_table, 0, @start_time, @end_time, 'FAILED', @err_msg;

        PRINT '================================================';
        PRINT 'ERROR OCCURRED DURING LOADING SILVER LAYER';
        PRINT 'Failed Table  : ' + @current_table;
        PRINT 'Error Message : ' + @err_msg;
        PRINT 'Error Number  : ' + CAST(@err_num AS NVARCHAR(20));
        PRINT 'Error State   : ' + CAST(@err_state AS NVARCHAR(20));
        PRINT 'Error Line    : ' + CAST(@err_line AS NVARCHAR(20));
        PRINT '================================================';
        THROW;
    END CATCH
END;
GO
