-- ============================================================
-- SQL Analytics — Superstore Dataset
-- PostgreSQL | 9,994 retail orders | 2014-2017
-- ============================================================


-- ============================================================
-- SECTION 1: HAVING vs WHERE
-- ============================================================

-- Query 1: WHERE filters rows BEFORE grouping
-- Only looks at West region orders, then calculates profit per category
SELECT category, ROUND(SUM(profit)::numeric, 2) AS total_profit
FROM superstore
WHERE region = 'West'
GROUP BY category;


-- Query 2: HAVING filters groups AFTER grouping
-- First groups all orders by category, then keeps only categories with profit > $100k
SELECT category, ROUND(SUM(profit)::numeric, 2) AS total_profit
FROM superstore
GROUP BY category
HAVING SUM(profit) > 100000;


-- Query 3: WHERE and HAVING together
-- Excludes high-discount orders first (WHERE), then groups,
-- then keeps only profitable category/region combos (HAVING)
SELECT category,
       region,
       ROUND(SUM(profit)::numeric, 2) AS total_profit,
       COUNT(*) AS order_count
FROM superstore
WHERE discount < 0.5
GROUP BY category, region
HAVING SUM(profit) > 10000
ORDER BY total_profit DESC;


-- ============================================================
-- SECTION 2: WINDOW FUNCTIONS
-- ============================================================

-- Query 4: ROW_NUMBER — assigns unique sequential rank to every row
-- No ties — if two customers have equal sales, one gets 1 and other gets 2
SELECT customer_name,
       region,
       ROUND(SUM(sales)::numeric, 2) AS total_sales,
       ROW_NUMBER() OVER (ORDER BY SUM(sales) DESC) AS row_num
FROM superstore
GROUP BY customer_name, region
ORDER BY total_sales DESC
LIMIT 10;


-- Query 5: RANK vs DENSE_RANK — both handle ties differently
-- RANK skips numbers after a tie (1,2,2,4)
-- DENSE_RANK never skips numbers (1,2,2,3)
SELECT customer_name,
       ROUND(SUM(sales)::numeric, 2) AS total_sales,
       RANK() OVER (ORDER BY SUM(sales) DESC) AS sales_rank,
       DENSE_RANK() OVER (ORDER BY SUM(sales) DESC) AS dense_rank
FROM superstore
GROUP BY customer_name
ORDER BY sales_rank
LIMIT 10;


-- Query 6: PARTITION BY — ranks customers within their own region
-- Each region gets its own ranking starting from 1
-- Shows individual sales AND total regional sales on the same row
SELECT customer_name,
       region,
       ROUND(SUM(sales)::numeric, 2) AS customer_sales,
       ROUND(SUM(SUM(sales)) OVER (PARTITION BY region)::numeric, 2) AS region_total_sales,
       RANK() OVER (PARTITION BY region ORDER BY SUM(sales) DESC) AS rank_within_region
FROM superstore
GROUP BY customer_name, region
ORDER BY region, rank_within_region
LIMIT 20;


-- Query 7: LAG — compares each day's sales to the previous day
-- LAG looks back one row, LEAD looks forward one row
-- Used for day-over-day, month-over-month change calculations
SELECT order_date,
       ROUND(SUM(sales)::numeric, 2) AS daily_sales,
       ROUND(LAG(SUM(sales)) OVER (ORDER BY order_date)::numeric, 2) AS previous_day_sales,
       ROUND((SUM(sales) - LAG(SUM(sales)) OVER (ORDER BY order_date))::numeric, 2) AS day_over_day_change
FROM superstore
GROUP BY order_date
ORDER BY order_date
LIMIT 15;


-- ============================================================
-- SECTION 3: CTEs (Common Table Expressions)
-- ============================================================

-- Query 8: Basic CTE — named temporary table for one query
-- Calculates customer totals first, then filters and sorts
WITH customer_totals AS (
    SELECT
        customer_name,
        region,
        ROUND(SUM(sales)::numeric, 2)  AS total_sales,
        ROUND(SUM(profit)::numeric, 2) AS total_profit,
        COUNT(DISTINCT order_id)        AS total_orders
    FROM superstore
    GROUP BY customer_name, region
)
SELECT *
FROM customer_totals
WHERE total_profit > 1000
ORDER BY total_profit DESC
LIMIT 10;


