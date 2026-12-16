/*
===============================================================================
Sales Trends: Monthly Revenue, YoY Growth, Running Total & Moving Average
===============================================================================
WHAT THIS DOES:
    Queries `gold.fact_sales_tbl` (filtering out 19 legacy rows with NULL
    `order_date`) to evaluate time-series sales performance:
      1. Monthly revenue with cumulative running total and 3-month moving average.
      2. Year-over-Year (YoY) annual revenue growth ($ and %).
      3. Same-month Year-over-Year revenue comparison across calendar years.

WHY THIS MATTERS:
    Running totals track cumulative progress, 3-month moving averages smooth
    monthly seasonality, and YoY comparisons separate true growth from normal
    seasonal cycles.
===============================================================================
*/

USE DataWarehouse;
GO

-- ============================================================================
-- 1. Monthly Revenue, Cumulative Running Total & 3-Month Moving Average
-- WHAT: Groups orders by calendar month (`DATEFROMPARTS`), then uses window
--       frames (`UNBOUNDED PRECEDING` and `2 PRECEDING`) to compute the
--       cumulative revenue curve and smoothed 3-month moving average.
-- WHY : Shows revenue trajectory over time while smoothing short-term spikes.
-- ============================================================================
WITH monthly_sales AS (
    SELECT
        DATEFROMPARTS(YEAR(order_date), MONTH(order_date), 1) AS order_month,
        COUNT(DISTINCT order_number)                          AS total_orders,
        SUM(quantity)                                         AS total_units_sold,
        SUM(sales_amount)                                     AS monthly_revenue
    FROM gold.fact_sales_tbl
    WHERE order_date IS NOT NULL
    GROUP BY DATEFROMPARTS(YEAR(order_date), MONTH(order_date), 1)
)
SELECT
    order_month,
    total_orders,
    total_units_sold,
    monthly_revenue,
    SUM(monthly_revenue) OVER (
        ORDER BY order_month
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS running_total_revenue,
    CAST(
        AVG(CAST(monthly_revenue AS DECIMAL(18, 2))) OVER (
            ORDER BY order_month
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ) AS DECIMAL(18, 2)
    ) AS moving_avg_3m
FROM monthly_sales
ORDER BY order_month;

-- ============================================================================
-- 2. Annual Year-over-Year (YoY) Revenue Growth
-- WHAT: Computes yearly revenue and uses `LAG()` to compare each year against
--       the immediately preceding year in dollar terms and percentage growth.
-- WHY : Quantifies macro annual revenue expansion or contraction.
-- ============================================================================
WITH yearly_sales AS (
    SELECT
        YEAR(order_date)             AS order_year,
        COUNT(DISTINCT order_number) AS total_orders,
        SUM(quantity)                AS total_units_sold,
        SUM(sales_amount)            AS annual_revenue
    FROM gold.fact_sales_tbl
    WHERE order_date IS NOT NULL
    GROUP BY YEAR(order_date)
)
SELECT
    order_year,
    total_orders,
    total_units_sold,
    annual_revenue,
    LAG(annual_revenue) OVER (ORDER BY order_year)                                     AS prior_year_revenue,
    annual_revenue - LAG(annual_revenue) OVER (ORDER BY order_year)                    AS yoy_revenue_diff,
    CAST(
        (annual_revenue - LAG(annual_revenue) OVER (ORDER BY order_year)) * 100.0
        / NULLIF(LAG(annual_revenue) OVER (ORDER BY order_year), 0)
        AS DECIMAL(10, 2)
    ) AS yoy_growth_pct
FROM yearly_sales
ORDER BY order_year;

-- ============================================================================
-- 3. Same-Month Year-over-Year Comparison
-- WHAT: Partitions monthly sales by calendar month number (`1..12`) and
--       compares each month against the same calendar month in the prior year.
-- WHY : Isolates organic growth from seasonal peaks (e.g., Dec vs. prior Dec).
-- ============================================================================
WITH monthly_calendar AS (
    SELECT
        YEAR(order_date)  AS order_year,
        MONTH(order_date) AS order_month_num,
        SUM(sales_amount) AS monthly_revenue
    FROM gold.fact_sales_tbl
    WHERE order_date IS NOT NULL
    GROUP BY YEAR(order_date), MONTH(order_date)
)
SELECT
    order_year,
    order_month_num,
    monthly_revenue,
    LAG(monthly_revenue) OVER (
        PARTITION BY order_month_num
        ORDER BY order_year
    ) AS prior_year_same_month_rev,
    CAST(
        (monthly_revenue - LAG(monthly_revenue) OVER (PARTITION BY order_month_num ORDER BY order_year)) * 100.0
        / NULLIF(LAG(monthly_revenue) OVER (PARTITION BY order_month_num ORDER BY order_year), 0)
        AS DECIMAL(10, 2)
    ) AS same_month_yoy_pct
FROM monthly_calendar
ORDER BY order_year, order_month_num;
GO
