-- Credit Card Default Risk Analytics: business queries (MySQL 8)
-- Run each query separately in MySQL Workbench (select it, press Ctrl+Enter).
USE credit_risk;

-- =====================================================================
-- Q1. Sanity check: row counts (expect 30000 / 6 / 11 / 180000)
-- =====================================================================
SELECT 'dim_customer' AS table_name, COUNT(*) AS row_count FROM dim_customer
UNION ALL SELECT 'dim_date', COUNT(*) FROM dim_date
UNION ALL SELECT 'dim_repayment_status', COUNT(*) FROM dim_repayment_status
UNION ALL SELECT 'fact_monthly_billing', COUNT(*) FROM fact_monthly_billing;

-- =====================================================================
-- Q2. Portfolio overview: customers, default rate, total limit, latest outstanding bill
-- =====================================================================
SELECT
    COUNT(*)                                          AS customers,
    SUM(c.default_flag)                               AS defaulters,
    ROUND(SUM(c.default_flag) * 100.0 / COUNT(*), 2)  AS default_rate_pct,
    ROUND(SUM(c.limit_bal), 0)                        AS total_credit_limit,
    ROUND(SUM(CASE WHEN f.bill_amount > 0 THEN f.bill_amount ELSE 0 END), 0) AS outstanding_bill_sep
FROM dim_customer c
JOIN fact_monthly_billing f ON f.customer_key = c.customer_key
WHERE f.month_key = 200509;

-- =====================================================================
-- Q3. Default rate by latest repayment status (September)
--     Key early-warning view: 2+ months late should stand out
-- =====================================================================
SELECT
    s.status_key,
    s.status_label,
    COUNT(*)                                          AS customers,
    SUM(c.default_flag)                               AS defaulters,
    ROUND(SUM(c.default_flag) * 100.0 / COUNT(*), 1)  AS default_rate_pct
FROM fact_monthly_billing f
JOIN dim_customer c          ON c.customer_key = f.customer_key
JOIN dim_repayment_status s  ON s.status_key   = f.status_key
WHERE f.month_key = 200509
GROUP BY s.status_key, s.status_label
ORDER BY s.status_key;

-- =====================================================================
-- Q4. Riskiest segments: credit limit band x education (min 200 customers), ranked
--     Uses GROUP BY + RANK() window function
-- =====================================================================
SELECT
    c.limit_band,
    c.education,
    COUNT(*)                                          AS customers,
    ROUND(SUM(c.default_flag) * 100.0 / COUNT(*), 1)  AS default_rate_pct,
    RANK() OVER (ORDER BY SUM(c.default_flag) * 1.0 / COUNT(*) DESC) AS risk_rank
FROM dim_customer c
GROUP BY c.limit_band, c.education
HAVING COUNT(*) >= 200
ORDER BY risk_rank
LIMIT 10;

-- =====================================================================
-- Q5. Default rate by age band, compared with the overall rate
-- =====================================================================
WITH overall AS (
    SELECT SUM(default_flag) * 1.0 / COUNT(*) AS base_rate FROM dim_customer
)
SELECT
    c.age_band,
    COUNT(*)                                          AS customers,
    ROUND(SUM(c.default_flag) * 100.0 / COUNT(*), 1)  AS default_rate_pct,
    ROUND((SUM(c.default_flag) * 1.0 / COUNT(*)) / o.base_rate, 2) AS lift_vs_overall
FROM dim_customer c
CROSS JOIN overall o
GROUP BY c.age_band, o.base_rate
ORDER BY c.age_band;

-- =====================================================================
-- Q6. Exposure concentration: customers split into 10 deciles by latest bill
--     Decile 1 = top 10% largest bills (NTILE window function)
-- =====================================================================
WITH latest AS (
    SELECT
        f.customer_key,
        CASE WHEN f.bill_amount > 0 THEN f.bill_amount ELSE 0 END AS exposure
    FROM fact_monthly_billing f
    WHERE f.month_key = 200509
),
ranked AS (
    SELECT customer_key, exposure,
           NTILE(10) OVER (ORDER BY exposure DESC) AS exposure_decile
    FROM latest
)
SELECT
    r.exposure_decile,
    COUNT(*)                                                      AS customers,
    ROUND(SUM(r.exposure), 0)                                     AS total_exposure,
    ROUND(SUM(r.exposure) * 100.0 / SUM(SUM(r.exposure)) OVER (), 1) AS pct_of_total_exposure,
    ROUND(SUM(c.default_flag) * 100.0 / COUNT(*), 1)              AS default_rate_pct
FROM ranked r
JOIN dim_customer c ON c.customer_key = r.customer_key
GROUP BY r.exposure_decile
ORDER BY r.exposure_decile;

