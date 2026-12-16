/*
===============================================================================
Stored Procedure: Load Bronze Layer (Source CSVs -> Bronze Tables)
===============================================================================
WHAT THIS DOES:
    Defines `bronze.load_bronze`, which truncates each of the 6 Bronze staging
    tables and reloads them from CSV files mounted at `/datasets` inside the
    SQL Server Docker container using `BULK INSERT`. Records one audit row per
    table in `dwh_audit.etl_log` (under `@run_id`), logs durations, and writes
    a `FAILED` audit row inside `TRY...CATCH` before re-throwing on error.

WHY THIS MATTERS:
    - `TRUNCATE` + `BULK INSERT` makes the Bronze load idempotent: re-running the
      pipeline produces an exact refresh without duplicate rows.
    - `FIRSTROW = 2` skips the CSV header line; `ROWTERMINATOR = '0x0d0a'`
      explicitly strips Windows CRLF (`\r\n`) endings inside the Linux SQL
      Server container so trailing `\r` characters do not pollute text columns
      or break numeric/date parsing on the last column.
    - Passing an optional `@run_id` correlates Bronze, Silver, and Gold audit
      records under one execution ID when orchestrated by `dbo.run_full_etl`.

USAGE:
    EXEC bronze.load_bronze;
===============================================================================
*/

USE DataWarehouse;
GO