-- Query 9: Chained CTEs — second CTE builds on the first
-- Step 1: calculate category stats
-- Step 2: add profit margin using results from step 1
WITH
category_stats AS (
    SELECT
        category,
        ROUND(SUM(sales)::numeric, 2)   AS total_sales,
        ROUND(SUM(profit)::numeric, 2)  AS total_profit,
        ROUND(AVG(discount)::numeric, 4) AS avg_discount,
        COUNT(*)                          AS order_count
    FROM superstore
    GROUP BY category
),
category_with_margin AS (
    SELECT *,
        ROUND((total_profit / total_sales * 100)::numeric, 2) AS profit_margin
    FROM category_stats
)
SELECT *
FROM category_with_margin
ORDER BY profit_margin DESC;


-- Query 10: CTE + Window Function combined
-- Calculates month-over-month sales growth percentage
-- NULLIF prevents division by zero errors
-- DATE_TRUNC groups by month, TO_CHAR formats for display
WITH monthly_sales AS (
    SELECT
        DATE_TRUNC('month', order_date) AS month,
        ROUND(SUM(sales)::numeric, 2)   AS total_sales,
        ROUND(SUM(profit)::numeric, 2)  AS total_profit
    FROM superstore
    GROUP BY DATE_TRUNC('month', order_date)
),
monthly_with_growth AS (
    SELECT *,
        ROUND(LAG(total_sales) OVER (ORDER BY month)::numeric, 2) AS prev_month_sales,
        ROUND((total_sales - LAG(total_sales) OVER (ORDER BY month))
              / NULLIF(LAG(total_sales) OVER (ORDER BY month), 0)
              * 100::numeric, 2) AS mom_growth_pct
    FROM monthly_sales
)
SELECT
    TO_CHAR(month, 'Mon YYYY') AS month_label,
    month,
    total_sales,
    total_profit,
    prev_month_sales,
    mom_growth_pct
FROM monthly_with_growth
ORDER BY month ASC
LIMIT 20;


-- ============================================================
-- SECTION 4: SUBQUERIES
-- ============================================================

-- Query 11: Subquery in WHERE
-- Finds customers whose total sales exceed the average customer total
-- Three levels: innermost calculates per-customer totals,
-- middle averages them, outer filters and displays
SELECT customer_name,
       ROUND(SUM(sales)::numeric, 2) AS total_sales
FROM superstore
GROUP BY customer_name
HAVING SUM(sales) > (
    SELECT AVG(customer_total)
    FROM (
        SELECT SUM(sales) AS customer_total
        FROM superstore
        GROUP BY customer_name
    ) AS customer_sums
)
ORDER BY total_sales DESC
LIMIT 10;


-- Query 12: Subquery in SELECT
-- Shows each category's sales AND its percentage of total company sales
-- The subquery runs once and its result is reused in every row
SELECT
    category,
    ROUND(SUM(sales)::numeric, 2) AS total_sales,
    ROUND((SELECT SUM(sales) FROM superstore)::numeric, 2) AS grand_total_sales,
    ROUND((SUM(sales) / (
        SELECT SUM(sales) FROM superstore
    ) * 100)::numeric, 2) AS pct_of_total
FROM superstore
GROUP BY category
ORDER BY total_sales DESC;


-- Query 13: Top N per group — classic interview pattern
-- Finds the most profitable sub-category within each category
-- Uses RANK() with PARTITION BY inside a subquery, then filters to rank = 1
SELECT category, sub_category, total_profit
FROM (
    SELECT
        category,
        sub_category,
        ROUND(SUM(profit)::numeric, 2) AS total_profit,
        RANK() OVER (
            PARTITION BY category
            ORDER BY SUM(profit) DESC
        ) AS rank_in_category
    FROM superstore
    GROUP BY category, sub_category
) AS ranked
WHERE rank_in_category = 1;