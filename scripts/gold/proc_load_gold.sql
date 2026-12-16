/*
===============================================================================
Stored Procedure: Load Materialized Gold Layer (Silver & Gold Views -> Gold Tables)
===============================================================================
WHAT THIS DOES:
    Defines `gold.load_gold`, which refreshes the materialized Star Schema
    tables (`gold.dim_customers_tbl`, `gold.dim_products_tbl`,
    `gold.fact_sales_tbl`) inside an atomic transaction, logs each table's row
    count and duration to `dwh_audit.etl_log`, and rolls back + logs failures
    in `TRY...CATCH`.

WHY THIS MATTERS:
    - Clears child fact records (`TRUNCATE TABLE gold.fact_sales_tbl`) before
      deleting parent dimension tables so FOREIGN KEY constraints remain intact
      without dropping indexes or constraints.
    - Materializes `gold.dim_customers` and `gold.dim_products` views as single
      source of truth so view logic and table rows stay 100% consistent.
    - Joins `silver.crm_sales_details` directly against materialized dimensions
      when populating `gold.fact_sales_tbl` so every fact row passes FK checks.

USAGE:
    EXEC gold.load_gold;
===============================================================================
*/

USE DataWarehouse;
GO

CREATE OR ALTER PROCEDURE gold.load_gold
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
        PRINT 'Loading Materialized Gold Layer (run_id: ' + CAST(@run_id AS NVARCHAR(36)) + ')';
        PRINT '================================================';

        BEGIN TRANSACTION;

        -- Clear fact table first (FK child), then dimension tables (FK parents)
        PRINT '>> Clearing gold.fact_sales_tbl, gold.dim_products_tbl, gold.dim_customers_tbl';
        TRUNCATE TABLE gold.fact_sales_tbl;
        DELETE FROM gold.dim_products_tbl;
        DELETE FROM gold.dim_customers_tbl;

        -- --------------------------------------------------------------------
        -- 1. Load gold.dim_customers_tbl
        -- WHAT: Materializes the conformed CRM + ERP customer dimension view.
        -- WHY : Persists surrogate keys and indexed attributes for fast joins.
        -- --------------------------------------------------------------------
        SET @current_table = 'gold.dim_customers_tbl';
        SET @start_time = SYSDATETIME();
        PRINT '>> Inserting Data Into: ' + @current_table;
        INSERT INTO gold.dim_customers_tbl (
            customer_key,
            customer_id,
            customer_number,
            first_name,
            last_name,
            country,
            marital_status,
            gender,
            birthdate,
            create_date
        )
        SELECT
            CAST(customer_key AS INT) AS customer_key,
            customer_id,
            customer_number,
            first_name,
            last_name,
            country,
            marital_status,
            gender,
            birthdate,
            create_date
        FROM gold.dim_customers;
        SET @rows_loaded = @@ROWCOUNT;
        SET @end_time = SYSDATETIME();
        PRINT '>> Rows Loaded  : ' + CAST(@rows_loaded AS NVARCHAR(20));
        PRINT '>> Load Duration: ' + CAST(DATEDIFF(MILLISECOND, @start_time, @end_time) AS NVARCHAR(20)) + ' ms';
        PRINT '>> -------------';

        DECLARE @cust_rows INT = @rows_loaded, @cust_start DATETIME2 = @start_time, @cust_end DATETIME2 = @end_time;

        -- --------------------------------------------------------------------
        -- 2. Load gold.dim_products_tbl
        -- WHAT: Materializes active CRM + ERP product hierarchy dimension view.
        -- WHY : Supports indexed category/product lookups without re-running LEAD.
        -- --------------------------------------------------------------------
        SET @current_table = 'gold.dim_products_tbl';
        SET @start_time = SYSDATETIME();
        PRINT '>> Inserting Data Into: ' + @current_table;
        INSERT INTO gold.dim_products_tbl (
            product_key,
            product_id,
            product_number,
            product_name,
            category_id,
            category,
            subcategory,
            maintenance,
            cost,
            product_line,
            start_date
        )
        SELECT
            CAST(product_key AS INT) AS product_key,
            product_id,
            product_number,
            product_name,
            category_id,
            category,
            subcategory,
            maintenance,
            cost,
            product_line,
            start_date
        FROM gold.dim_products;
        SET @rows_loaded = @@ROWCOUNT;
        SET @end_time = SYSDATETIME();
        PRINT '>> Rows Loaded  : ' + CAST(@rows_loaded AS NVARCHAR(20));
        PRINT '>> Load Duration: ' + CAST(DATEDIFF(MILLISECOND, @start_time, @end_time) AS NVARCHAR(20)) + ' ms';
        PRINT '>> -------------';

        DECLARE @prod_rows INT = @rows_loaded, @prod_start DATETIME2 = @start_time, @prod_end DATETIME2 = @end_time;

        -- --------------------------------------------------------------------
        -- 3. Load gold.fact_sales_tbl
        -- WHAT: Populates sales line items with FK surrogate keys looked up from
        --       the newly loaded materialized dimension tables.
        -- WHY : Guarantees 100% FK referential integrity against the dimension
        --       tables and leverages covering indexes for analytical queries.
        -- --------------------------------------------------------------------
        SET @current_table = 'gold.fact_sales_tbl';
        SET @start_time = SYSDATETIME();
        PRINT '>> Inserting Data Into: ' + @current_table;
        INSERT INTO gold.fact_sales_tbl (
            order_number,
            product_key,
            customer_key,
            order_date,
            shipping_date,
            due_date,
            sales_amount,
            quantity,
            price
        )
        SELECT
            sd.sls_ord_num  AS order_number,
            pr.product_key  AS product_key,
            cu.customer_key AS customer_key,
            sd.sls_order_dt AS order_date,
            sd.sls_ship_dt  AS shipping_date,
            sd.sls_due_dt   AS due_date,
            sd.sls_sales    AS sales_amount,
            sd.sls_quantity AS quantity,
            sd.sls_price    AS price
        FROM silver.crm_sales_details AS sd
        INNER JOIN gold.dim_products_tbl AS pr
            ON sd.sls_prd_key = pr.product_number
        INNER JOIN gold.dim_customers_tbl AS cu
            ON sd.sls_cust_id = cu.customer_id;
        SET @rows_loaded = @@ROWCOUNT;
        SET @end_time = SYSDATETIME();
        PRINT '>> Rows Loaded  : ' + CAST(@rows_loaded AS NVARCHAR(20));
        PRINT '>> Load Duration: ' + CAST(DATEDIFF(MILLISECOND, @start_time, @end_time) AS NVARCHAR(20)) + ' ms';
        PRINT '>> -------------';

        COMMIT TRANSACTION;

        -- Write audit records after commit so audit rows survive independently
        EXEC dwh_audit.usp_log_etl @run_id, 'gold', 'gold.dim_customers_tbl', @cust_rows, @cust_start, @cust_end, 'SUCCESS', NULL;
        EXEC dwh_audit.usp_log_etl @run_id, 'gold', 'gold.dim_products_tbl',  @prod_rows, @prod_start, @prod_end, 'SUCCESS', NULL;
        EXEC dwh_audit.usp_log_etl @run_id, 'gold', 'gold.fact_sales_tbl',    @rows_loaded, @start_time, @end_time, 'SUCCESS', NULL;

        SET @batch_end_time = SYSDATETIME();
        PRINT '================================================';
        PRINT 'Gold Layer Load Completed';
        PRINT '   - Total Load Duration: ' + CAST(DATEDIFF(MILLISECOND, @batch_start_time, @batch_end_time) AS NVARCHAR(20)) + ' ms';
        PRINT '================================================';
    END TRY
    BEGIN CATCH
        SET @err_msg   = ERROR_MESSAGE();
        SET @err_num   = ERROR_NUMBER();
        SET @err_state = ERROR_STATE();
        SET @err_line  = ERROR_LINE();
        SET @end_time  = SYSDATETIME();
        SET @current_table = ISNULL(@current_table, 'gold.load_gold');
        SET @start_time    = ISNULL(@start_time, ISNULL(@batch_start_time, @end_time));

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        EXEC dwh_audit.usp_log_etl @run_id, 'gold', @current_table, 0, @start_time, @end_time, 'FAILED', @err_msg;

        PRINT '================================================';
        PRINT 'ERROR OCCURRED DURING LOADING GOLD LAYER';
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