CREATE OR ALTER PROCEDURE bronze.load_bronze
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
        PRINT 'Loading Bronze Layer (run_id: ' + CAST(@run_id AS NVARCHAR(36)) + ')';
        PRINT '================================================';

        -- --------------------------------------------------------------------
        -- Load CRM Source Files
        -- --------------------------------------------------------------------
        PRINT '------------------------------------------------';
        PRINT 'Loading CRM Tables';
        PRINT '------------------------------------------------';

        SET @current_table = 'bronze.crm_cust_info';
        SET @start_time = SYSDATETIME();
        PRINT '>> Truncating Table: ' + @current_table;
        TRUNCATE TABLE bronze.crm_cust_info;

        PRINT '>> Bulk Inserting: ' + @current_table;
        BULK INSERT bronze.crm_cust_info
        FROM '/datasets/source_crm/cust_info.csv'
        WITH (
            FIRSTROW = 2,
            FIELDTERMINATOR = ',',
            ROWTERMINATOR = '0x0d0a',
            TABLOCK
        );
        SET @rows_loaded = @@ROWCOUNT;
        SET @end_time = SYSDATETIME();
        EXEC dwh_audit.usp_log_etl @run_id, 'bronze', @current_table, @rows_loaded, @start_time, @end_time, 'SUCCESS', NULL;
        PRINT '>> Rows Loaded  : ' + CAST(@rows_loaded AS NVARCHAR(20));
        PRINT '>> Load Duration: ' + CAST(DATEDIFF(MILLISECOND, @start_time, @end_time) AS NVARCHAR(20)) + ' ms';
        PRINT '>> -------------';

        SET @current_table = 'bronze.crm_prd_info';
        SET @start_time = SYSDATETIME();
        PRINT '>> Truncating Table: ' + @current_table;
        TRUNCATE TABLE bronze.crm_prd_info;

        PRINT '>> Bulk Inserting: ' + @current_table;
        BULK INSERT bronze.crm_prd_info
        FROM '/datasets/source_crm/prd_info.csv'
        WITH (
            FIRSTROW = 2,
            FIELDTERMINATOR = ',',
            ROWTERMINATOR = '0x0d0a',
            TABLOCK
        );
        SET @rows_loaded = @@ROWCOUNT;
        SET @end_time = SYSDATETIME();
        EXEC dwh_audit.usp_log_etl @run_id, 'bronze', @current_table, @rows_loaded, @start_time, @end_time, 'SUCCESS', NULL;
        PRINT '>> Rows Loaded  : ' + CAST(@rows_loaded AS NVARCHAR(20));
        PRINT '>> Load Duration: ' + CAST(DATEDIFF(MILLISECOND, @start_time, @end_time) AS NVARCHAR(20)) + ' ms';
        PRINT '>> -------------';

        SET @current_table = 'bronze.crm_sales_details';
        SET @start_time = SYSDATETIME();
        PRINT '>> Truncating Table: ' + @current_table;
        TRUNCATE TABLE bronze.crm_sales_details;

        PRINT '>> Bulk Inserting: ' + @current_table;
        BULK INSERT bronze.crm_sales_details
        FROM '/datasets/source_crm/sales_details.csv'
        WITH (
            FIRSTROW = 2,
            FIELDTERMINATOR = ',',
            ROWTERMINATOR = '0x0d0a',
            TABLOCK
        );
        SET @rows_loaded = @@ROWCOUNT;
        SET @end_time = SYSDATETIME();
        EXEC dwh_audit.usp_log_etl @run_id, 'bronze', @current_table, @rows_loaded, @start_time, @end_time, 'SUCCESS', NULL;
        PRINT '>> Rows Loaded  : ' + CAST(@rows_loaded AS NVARCHAR(20));
        PRINT '>> Load Duration: ' + CAST(DATEDIFF(MILLISECOND, @start_time, @end_time) AS NVARCHAR(20)) + ' ms';
        PRINT '>> -------------';

        -- --------------------------------------------------------------------
        -- Load ERP Source Files (filenames are case-sensitive on Linux)
        -- --------------------------------------------------------------------
        PRINT '------------------------------------------------';
        PRINT 'Loading ERP Tables';
        PRINT '------------------------------------------------';

        SET @current_table = 'bronze.erp_loc_a101';
        SET @start_time = SYSDATETIME();
        PRINT '>> Truncating Table: ' + @current_table;
        TRUNCATE TABLE bronze.erp_loc_a101;

        PRINT '>> Bulk Inserting: ' + @current_table;
        BULK INSERT bronze.erp_loc_a101
        FROM '/datasets/source_erp/LOC_A101.csv'
        WITH (
            FIRSTROW = 2,
            FIELDTERMINATOR = ',',
            ROWTERMINATOR = '0x0d0a',
            TABLOCK
        );
        SET @rows_loaded = @@ROWCOUNT;
        SET @end_time = SYSDATETIME();
        EXEC dwh_audit.usp_log_etl @run_id, 'bronze', @current_table, @rows_loaded, @start_time, @end_time, 'SUCCESS', NULL;
        PRINT '>> Rows Loaded  : ' + CAST(@rows_loaded AS NVARCHAR(20));
        PRINT '>> Load Duration: ' + CAST(DATEDIFF(MILLISECOND, @start_time, @end_time) AS NVARCHAR(20)) + ' ms';
        PRINT '>> -------------';

        SET @current_table = 'bronze.erp_cust_az12';
        SET @start_time = SYSDATETIME();
        PRINT '>> Truncating Table: ' + @current_table;
        TRUNCATE TABLE bronze.erp_cust_az12;

        PRINT '>> Bulk Inserting: ' + @current_table;
        BULK INSERT bronze.erp_cust_az12
        FROM '/datasets/source_erp/CUST_AZ12.csv'
        WITH (
            FIRSTROW = 2,
            FIELDTERMINATOR = ',',
            ROWTERMINATOR = '0x0d0a',
            TABLOCK
        );
        SET @rows_loaded = @@ROWCOUNT;
        SET @end_time = SYSDATETIME();
        EXEC dwh_audit.usp_log_etl @run_id, 'bronze', @current_table, @rows_loaded, @start_time, @end_time, 'SUCCESS', NULL;
        PRINT '>> Rows Loaded  : ' + CAST(@rows_loaded AS NVARCHAR(20));
        PRINT '>> Load Duration: ' + CAST(DATEDIFF(MILLISECOND, @start_time, @end_time) AS NVARCHAR(20)) + ' ms';
        PRINT '>> -------------';

        SET @current_table = 'bronze.erp_px_cat_g1v2';
        SET @start_time = SYSDATETIME();
        PRINT '>> Truncating Table: ' + @current_table;
        TRUNCATE TABLE bronze.erp_px_cat_g1v2;

        PRINT '>> Bulk Inserting: ' + @current_table;
        BULK INSERT bronze.erp_px_cat_g1v2
        FROM '/datasets/source_erp/PX_CAT_G1V2.csv'
        WITH (
            FIRSTROW = 2,
            FIELDTERMINATOR = ',',
            ROWTERMINATOR = '0x0d0a',
            TABLOCK
        );
        SET @rows_loaded = @@ROWCOUNT;
        SET @end_time = SYSDATETIME();
        EXEC dwh_audit.usp_log_etl @run_id, 'bronze', @current_table, @rows_loaded, @start_time, @end_time, 'SUCCESS', NULL;
        PRINT '>> Rows Loaded  : ' + CAST(@rows_loaded AS NVARCHAR(20));
        PRINT '>> Load Duration: ' + CAST(DATEDIFF(MILLISECOND, @start_time, @end_time) AS NVARCHAR(20)) + ' ms';
        PRINT '>> -------------';

        SET @batch_end_time = SYSDATETIME();
        PRINT '================================================';
        PRINT 'Bronze Layer Load Completed';
        PRINT '   - Total Load Duration: ' + CAST(DATEDIFF(MILLISECOND, @batch_start_time, @batch_end_time) AS NVARCHAR(20)) + ' ms';
        PRINT '================================================';
    END TRY
    BEGIN CATCH
        SET @err_msg   = ERROR_MESSAGE();
        SET @err_num   = ERROR_NUMBER();
        SET @err_state = ERROR_STATE();
        SET @err_line  = ERROR_LINE();
        SET @end_time  = SYSDATETIME();
        SET @current_table = ISNULL(@current_table, 'bronze.load_bronze');
        SET @start_time    = ISNULL(@start_time, ISNULL(@batch_start_time, @end_time));

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        EXEC dwh_audit.usp_log_etl @run_id, 'bronze', @current_table, 0, @start_time, @end_time, 'FAILED', @err_msg;

        PRINT '================================================';
        PRINT 'ERROR OCCURRED DURING LOADING BRONZE LAYER';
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
