/*
===============================================================================
Customer Analytics: Revenue Leaders, Value Segmentation & Demographics
===============================================================================
WHAT THIS DOES:
    Queries the materialized Gold Star Schema (`gold.fact_sales_tbl` and
    `gold.dim_customers_tbl`) to analyze:
      1. Top 10 customers by lifetime revenue.
      2. Customer segmentation (`VIP`, `Regular`, `New`) based on lifetime spend
         and active purchasing lifespan in months.
      3. Customer distribution and revenue across countries and age groups.

WHY THIS MATTERS:
    Identifies high-value accounts for retention, quantifies the size and
    revenue contribution of VIP vs. newer cohorts, and highlights geographic and
    demographic pockets driving sales.
===============================================================================
*/

USE DataWarehouse;
GO

-- ============================================================================
-- 1. Top 10 Customers by Lifetime Revenue
-- WHAT: Ranks customers by total sales amount, showing order count, total
--       units purchased, and first/last order dates.
-- WHY : Pinpoints top revenue-generating customers for loyalty & outreach.
-- ============================================================================
SELECT TOP (10)
    c.customer_key,
    c.customer_number,
    CONCAT(c.first_name, ' ', c.last_name) AS customer_name,
    c.country,
    COUNT(DISTINCT f.order_number)         AS total_orders,
    SUM(f.quantity)                        AS total_units,
    SUM(f.sales_amount)                    AS total_revenue,
    MIN(f.order_date)                      AS first_order_date,
    MAX(f.order_date)                      AS last_order_date
FROM gold.fact_sales_tbl AS f
INNER JOIN gold.dim_customers_tbl AS c
    ON f.customer_key = c.customer_key
GROUP BY
    c.customer_key,
    c.customer_number,
    c.first_name,
    c.last_name,
    c.country
ORDER BY total_revenue DESC, total_orders DESC;

-- ============================================================================
-- 2. Customer Segmentation (VIP / Regular / New)
-- WHAT: Aggregates each customer's total spend and purchasing span in months,
--       then segments them:
--         * VIP     : >= 12 months history AND lifetime spend > 5,000
--         * Regular : >= 12 months history AND lifetime spend <= 5,000
--         * New     : <  12 months history
-- WHY : Distinguishes loyal high-spenders from long-term low-spenders and
--       newly acquired customers to guide targeted marketing campaigns.
-- ============================================================================
WITH customer_spending AS (
    SELECT
        c.customer_key,
        SUM(f.sales_amount) AS total_spend,
        COALESCE(DATEDIFF(MONTH, MIN(f.order_date), MAX(f.order_date)), 0) AS lifespan_months
    FROM gold.fact_sales_tbl AS f
    INNER JOIN gold.dim_customers_tbl AS c
        ON f.customer_key = c.customer_key
    GROUP BY c.customer_key
),
segmented_customers AS (
    SELECT
        customer_key,
        total_spend,
        lifespan_months,
        CASE
            WHEN lifespan_months >= 12 AND total_spend > 5000  THEN 'VIP'
            WHEN lifespan_months >= 12 AND total_spend <= 5000 THEN 'Regular'
            ELSE 'New'
        END AS customer_segment
    FROM customer_spending
)
SELECT
    customer_segment,
    COUNT(*)                                                               AS customer_count,
    CAST(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER () AS DECIMAL(5, 2))        AS customer_share_pct,
    SUM(total_spend)                                                       AS total_segment_revenue,
    CAST(AVG(CAST(total_spend AS DECIMAL(18, 2))) AS DECIMAL(18, 2))       AS avg_lifetime_spend,
    CAST(AVG(CAST(lifespan_months AS DECIMAL(18, 2))) AS DECIMAL(18, 1))   AS avg_lifespan_months
FROM segmented_customers
GROUP BY customer_segment
ORDER BY total_segment_revenue DESC;

-- ============================================================================
-- 3. Customers by Country and Age Group
-- WHAT: Derives exact current age from `birthdate` (accounting for whether
--       the customer's birthday has passed this year), buckets into age bands,
--       and aggregates customer count and revenue by country and age group.
-- WHY : Reveals demographic buying power across regions for localized offers.
-- ============================================================================
WITH customer_demographics AS (
    SELECT
        c.customer_key,
        c.country,
        CASE
            WHEN c.birthdate IS NULL THEN NULL
            ELSE DATEDIFF(YEAR, c.birthdate, GETDATE())
               - CASE
                     WHEN DATEADD(YEAR, DATEDIFF(YEAR, c.birthdate, GETDATE()), c.birthdate) > GETDATE()
                         THEN 1
                     ELSE 0
                 END
        END AS age_years
    FROM gold.dim_customers_tbl AS c
),
customer_age_groups AS (
    SELECT
        customer_key,
        country,
        CASE
            WHEN age_years IS NULL THEN 'Unknown'
            WHEN age_years < 30    THEN 'Under 30'
            WHEN age_years < 40    THEN '30-39'
            WHEN age_years < 50    THEN '40-49'
            WHEN age_years < 60    THEN '50-59'
            ELSE '60+'
        END AS age_group
    FROM customer_demographics
)
SELECT
    cd.country,
    cd.age_group,
    COUNT(DISTINCT cd.customer_key)       AS total_customers,
    COUNT(DISTINCT f.order_number)        AS total_orders,
    COALESCE(SUM(f.sales_amount), 0)      AS total_revenue,
    CAST(
        COALESCE(SUM(f.sales_amount), 0) * 1.0 / NULLIF(COUNT(DISTINCT cd.customer_key), 0)
        AS DECIMAL(18, 2)
    ) AS avg_revenue_per_customer
FROM customer_age_groups AS cd
LEFT JOIN gold.fact_sales_tbl AS f
    ON cd.customer_key = f.customer_key
GROUP BY cd.country, cd.age_group
ORDER BY cd.country, cd.age_group;
GO
