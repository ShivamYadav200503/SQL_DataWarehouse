/*
===============================================================================
Master Stored Procedure: Run Full Medallion ETL (Bronze -> Silver -> Gold)
===============================================================================
WHAT THIS DOES:
    Defines `dbo.run_full_etl`, which generates a shared `@run_id` and executes
    the full Medallion pipeline in strict dependency order:
      1. `bronze.load_bronze @run_id = @run_id` (raw CSV ingestion)
      2. `silver.load_silver @run_id = @run_id` (cleansing & standardization)
      3. `gold.load_gold     @run_id = @run_id` (materialized Star Schema)
    Prints total pipeline duration, outputs the per-table audit summary for
    `@run_id`, and ensures any unlogged failure is captured in `CATCH`.

WHY THIS MATTERS:
    Single-entrypoint orchestration guarantees layer ordering, correlates all
    15 table audit rows under one `run_id`, and prevents downstream Silver/Gold
    layers from running on stale data when an earlier stage fails.

USAGE:
    EXEC dbo.run_full_etl;
===============================================================================
*/

USE DataWarehouse;
GO

CREATE OR ALTER PROCEDURE dbo.run_full_etl
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE
        @run_id     UNIQUEIDENTIFIER = NEWID(),
        @start_time DATETIME2        = SYSDATETIME(),
        @end_time   DATETIME2,
        @err_msg    NVARCHAR(MAX),
        @err_num    INT,
        @err_state  INT,
        @err_line   INT;

    BEGIN TRY
        PRINT '============================================================';
        PRINT 'Starting Full Medallion ETL Pipeline';
        PRINT 'Run ID : ' + CAST(@run_id AS NVARCHAR(36));
        PRINT '============================================================';

        EXEC bronze.load_bronze @run_id = @run_id;
        EXEC silver.load_silver @run_id = @run_id;
        EXEC gold.load_gold     @run_id = @run_id;

        SET @end_time = SYSDATETIME();
        PRINT '============================================================';
        PRINT 'Full Medallion ETL Completed Successfully';
        PRINT 'Total Pipeline Duration : ' + CAST(DATEDIFF(MILLISECOND, @start_time, @end_time) AS NVARCHAR(20)) + ' ms';
        PRINT '============================================================';

        -- Return structured summary of all table loads for this run_id
        SELECT
            run_id,
            layer,
            table_name,
            rows_loaded,
            DATEDIFF(MILLISECOND, start_time, end_time) AS duration_ms,
            status
        FROM dwh_audit.etl_log
        WHERE run_id = @run_id
        ORDER BY log_id;
    END TRY
    BEGIN CATCH
        SET @err_msg   = ERROR_MESSAGE();
        SET @err_num   = ERROR_NUMBER();
        SET @err_state = ERROR_STATE();
        SET @err_line  = ERROR_LINE();
        SET @end_time  = SYSDATETIME();

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        -- Log an orchestrator-level failure if inner proc CATCH did not already record one
        IF NOT EXISTS (
            SELECT 1
            FROM dwh_audit.etl_log
            WHERE run_id = @run_id
              AND status = 'FAILED'
        )
        BEGIN
            EXEC dwh_audit.usp_log_etl @run_id, 'orchestrator', 'dbo.run_full_etl', 0, @start_time, @end_time, 'FAILED', @err_msg;
        END;

        PRINT '============================================================';
        PRINT 'FULL MEDALLION ETL FAILED';
        PRINT 'Run ID        : ' + CAST(@run_id AS NVARCHAR(36));
        PRINT 'Error Message : ' + @err_msg;
        PRINT 'Error Number  : ' + CAST(@err_num AS NVARCHAR(20));
        PRINT 'Error State   : ' + CAST(@err_state AS NVARCHAR(20));
        PRINT 'Error Line    : ' + CAST(@err_line AS NVARCHAR(20));
        PRINT '============================================================';
        THROW;
    END CATCH
END;
GO
