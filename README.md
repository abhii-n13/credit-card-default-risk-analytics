# Credit Card Default Risk Analytics

**End-to-end analytics project: Python, MySQL (star schema), Power BI and DAX**

A bank loses money when credit card customers stop paying. This project analyses 30,000 customers to find **who defaults, what early warning signs exist, and where the money at risk sits**, then turns the findings into a SQL data model, a 3-page Power BI dashboard and concrete recommendations.

![Executive overview](docs/dashboard/page1_executive_overview.png)

---

## Headline findings

| Finding | Number |
|---|---|
| Overall default rate | **22.1%** (6,636 of 30,000 customers) |
| Customers 2+ months late in September | 3,130 (10.4% of customers) |
| Default rate of that group | **69.6%**, about 3.1x the average |
| Share of outstanding bills held by that group | 12.8% (NT$197M of NT$1.54B) |
| Default rate, lowest vs highest credit-limit band | 31.8% vs 13.8% |
| Default rate, utilization under 25% vs over the limit | 18.3% vs 30.1% |
| Customers who worsened 3 months in a row | 142 customers, 60.6% default (vs 21.9% for the rest) |
| Average bill, April to September | NT$38.9K to NT$51.2K (+32%) |
| Share of each bill repaid, April to September | 13.4% to 11.1% (payments stayed near NT$5 to 6K) |

