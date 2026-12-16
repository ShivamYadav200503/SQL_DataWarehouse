/*
===============================================================================
Product Analytics: Category Contribution, Top/Bottom Performers & Benchmarks
===============================================================================
WHAT THIS DOES:
    Queries `gold.fact_sales_tbl` and `gold.dim_products_tbl` to analyze:
      1. Revenue, order volume, and share of total revenue by product category.
      2. Top 5 highest-revenue products and Bottom 5 lowest-revenue products.
      3. Each product's revenue performance compared to its category average.

WHY THIS MATTERS:
    Highlights which product lines carry overall revenue, exposes lagging SKUs
    that may require repricing or retirement, and benchmarks products fairly
    against peers within the same category.
===============================================================================
*/

USE DataWarehouse;
GO

-- ============================================================================
-- 1. Revenue by Category
-- WHAT: Summarizes orders, units sold, total revenue, and percentage of overall
--       warehouse revenue per product category.
-- WHY : Measures category concentration and core revenue drivers.
-- ============================================================================
SELECT
    COALESCE(p.category, 'Uncategorized')                                 AS category,
    COUNT(DISTINCT p.product_key)                                         AS active_products_sold,
    COUNT(DISTINCT f.order_number)                                        AS total_orders,
    SUM(f.quantity)                                                       AS total_units_sold,
    SUM(f.sales_amount)                                                   AS total_revenue,
    CAST(SUM(f.sales_amount) * 100.0 / SUM(SUM(f.sales_amount)) OVER () AS DECIMAL(5, 2)) AS revenue_share_pct
FROM gold.fact_sales_tbl AS f
INNER JOIN gold.dim_products_tbl AS p
    ON f.product_key = p.product_key
GROUP BY p.category
ORDER BY total_revenue DESC;

-- ============================================================================
-- 2. Top 5 and Bottom 5 Products by Revenue
-- WHAT: Ranks products by total revenue ascending and descending to isolate
--       the 5 best-selling and 5 lowest-revenue products (among sold products).
-- WHY : Focuses merchandising attention on flagship winners and tail SKUs.
-- ============================================================================
WITH product_revenue AS (
    SELECT
        p.product_key,
        p.product_number,
        p.product_name,
        p.category,
        p.subcategory,
        SUM(f.quantity)     AS total_units_sold,
        SUM(f.sales_amount) AS total_revenue
    FROM gold.fact_sales_tbl AS f
    INNER JOIN gold.dim_products_tbl AS p
        ON f.product_key = p.product_key
    GROUP BY
        p.product_key,
        p.product_number,
        p.product_name,
        p.category,
        p.subcategory
),
ranked_products AS (
    SELECT
        *,
        ROW_NUMBER() OVER (ORDER BY total_revenue DESC, total_units_sold DESC) AS top_rank,
        ROW_NUMBER() OVER (ORDER BY total_revenue ASC,  total_units_sold ASC)  AS bottom_rank
    FROM product_revenue
)
SELECT
    CASE
        WHEN top_rank <= 5 THEN 'Top 5'
        ELSE 'Bottom 5'
    END AS performance_tier,
    CASE
        WHEN top_rank <= 5 THEN top_rank
        ELSE bottom_rank
    END AS tier_rank,
    product_number,
    product_name,
    category,
    subcategory,
    total_units_sold,
    total_revenue
FROM ranked_products
WHERE top_rank <= 5
   OR bottom_rank <= 5
ORDER BY performance_tier DESC, tier_rank ASC;

-- ============================================================================
-- 3. Product Performance vs. Category Average
-- WHAT: Compares each sold product's total revenue against the average total
--       revenue of products in its category, computing dollar variance and
--       a clear status label ('Above Avg', 'At Avg', 'Below Avg').
-- WHY : Prevents high-ticket Bikes from skewing benchmarks for Accessories or
--       Clothing when evaluating SKU performance.
-- ============================================================================
WITH product_totals AS (
    SELECT
        p.category,
        p.subcategory,
        p.product_number,
        p.product_name,
        SUM(f.sales_amount) AS product_revenue
    FROM gold.fact_sales_tbl AS f
    INNER JOIN gold.dim_products_tbl AS p
        ON f.product_key = p.product_key
    GROUP BY
        p.category,
        p.subcategory,
        p.product_number,
        p.product_name
),
product_benchmarks AS (
    SELECT
        category,
        subcategory,
        product_number,
        product_name,
        product_revenue,
        CAST(AVG(CAST(product_revenue AS DECIMAL(18, 2))) OVER (PARTITION BY category) AS DECIMAL(18, 2)) AS category_avg_revenue
    FROM product_totals
)
SELECT TOP (25)
    category,
    subcategory,
    product_number,
    product_name,
    product_revenue,
    category_avg_revenue,
    CAST(product_revenue - category_avg_revenue AS DECIMAL(18, 2)) AS diff_from_category_avg,
    CASE
        WHEN product_revenue > category_avg_revenue THEN 'Above Avg'
        WHEN product_revenue < category_avg_revenue THEN 'Below Avg'
        ELSE 'At Avg'
    END AS performance_vs_avg
FROM product_benchmarks
ORDER BY category, product_revenue DESC;
GO
