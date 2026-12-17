-- Credit Card Default Risk Analytics: star schema (MySQL 8)
-- Run this whole file first in MySQL Workbench.

DROP DATABASE IF EXISTS credit_risk;
CREATE DATABASE credit_risk CHARACTER SET utf8mb4;
USE credit_risk;

-- ---------- Dimension: customer (one row per customer, 30,000 rows) ----------
CREATE TABLE dim_customer (
    customer_key        INT           NOT NULL PRIMARY KEY,   -- original ID
    limit_bal           DECIMAL(12,2) NOT NULL,               -- credit limit (NT$)
    limit_band          VARCHAR(20)   NOT NULL,               -- Very low .. Very high (quintiles)
    sex                 VARCHAR(10)   NOT NULL,
    education           VARCHAR(20)   NOT NULL,
    marital_status      VARCHAR(10)   NOT NULL,
    age                 TINYINT       NOT NULL,
    age_band            VARCHAR(10)   NOT NULL,
    has_credit_balance  TINYINT       NOT NULL,               -- 1 if any negative bill
    default_flag        TINYINT       NOT NULL,               -- 1 = defaulted next month
    INDEX idx_cust_default (default_flag),
    INDEX idx_cust_limit_band (limit_band),
    INDEX idx_cust_age_band (age_band)
);

-- ---------- Dimension: date (6 months, Apr to Sep 2005) ----------
CREATE TABLE dim_date (
    month_key     INT         NOT NULL PRIMARY KEY,           -- YYYYMM
    month_name    VARCHAR(10) NOT NULL,
    year_num      SMALLINT    NOT NULL,
    month_num     TINYINT     NOT NULL,
    month_seq     TINYINT     NOT NULL                        -- 1 = April ... 6 = September
);

-- ---------- Dimension: repayment status ----------
CREATE TABLE dim_repayment_status (
    status_key      TINYINT      NOT NULL PRIMARY KEY,        -- original PAY code (-2 .. 8)
    status_label    VARCHAR(40)  NOT NULL,
    months_delayed  TINYINT      NOT NULL,                    -- 0 if not late
    is_delayed      TINYINT      NOT NULL
);

-- ---------- Fact: one row per customer per month (180,000 rows) ----------
CREATE TABLE fact_monthly_billing (
    customer_key    INT           NOT NULL,
    month_key       INT           NOT NULL,
    status_key      TINYINT       NOT NULL,
    bill_amount     DECIMAL(12,2) NOT NULL,                   -- can be negative (credit balance)
    payment_amount  DECIMAL(12,2) NOT NULL,
    PRIMARY KEY (customer_key, month_key),
    FOREIGN KEY (customer_key) REFERENCES dim_customer (customer_key),
    FOREIGN KEY (month_key)    REFERENCES dim_date (month_key),
    FOREIGN KEY (status_key)   REFERENCES dim_repayment_status (status_key),
    INDEX idx_fact_month (month_key),
    INDEX idx_fact_status (status_key)
);
