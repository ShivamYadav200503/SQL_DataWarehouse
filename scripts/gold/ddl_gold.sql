/*
===============================================================================
DDL Script: Create Gold Layer Views (Star Schema)
===============================================================================
WHAT THIS DOES:
    Creates three analytics-ready views in the 'gold' schema forming a classic
    Star Schema:
      - gold.dim_customers : Conformed customer dimension (CRM + ERP demographics & location)
      - gold.dim_products  : Current product dimension (CRM products + ERP categories)
      - gold.fact_sales    : Sales transaction fact view linked via surrogate keys

WHY THIS MATTERS:
    Gold exposes clean business terminology, integrates attributes across CRM
    and ERP into unified dimensions, generates surrogate keys (`customer_key`,
    `product_key`) to decouple BI models from source system keys, and presents
    a Star Schema optimized for reporting and analytics.
===============================================================================
*/

USE DataWarehouse;
GO

-- ============================================================================
-- Dimension: gold.dim_customers
-- ============================================================================
-- WHAT: Integrates CRM customer master (`silver.crm_cust_info`) with ERP
--       demographics (`silver.erp_cust_az12`) and location (`silver.erp_loc_a101`).
-- WHY : Gives analysts one conformed customer entity with deterministic
--       surrogate keys (`customer_key`), resolving gender conflicts in favor
--       of CRM while falling back to ERP when CRM has 'n/a'.
IF OBJECT_ID('gold.dim_customers', 'V') IS NOT NULL
    DROP VIEW gold.dim_customers;
GO

CREATE VIEW gold.dim_customers AS
SELECT
    ROW_NUMBER() OVER (ORDER BY ci.cst_id) AS customer_key, -- Surrogate primary key for Star Schema joins
    ci.cst_id                              AS customer_id,
    ci.cst_key                             AS customer_number,
    ci.cst_firstname                       AS first_name,
    ci.cst_lastname                        AS last_name,
    la.cntry                               AS country,
    ci.cst_marital_status                  AS marital_status,
    CASE
        WHEN ci.cst_gndr != 'n/a' THEN ci.cst_gndr          -- CRM is the system of record for gender
        ELSE COALESCE(ca.gen, 'n/a')                        -- Fall back to ERP gender when CRM is unknown
    END                                    AS gender,
    ca.bdate                               AS birthdate,
    ci.cst_create_date                     AS create_date
FROM silver.crm_cust_info AS ci
LEFT JOIN silver.erp_cust_az12 AS ca
    ON ci.cst_key = ca.cid
LEFT JOIN silver.erp_loc_a101 AS la
    ON ci.cst_key = la.cid;
GO

-- ============================================================================
-- Dimension: gold.dim_products
-- ============================================================================
-- WHAT: Enriches active CRM products (`silver.crm_prd_info`) with ERP
--       category hierarchy (`silver.erp_px_cat_g1v2`), assigning surrogate keys.
-- WHY : Filtering `prd_end_dt IS NULL` retains only the current active version
--       of each product (per business scope: latest product snapshot rather
--       than SCD Type 2 history), preventing many-to-one fan-out in fact joins.
IF OBJECT_ID('gold.dim_products', 'V') IS NOT NULL
    DROP VIEW gold.dim_products;
GO

CREATE VIEW gold.dim_products AS
SELECT
    ROW_NUMBER() OVER (ORDER BY pn.prd_start_dt, pn.prd_key) AS product_key, -- Surrogate primary key
    pn.prd_id       AS product_id,
    pn.prd_key      AS product_number,
    pn.prd_nm       AS product_name,
    pn.cat_id       AS category_id,
    pc.cat          AS category,
    pc.subcat       AS subcategory,
    pc.maintenance  AS maintenance,
    pn.prd_cost     AS cost,
    pn.prd_line     AS product_line,
    pn.prd_start_dt AS start_date
FROM silver.crm_prd_info AS pn
LEFT JOIN silver.erp_px_cat_g1v2 AS pc
    ON pn.cat_id = pc.id
WHERE pn.prd_end_dt IS NULL; -- Exclude superseded historical product versions
GO

-- ============================================================================
-- Fact View: gold.fact_sales
-- ============================================================================
-- WHAT: Joins cleansed sales line items (`silver.crm_sales_details`) with
--       `gold.dim_products` and `gold.dim_customers` to replace natural source
--       keys with Gold surrogate keys (`product_key`, `customer_key`).
-- WHY : Surrogate key lookups anchor the Star Schema so BI tools join fact
--       measures (`sales_amount`, `quantity`, `price`) directly to dimensions.
IF OBJECT_ID('gold.fact_sales', 'V') IS NOT NULL
    DROP VIEW gold.fact_sales;
GO

CREATE VIEW gold.fact_sales AS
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
LEFT JOIN gold.dim_products AS pr
    ON sd.sls_prd_key = pr.product_number
LEFT JOIN gold.dim_customers AS cu
    ON sd.sls_cust_id = cu.customer_id;
GO
