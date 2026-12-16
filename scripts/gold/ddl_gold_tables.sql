/*
===============================================================================
DDL Script: Create Materialized Gold Layer Tables (Star Schema)
===============================================================================
WHAT THIS DOES:
    Drops (in FK-safe dependency order) and recreates the 3 materialized Gold
    Star Schema tables alongside the existing Gold views:
      - gold.dim_customers_tbl (PK: customer_key, unique natural key indexes)
      - gold.dim_products_tbl  (PK: product_key, unique product_number index)
      - gold.fact_sales_tbl    (PK: sales_key, FKs to dims, covering indexes)

WHY THIS MATTERS:
    While Gold views provide zero-storage virtual abstraction, materialized
    tables enforce referential integrity via PRIMARY KEY and FOREIGN KEY
    constraints, eliminate repeated Silver join/ROW_NUMBER overhead on every
    BI query, and accelerate analytical scans with clustered and covering
    nonclustered indexes.
===============================================================================
*/

USE DataWarehouse;
GO

-- Drop fact table first because it holds FOREIGN KEY constraints to dimensions
IF OBJECT_ID('gold.fact_sales_tbl', 'U') IS NOT NULL
    DROP TABLE gold.fact_sales_tbl;
GO

IF OBJECT_ID('gold.dim_products_tbl', 'U') IS NOT NULL
    DROP TABLE gold.dim_products_tbl;
GO

IF OBJECT_ID('gold.dim_customers_tbl', 'U') IS NOT NULL
    DROP TABLE gold.dim_customers_tbl;
GO

-- ============================================================================
-- Materialized Dimension: gold.dim_customers_tbl
-- ============================================================================
CREATE TABLE gold.dim_customers_tbl (
    customer_key    INT           NOT NULL,
    customer_id     INT           NOT NULL,
    customer_number NVARCHAR(50)  NOT NULL,
    first_name      NVARCHAR(50)  NULL,
    last_name       NVARCHAR(50)  NULL,
    country         NVARCHAR(50)  NULL,
    marital_status  NVARCHAR(50)  NULL,
    gender          NVARCHAR(50)  NULL,
    birthdate       DATE          NULL,
    create_date     DATE          NULL,
    dwh_load_date   DATETIME2     NOT NULL CONSTRAINT DF_gold_dim_customers_tbl_load_date DEFAULT SYSDATETIME(),
    CONSTRAINT PK_gold_dim_customers_tbl PRIMARY KEY CLUSTERED (customer_key)
);
GO

CREATE UNIQUE NONCLUSTERED INDEX UX_gold_dim_customers_tbl_customer_id
    ON gold.dim_customers_tbl (customer_id);
GO

CREATE UNIQUE NONCLUSTERED INDEX UX_gold_dim_customers_tbl_customer_number
    ON gold.dim_customers_tbl (customer_number);
GO

CREATE NONCLUSTERED INDEX IX_gold_dim_customers_tbl_country
    ON gold.dim_customers_tbl (country)
    INCLUDE (first_name, last_name, birthdate);
GO

-- ============================================================================
-- Materialized Dimension: gold.dim_products_tbl
-- ============================================================================
CREATE TABLE gold.dim_products_tbl (
    product_key    INT           NOT NULL,
    product_id     INT           NOT NULL,
    product_number NVARCHAR(50)  NOT NULL,
    product_name   NVARCHAR(50)  NULL,
    category_id    NVARCHAR(50)  NULL,
    category       NVARCHAR(50)  NULL,
    subcategory    NVARCHAR(50)  NULL,
    maintenance    NVARCHAR(50)  NULL,
    cost           INT           NULL,
    product_line   NVARCHAR(50)  NULL,
    start_date     DATE          NULL,
    dwh_load_date  DATETIME2     NOT NULL CONSTRAINT DF_gold_dim_products_tbl_load_date DEFAULT SYSDATETIME(),
    CONSTRAINT PK_gold_dim_products_tbl PRIMARY KEY CLUSTERED (product_key)
);
GO

CREATE UNIQUE NONCLUSTERED INDEX UX_gold_dim_products_tbl_product_number
    ON gold.dim_products_tbl (product_number);
GO

CREATE NONCLUSTERED INDEX IX_gold_dim_products_tbl_category
    ON gold.dim_products_tbl (category, subcategory)
    INCLUDE (product_name, cost);
GO

-- ============================================================================
-- Materialized Fact Table: gold.fact_sales_tbl
-- ============================================================================
CREATE TABLE gold.fact_sales_tbl (
    sales_key     BIGINT       IDENTITY(1,1) NOT NULL,
    order_number  NVARCHAR(50) NOT NULL,
    product_key   INT          NOT NULL,
    customer_key  INT          NOT NULL,
    order_date    DATE         NULL,
    shipping_date DATE         NULL,
    due_date      DATE         NULL,
    sales_amount  INT          NULL,
    quantity      INT          NULL,
    price         INT          NULL,
    dwh_load_date DATETIME2    NOT NULL CONSTRAINT DF_gold_fact_sales_tbl_load_date DEFAULT SYSDATETIME(),
    CONSTRAINT PK_gold_fact_sales_tbl PRIMARY KEY CLUSTERED (sales_key),
    CONSTRAINT FK_gold_fact_sales_tbl_customers FOREIGN KEY (customer_key)
        REFERENCES gold.dim_customers_tbl (customer_key),
    CONSTRAINT FK_gold_fact_sales_tbl_products FOREIGN KEY (product_key)
        REFERENCES gold.dim_products_tbl (product_key)
);
GO

CREATE NONCLUSTERED INDEX IX_gold_fact_sales_tbl_order_date
    ON gold.fact_sales_tbl (order_date)
    INCLUDE (sales_amount, quantity, customer_key, product_key);
GO

CREATE NONCLUSTERED INDEX IX_gold_fact_sales_tbl_customer_key
    ON gold.fact_sales_tbl (customer_key)
    INCLUDE (order_date, sales_amount);
GO

CREATE NONCLUSTERED INDEX IX_gold_fact_sales_tbl_product_key
    ON gold.fact_sales_tbl (product_key)
    INCLUDE (sales_amount, quantity);
GO

CREATE NONCLUSTERED INDEX IX_gold_fact_sales_tbl_order_number
    ON gold.fact_sales_tbl (order_number);
GO
