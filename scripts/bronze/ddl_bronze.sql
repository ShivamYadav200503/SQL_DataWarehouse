/*
===============================================================================
DDL Script: Create Bronze Layer Tables
===============================================================================
WHAT THIS DOES:
    Drops (if present) and recreates the 6 raw landing tables in the 'bronze'
    schema—3 from the CRM source system and 3 from the ERP source system.

WHY THIS MATTERS:
    The Bronze layer acts as an exact, faithful landing zone matching the source
    CSV column structure. Using permissive raw types here (such as INT for
    YYYYMMDD dates in crm_sales_details and NVARCHAR(50) for unnormalized codes)
    prevents ingestion failures caused by dirty source values like '0' or 'USA',
    deferring cleansing and casting to the Silver layer.
===============================================================================
*/

USE DataWarehouse;
GO

-- ============================================================================
-- CRM Source Tables
-- ============================================================================

-- Raw customer master records from CRM (may contain duplicate cst_id rows and trailing spaces)
IF OBJECT_ID('bronze.crm_cust_info', 'U') IS NOT NULL
    DROP TABLE bronze.crm_cust_info;
GO

CREATE TABLE bronze.crm_cust_info (
    cst_id             INT,
    cst_key            NVARCHAR(50),
    cst_firstname      NVARCHAR(50),
    cst_lastname       NVARCHAR(50),
    cst_marital_status NVARCHAR(50),
    cst_gndr           NVARCHAR(50),
    cst_create_date    DATE
);
GO

-- Raw product catalog records from CRM (prd_key embeds both category ID and product key)
IF OBJECT_ID('bronze.crm_prd_info', 'U') IS NOT NULL
    DROP TABLE bronze.crm_prd_info;
GO

CREATE TABLE bronze.crm_prd_info (
    prd_id       INT,
    prd_key      NVARCHAR(50),
    prd_nm       NVARCHAR(50),
    prd_cost     INT,
    prd_line     NVARCHAR(50),
    prd_start_dt DATETIME,
    prd_end_dt   DATETIME
);
GO

-- Raw sales order line items from CRM (dates stored as YYYYMMDD integers; may contain 0s or mismatched sales)
IF OBJECT_ID('bronze.crm_sales_details', 'U') IS NOT NULL
    DROP TABLE bronze.crm_sales_details;
GO

CREATE TABLE bronze.crm_sales_details (
    sls_ord_num  NVARCHAR(50),
    sls_prd_key  NVARCHAR(50),
    sls_cust_id  INT,
    sls_order_dt INT,
    sls_ship_dt  INT,
    sls_due_dt   INT,
    sls_sales    INT,
    sls_quantity INT,
    sls_price    INT
);
GO

-- ============================================================================
-- ERP Source Tables
-- ============================================================================

-- Raw customer location data from ERP (cid contains '-' separator to strip in Silver)
IF OBJECT_ID('bronze.erp_loc_a101', 'U') IS NOT NULL
    DROP TABLE bronze.erp_loc_a101;
GO

CREATE TABLE bronze.erp_loc_a101 (
    cid   NVARCHAR(50),
    cntry NVARCHAR(50)
);
GO

-- Raw customer demographic data from ERP (cid may carry 'NAS' prefix; bdate may hold future dates)
IF OBJECT_ID('bronze.erp_cust_az12', 'U') IS NOT NULL
    DROP TABLE bronze.erp_cust_az12;
GO

CREATE TABLE bronze.erp_cust_az12 (
    cid   NVARCHAR(50),
    bdate DATE,
    gen   NVARCHAR(50)
);
GO

-- Raw product category hierarchy and maintenance flags from ERP
IF OBJECT_ID('bronze.erp_px_cat_g1v2', 'U') IS NOT NULL
    DROP TABLE bronze.erp_px_cat_g1v2;
GO

CREATE TABLE bronze.erp_px_cat_g1v2 (
    id          NVARCHAR(50),
    cat         NVARCHAR(50),
    subcat      NVARCHAR(50),
    maintenance NVARCHAR(50)
);
GO