-- =====================================================================
-- Q7. Monthly trend with month-over-month change (LAG window function)
-- =====================================================================
WITH monthly AS (
    SELECT
        d.month_seq,
        d.month_name,
        AVG(f.bill_amount)                                  AS avg_bill,
        AVG(f.payment_amount)                               AS avg_payment,
        SUM(s.is_delayed) * 100.0 / COUNT(*)                AS pct_customers_delayed
    FROM fact_monthly_billing f
    JOIN dim_date d              ON d.month_key  = f.month_key
    JOIN dim_repayment_status s  ON s.status_key = f.status_key
    GROUP BY d.month_seq, d.month_name
)
SELECT
    month_name,
    ROUND(avg_bill, 0)                                      AS avg_bill,
    ROUND(avg_bill - LAG(avg_bill) OVER (ORDER BY month_seq), 0) AS bill_change_mom,
    ROUND(avg_payment, 0)                                   AS avg_payment,
    ROUND(pct_customers_delayed, 1)                         AS pct_customers_delayed
FROM monthly
ORDER BY month_seq;

-- =====================================================================
-- Q8. Early warning: customers whose repayment status worsened 3 months in a row
--     (status code rose each month, e.g. -1 -> 0 -> 1 -> 2). LAG window function.
-- =====================================================================
WITH hist AS (
    SELECT
        f.customer_key,
        d.month_seq,
        f.status_key AS s0,
        LAG(f.status_key, 1) OVER (PARTITION BY f.customer_key ORDER BY d.month_seq) AS s1,
        LAG(f.status_key, 2) OVER (PARTITION BY f.customer_key ORDER BY d.month_seq) AS s2,
        LAG(f.status_key, 3) OVER (PARTITION BY f.customer_key ORDER BY d.month_seq) AS s3
    FROM fact_monthly_billing f
    JOIN dim_date d ON d.month_key = f.month_key
),
worsening AS (
    SELECT DISTINCT customer_key
    FROM hist
    WHERE s0 > s1 AND s1 > s2 AND s2 > s3
)
SELECT
    CASE WHEN w.customer_key IS NULL THEN 'Not worsening 3 months straight'
         ELSE 'Worsened 3 months in a row' END             AS group_name,
    COUNT(*)                                               AS customers,
    ROUND(SUM(c.default_flag) * 100.0 / COUNT(*), 1)       AS default_rate_pct
FROM dim_customer c
LEFT JOIN worsening w ON w.customer_key = c.customer_key
GROUP BY group_name
ORDER BY customers;

-- =====================================================================
-- Q9. Credit utilization (latest bill / limit) vs default
-- =====================================================================
WITH util AS (
    SELECT
        c.customer_key,
        c.default_flag,
        (CASE WHEN f.bill_amount > 0 THEN f.bill_amount ELSE 0 END) / c.limit_bal AS utilization
    FROM fact_monthly_billing f
    JOIN dim_customer c ON c.customer_key = f.customer_key
    WHERE f.month_key = 200509
)
SELECT
    CASE WHEN utilization < 0.25 THEN '1. Under 25%'
         WHEN utilization < 0.50 THEN '2. 25% to 50%'
         WHEN utilization < 0.75 THEN '3. 50% to 75%'
         WHEN utilization < 1.00 THEN '4. 75% to 100%'
         ELSE '5. Over limit' END                          AS utilization_band,
    COUNT(*)                                               AS customers,
    ROUND(SUM(default_flag) * 100.0 / COUNT(*), 1)         AS default_rate_pct
FROM util
GROUP BY utilization_band
ORDER BY utilization_band;

-- =====================================================================
-- Q10. Collections priority: 2+ months late in September, split by utilization
--      Shows who to contact first and how much money is involved
-- =====================================================================
WITH latest AS (
    SELECT
        c.customer_key,
        c.default_flag,
        f.status_key,
        CASE WHEN f.bill_amount > 0 THEN f.bill_amount ELSE 0 END AS exposure,
        (CASE WHEN f.bill_amount > 0 THEN f.bill_amount ELSE 0 END) / c.limit_bal AS utilization
    FROM fact_monthly_billing f
    JOIN dim_customer c ON c.customer_key = f.customer_key
    WHERE f.month_key = 200509
)
SELECT
    CASE WHEN status_key >= 2 AND utilization >= 0.8 THEN 'Priority 1: 2+ months late, utilization 80%+'
         WHEN status_key >= 2                         THEN 'Priority 2: 2+ months late, lower utilization'
         WHEN status_key = 1                          THEN 'Priority 3: 1 month late'
         ELSE 'Monitor' END                                AS action_group,
    COUNT(*)                                               AS customers,
    ROUND(SUM(exposure), 0)                                AS outstanding_exposure,
    ROUND(SUM(default_flag) * 100.0 / COUNT(*), 1)         AS default_rate_pct
FROM latest
GROUP BY action_group
ORDER BY action_group;