**Repayment behaviour, not demographics, drives default.** Latest repayment status has a strong association with default (Cramer's V = 0.42). Education, marital status, gender and age bands are all weak (V under 0.08), and age shows no difference between defaulters and non-defaulters (Mann-Whitney p = 0.37).

---

## Business questions

1. Who defaults, and how large is the problem?
2. Which early warning signs separate defaulters from everyone else?
3. How much outstanding balance is at risk, and who should collections contact first?

## Dataset

**Default of Credit Card Clients** (UCI Machine Learning Repository, also on Kaggle): 30,000 customers of a Taiwanese bank, April to September 2005, 25 columns covering credit limit, demographics, 6 months of repayment status, bill amounts, payment amounts and whether the customer defaulted the next month.

- Kaggle: https://www.kaggle.com/datasets/uciml/default-of-credit-card-clients-dataset
- The raw file is not stored in this repo. Download `UCI_Credit_Card.csv` and put it in `data/raw/`.
- All money values are in **NT$ (New Taiwan dollars)**.

## Tech stack

| Area | Tools |
|---|---|
| Wrangling, EDA, statistics | Python, Pandas, NumPy, Matplotlib, Seaborn, SciPy |
| Database and modelling | MySQL 8, star schema, SQL (CTEs, window functions) |
| Loading | SQLAlchemy, PyMySQL (or plain SQL insert scripts) |
| Dashboard | Power BI Desktop, DAX |

---

## Workflow

```
UCI_Credit_Card.csv (30,000 rows, wide)
        |  Python: audit, clean, engineer features, test
        v
clean_data.csv  ->  unpivot to long format (30,000 x 6 = 180,000 rows)
        |  MySQL: star schema + 10 analytical queries
        v
Power BI: relationships, DAX measures, 3-page dashboard
```

## 1. Data audit and cleaning

The data had no nulls and no duplicates. The problems were consistency and meaning.

| Issue | Action | Why |
|---|---|---|
| `PAY_0` is the latest month, and there is no `PAY_1` | Renamed to `PAY_1` | Keeps month 1 to 6 aligned with `BILL_AMT` and `PAY_AMT` |
| EDUCATION codes 0, 5, 6 (345 rows) and MARRIAGE code 0 (54 rows) are undocumented | Grouped into **Others** | No valid meaning; avoids tiny fake categories |
| 1,930 customers have a negative bill (credit balance) | Kept and flagged (`HAS_CREDIT_BALANCE`) | Valid data; dropping about 6% of customers would bias results |
| Repayment codes -2 and 0 are undocumented | Interpreted as -2 = no consumption, -1 = paid in full, 0 = revolving (minimum payment) | Common reading of the dataset; **an assumption, not confirmed by the source** |
| Column names with dots and mixed case | Standardised to upper case, `DEFAULT` for the target | Works cleanly in SQL and DAX |

## 2. Feature engineering

Utilization (bill / limit, negatives floored at 0, capped at 1.5), average payment ratio, months delayed (out of 6), maximum delay, delay trend, age bands and credit-limit quintiles. These turn raw amounts into comparable risk signals.

## 3. Statistical testing

| Test | Result |
|---|---|
| Chi-square: latest repayment status vs default | Cramer's V = **0.42** (strong) |
| Chi-square: credit-limit band vs default | V = 0.16 (moderate) |
| Chi-square: education, age band, gender, marital status vs default | V = 0.03 to 0.07 (statistically significant, practically weak) |
| Mann-Whitney U: utilization | Defaulters have higher median (0.46 vs 0.24), p < 0.001 |
| Mann-Whitney U: payment ratio | Defaulters repay far less of the bill (7% vs 20% median), p < 0.001 |
| Mann-Whitney U: age | No difference (p = 0.37) |

Full output: [`docs/stats_results.txt`](docs/stats_results.txt). Full notebook: [`notebooks/credit_default_analysis.ipynb`](notebooks/credit_default_analysis.ipynb) ([HTML version](docs/credit_default_analysis.html)).

![Default by delay status](docs/charts/01_default_by_delay_status.png)

---

## 4. Data model (star schema)

The 6 monthly bill, payment and status columns were unpivoted into one row per customer per month.

![Star schema](docs/star_schema.png)

| Table | Type | Rows | Contents |
|---|---|---|---|
| `fact_monthly_billing` | Fact | 180,000 | customer, month, repayment status, bill amount, payment amount |
| `dim_customer` | Dimension | 30,000 | limit and band, sex, education, marital status, age and band, credit-balance flag, default flag |
| `dim_date` | Dimension | 6 | month key, name, sequence (Apr to Sep 2005) |
| `dim_repayment_status` | Dimension | 11 | status code, label, months delayed, delayed flag |

DDL: [`sql/schema.sql`](sql/schema.sql)

## 5. SQL analysis

Ten business queries in [`sql/analysis_queries.sql`](sql/analysis_queries.sql) using JOINs, CTEs, `RANK`, `NTILE`, `LAG` and `CASE`. Highlights:

| Query | Result |
|---|---|
| Q3: default rate by latest status | 33.9% for 1 month late, about 69% for 2 months late |
| Q6: exposure deciles | The top 10% of customers by bill hold **44.8% of total exposure** but default at 19.8%, below average |
| Q8: status worsened 3 months in a row | 142 customers, **60.6%** default |
| Q9: utilization vs default | Rises from 18.3% (under 25%) to 30.1% (over the limit) |
| Q10: collections priority | See table below |

| Collections group | Customers | Outstanding (NT$) | Default rate |
|---|---|---|---|
| Priority 1: 2+ months late, utilization 80%+ | 1,355 | 128M | 66.0% |
| Priority 2: 2+ months late, lower utilization | 1,775 | 69M | 72.3% |
| Priority 3: 1 month late | 3,688 | 101M | 33.9% |

Groups are ordered by money at risk. Priority 2 actually defaults slightly more often, but Priority 1 holds nearly twice the balance.

## 6. Power BI dashboard

Connected to MySQL (Import mode), with the model above and DAX measures documented in [`powerbi/dax_measures.md`](powerbi/dax_measures.md).

**Page 1: Executive overview**
![Page 1](docs/dashboard/page1_executive_overview.png)

**Page 2: Risk segmentation**
![Page 2](docs/dashboard/page2_risk_segmentation.png)

**Page 3: Early warning trend**
![Page 3](docs/dashboard/page3_early_warning.png)

---

## Recommendations

1. **Contact customers at 2 months late immediately.** They are 10% of customers but about 70% of them default. Within that group, start with the 1,355 customers at 80%+ utilization, who hold NT$128M of balances.
2. **Add a lighter intervention at 1 month late** (reminder or payment plan). This group of 3,688 customers defaults at 34%, so it is the last cheap point to step in.
3. **Review credit-limit increases for low-limit, high-utilization customers.** The lowest limit band defaults at 31.8%, and default rises steadily with utilization.
4. **Track the share of each bill repaid.** It fell from 13.4% to 11.1% while bills grew 32%. Falling repayment ratios are a signal available before a missed payment.
5. **Use delay status, not demographics, for risk rules.** Education, gender, marital status and age add little beyond repayment history.

## Limitations

- **Observational data from 2005, one Taiwanese bank.** Findings describe associations, not causes, and may not transfer to other markets or periods.
- **Inconsistent "1 month late" coding.** The source records code 1 for very few customers before September (28 in August, 3,688 in September). The jump in delayed customers in September, and any month-to-month delay trend, should be read with caution. Results based on months delayed and "2+ months late" are not affected.
- **Rare groups are noisy.** Customers 4 or more months late number only 9 to 76 per group, so their individual default rates are unstable.
- **Repayment code meanings (-2, 0)** are an interpretation, as noted above.
- **No loss or cost data**, so the project measures exposure (outstanding balance), not financial loss.

---

## How to reproduce

```bash
# 1. Install
pip install -r requirements.txt

# 2. Put UCI_Credit_Card.csv in data/raw/, then clean, engineer features, run stats and charts
python analysis.py data/raw/UCI_Credit_Card.csv
#    (or open notebooks/credit_default_analysis.ipynb)

# 3. Build the database: run sql/schema.sql in MySQL Workbench

# 4. Load the data, either:
#    a) edit credentials in sql/load_to_mysql.py, then
python sql/load_to_mysql.py data/processed/clean_data.csv
#    b) or run sql/insert_scripts/01_...sql to 08_...sql in order, in any SQL editor

# 5. Run sql/analysis_queries.sql (expect 30,000 / 6 / 11 / 180,000 rows in Q1)

# 6. Power BI: Get data > MySQL database > localhost / credit_risk,
#    then add the measures from powerbi/dax_measures.md
```

## Repository structure

```
.
├── README.md
├── analysis.py                  cleaning, features, tests, charts
├── requirements.txt
├── data/
│   ├── raw/                     put UCI_Credit_Card.csv here (not committed)
│   └── processed/clean_data.csv
├── notebooks/credit_default_analysis.ipynb
├── sql/
│   ├── schema.sql               star schema DDL
│   ├── load_to_mysql.py         unpivot and load
│   ├── insert_scripts/          no-Python alternative loader
│   └── analysis_queries.sql     10 business queries
├── powerbi/
│   ├── dax_measures.md
│   └── theme/credit_risk_theme.json
└── docs/                        charts, dashboard screenshots, star schema, notebook HTML
```

## Author

*Your name* | *LinkedIn link* | *Email*
