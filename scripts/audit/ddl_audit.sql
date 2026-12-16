/*
===============================================================================
DDL Script: Create Audit Schema & ETL Logging Objects
===============================================================================
WHAT THIS DOES:
    1. Ensures the `dwh_audit` schema exists.
    2. Creates `dwh_audit.etl_log` to persist one audit record per table per
       ETL execution (`run_id`, `layer`, `table_name`, `rows_loaded`,
       `start_time`, `end_time`, `status`, `error_message`).
    3. Creates helper procedure `dwh_audit.usp_log_etl` so Bronze, Silver, and
       Gold procedures record SUCCESS and FAILED rows consistently.

WHY THIS MATTERS:
    PRINT output disappears once a session closes. Persisting structured ETL
    telemetry enables historical runtime trending, silent row-drop detection,
    and post-mortem debugging when any stage fails inside TRY...CATCH.
===============================================================================
*/

USE DataWarehouse;
GO

IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = 'dwh_audit')
    EXEC ('CREATE SCHEMA dwh_audit;');
GO

IF OBJECT_ID('dwh_audit.etl_log', 'U') IS NOT NULL
    DROP TABLE dwh_audit.etl_log;
GO

CREATE TABLE dwh_audit.etl_log (
    log_id        BIGINT           IDENTITY(1,1) NOT NULL,
    run_id        UNIQUEIDENTIFIER NOT NULL,
    layer         NVARCHAR(20)     NOT NULL,
    table_name    NVARCHAR(100)    NOT NULL,
    rows_loaded   INT              NULL,
    start_time    DATETIME2        NOT NULL,
    end_time      DATETIME2        NULL,
    status        NVARCHAR(20)     NOT NULL,
    error_message NVARCHAR(MAX)    NULL,
    CONSTRAINT PK_dwh_audit_etl_log PRIMARY KEY CLUSTERED (log_id)
);
GO

CREATE NONCLUSTERED INDEX IX_dwh_audit_etl_log_run_id
    ON dwh_audit.etl_log (run_id, layer, start_time)
    INCLUDE (table_name, rows_loaded, status);
GO

CREATE OR ALTER PROCEDURE dwh_audit.usp_log_etl
    @run_id        UNIQUEIDENTIFIER,
    @layer         NVARCHAR(20),
    @table_name    NVARCHAR(100),
    @rows_loaded   INT           = NULL,
    @start_time    DATETIME2,
    @end_time      DATETIME2     = NULL,
    @status        NVARCHAR(20),
    @error_message NVARCHAR(MAX) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    INSERT INTO dwh_audit.etl_log (
        run_id,
        layer,
        table_name,
        rows_loaded,
        start_time,
        end_time,
        status,
        error_message
    )
    VALUES (
        @run_id,
        @layer,
        @table_name,
        @rows_loaded,
        @start_time,
        @end_time,
        @status,
        @error_message
    );
END;
GO
