/*
===============================================================================
Analytics Queries: Gold Layer Reporting
===============================================================================
WHAT THIS DOES:
    Provides starter analytical queries over the Gold Star Schema views
    (`gold.fact_sales`, `gold.dim_customers`, `gold.dim_products`) covering:
      1. Yearly sales performance & order volume
      2. Revenue breakdown by product category and subcategory
      3. Top 10 customers by total revenue
      4. Customer distribution and revenue by country

WHY THIS MATTERS:
    Demonstrates how the cleansed, conformed Gold layer simplifies BI reporting
    without requiring ad-hoc joins, deduplication, or code normalization.
===============================================================================
*/

USE DataWarehouse;
GO

-- 1. Yearly Sales Trends (excluding rows with missing/invalid order dates)
SELECT
    YEAR(f.order_date)            AS order_year,
    COUNT(DISTINCT f.order_number) AS total_orders,
    COUNT(DISTINCT f.customer_key) AS active_customers,
    SUM(f.quantity)                AS total_units_sold,
    SUM(f.sales_amount)            AS total_revenue
FROM gold.fact_sales AS f
WHERE f.order_date IS NOT NULL
GROUP BY YEAR(f.order_date)
ORDER BY order_year;

-- 2. Product Category & Subcategory Revenue Performance
SELECT
    p.category,
    p.subcategory,
    COUNT(DISTINCT f.order_number) AS total_orders,
    SUM(f.quantity)                AS units_sold,
    SUM(f.sales_amount)            AS total_revenue,
    AVG(f.price)                   AS avg_unit_price
FROM gold.fact_sales AS f
INNER JOIN gold.dim_products AS p
    ON f.product_key = p.product_key
GROUP BY p.category, p.subcategory
ORDER BY total_revenue DESC;

-- 3. Top 10 Customers by Lifetime Revenue
SELECT TOP (10)
    c.customer_key,
    c.customer_number,
    CONCAT(c.first_name, ' ', c.last_name) AS customer_name,
    c.country,
    COUNT(DISTINCT f.order_number)         AS total_orders,
    SUM(f.sales_amount)                    AS total_revenue
FROM gold.fact_sales AS f
INNER JOIN gold.dim_customers AS c
    ON f.customer_key = c.customer_key
GROUP BY
    c.customer_key,
    c.customer_number,
    c.first_name,
    c.last_name,
    c.country
ORDER BY total_revenue DESC;

-- 4. Revenue & Customer Count by Country
SELECT
    c.country,
    COUNT(DISTINCT c.customer_key) AS total_customers,
    COUNT(DISTINCT f.order_number) AS total_orders,
    SUM(f.sales_amount)            AS total_revenue
FROM gold.fact_sales AS f
INNER JOIN gold.dim_customers AS c
    ON f.customer_key = c.customer_key
GROUP BY c.country
ORDER BY total_revenue DESC;
GO
