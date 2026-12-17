"""Credit Card Default Risk Analytics: cleaning, features, EDA, statistics.

Run:  python analysis.py <path to UCI_Credit_Card.csv>
Outputs: data/processed/clean_data.csv, docs/charts/*.png, docs/stats_results.txt
"""
import sys
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
import seaborn as sns
from scipy import stats

RAW = sys.argv[1] if len(sys.argv) > 1 else "data/raw/UCI_Credit_Card.csv"
ROOT = Path(__file__).parent
(ROOT / "data/processed").mkdir(parents=True, exist_ok=True)
(ROOT / "docs/charts").mkdir(parents=True, exist_ok=True)
out = []  # lines for stats_results.txt


def log(*a):
    s = " ".join(str(x) for x in a)
    print(s)
    out.append(s)


# ---------------------------------------------------------------- 1. LOAD + AUDIT
df = pd.read_csv(RAW)
log("Shape:", df.shape, "| nulls:", int(df.isna().sum().sum()), "| duplicate rows:", int(df.duplicated().sum()))

# ---------------------------------------------------------------- 2. CLEANING
# PAY_0 is actually the latest month (September); rename so PAY_1..PAY_6 = Sep..Apr
df = df.rename(columns={"PAY_0": "PAY_1", "default.payment.next.month": "DEFAULT"})
df.columns = [c.upper() for c in df.columns]

# Undocumented codes: EDUCATION 0/5/6 -> 4 (Others); MARRIAGE 0 -> 3 (Others)
n_edu = int(df["EDUCATION"].isin([0, 5, 6]).sum())
n_mar = int((df["MARRIAGE"] == 0).sum())
df["EDUCATION"] = df["EDUCATION"].replace({0: 4, 5: 4, 6: 4})
df["MARRIAGE"] = df["MARRIAGE"].replace({0: 3})
log(f"Recoded undocumented codes: EDUCATION {n_edu} rows -> Others, MARRIAGE {n_mar} rows -> Others")

df["SEX_LABEL"] = df["SEX"].map({1: "Male", 2: "Female"})
df["EDU_LABEL"] = df["EDUCATION"].map({1: "Graduate school", 2: "University", 3: "High school", 4: "Others"})
df["MARRIAGE_LABEL"] = df["MARRIAGE"].map({1: "Married", 2: "Single", 3: "Others"})

bill_cols = [f"BILL_AMT{i}" for i in range(1, 7)]
pay_amt_cols = [f"PAY_AMT{i}" for i in range(1, 7)]
pay_cols = [f"PAY_{i}" for i in range(1, 7)]

# Negative bill = credit balance (customer overpaid). Keep, but flag.
df["HAS_CREDIT_BALANCE"] = (df[bill_cols] < 0).any(axis=1).astype(int)
log("Customers with at least one negative bill (credit balance):", int(df["HAS_CREDIT_BALANCE"].sum()))

# ---------------------------------------------------------------- 3. FEATURES
# Utilization = bill / limit (negative bills floored at 0)
bills_pos = df[bill_cols].clip(lower=0)
df["UTIL_LATEST"] = (bills_pos["BILL_AMT1"] / df["LIMIT_BAL"]).clip(upper=1.5)
df["UTIL_AVG"] = bills_pos.mean(axis=1) / df["LIMIT_BAL"]
df["UTIL_AVG"] = df["UTIL_AVG"].clip(upper=1.5)

# Payment ratio = paid / billed of previous month (bill of month i+1 is paid in month i)
prev_bill = bills_pos[["BILL_AMT2", "BILL_AMT3", "BILL_AMT4", "BILL_AMT5", "BILL_AMT6"]].to_numpy()
paid = df[["PAY_AMT1", "PAY_AMT2", "PAY_AMT3", "PAY_AMT4", "PAY_AMT5"]].to_numpy()
with np.errstate(divide="ignore", invalid="ignore"):
    ratio = np.where(prev_bill > 0, paid / prev_bill, np.nan)
df["PAYMENT_RATIO_AVG"] = pd.DataFrame(ratio, index=df.index).mean(axis=1).clip(0, 1)
df["PAYMENT_RATIO_AVG"] = df["PAYMENT_RATIO_AVG"].fillna(1.0)  # no bill to pay -> fully paid

df["MONTHS_DELAYED"] = (df[pay_cols] > 0).sum(axis=1)
df["MAX_DELAY"] = df[pay_cols].max(axis=1)
df["DELAY_TREND"] = df["PAY_1"] - df["PAY_6"]  # >0 worsening, <0 improving
df["TREND_LABEL"] = pd.cut(df["DELAY_TREND"], [-10, -1, 0, 10], labels=["Improving", "Stable", "Worsening"])
df["LATEST_DELAYED"] = (df["PAY_1"] >= 2).astype(int)  # 2+ months late in latest month
df["AVG_BILL"] = df[bill_cols].mean(axis=1)
df["AVG_PAYMENT"] = df[pay_amt_cols].mean(axis=1)

df["AGE_BAND"] = pd.cut(df["AGE"], [20, 25, 30, 35, 40, 50, 60, 100],
                        labels=["21-25", "26-30", "31-35", "36-40", "41-50", "51-60", "60+"], right=True)
df["LIMIT_BAND"] = pd.qcut(df["LIMIT_BAL"], 5, labels=["Very low", "Low", "Medium", "High", "Very high"])
df["DELAY_STATUS_LATEST"] = pd.cut(df["PAY_1"], [-3, -1, 0, 1, 20],
                                   labels=["Paid in full / no use", "Revolving (min pay)", "1 month late", "2+ months late"])

df.to_csv(ROOT / "data/processed/clean_data.csv", index=False)
log("Saved cleaned data with", df.shape[1], "columns")

base = df["DEFAULT"].mean()
log(f"\nBase default rate: {base:.2%}  ({int(df['DEFAULT'].sum())} of {len(df)})")


def rate_by(col):
    t = df.groupby(col, observed=True)["DEFAULT"].agg(["count", "mean"]).rename(columns={"mean": "default_rate"})
    t["lift_vs_base"] = t["default_rate"] / base
    return t


for col in ["DELAY_STATUS_LATEST", "MONTHS_DELAYED", "TREND_LABEL", "LIMIT_BAND", "AGE_BAND", "EDU_LABEL",
            "MARRIAGE_LABEL", "SEX_LABEL"]:
    log(f"\n--- Default rate by {col} ---")
    log(rate_by(col).round(3).to_string())

# ---------------------------------------------------------------- 4. STATISTICAL TESTS
log("\n=== STATISTICAL TESTS ===")


def chi_square(col):
    ct = pd.crosstab(df[col], df["DEFAULT"])
    chi2, p, dof, _ = stats.chi2_contingency(ct)
    v = np.sqrt(chi2 / (ct.to_numpy().sum() * (min(ct.shape) - 1)))
    log(f"Chi-square {col} vs DEFAULT: chi2={chi2:.1f}, dof={dof}, p={p:.3g}, Cramer's V={v:.3f}")


for c in ["EDU_LABEL", "MARRIAGE_LABEL", "SEX_LABEL", "AGE_BAND", "LIMIT_BAND", "DELAY_STATUS_LATEST"]:
    chi_square(c)

for c in ["UTIL_LATEST", "UTIL_AVG", "PAYMENT_RATIO_AVG", "LIMIT_BAL", "AGE"]:
    a = df.loc[df.DEFAULT == 1, c]
    b = df.loc[df.DEFAULT == 0, c]
    u, p = stats.mannwhitneyu(a, b, alternative="two-sided")
    log(f"Mann-Whitney {c}: median defaulters={a.median():.3f}, non-defaulters={b.median():.3f}, p={p:.3g}")

# ---------------------------------------------------------------- 5. CHARTS
sns.set_theme(style="whitegrid", context="notebook")
BLUE, RED, GREY = "#2a6fbb", "#d1495b", "#8d99ae"


def save(name):
    plt.tight_layout()
    plt.savefig(ROOT / f"docs/charts/{name}.png", dpi=150)
    plt.close()


# 1 default by latest delay status
t = rate_by("DELAY_STATUS_LATEST")
fig, ax = plt.subplots(figsize=(8, 4.5))
bars = ax.bar(t.index.astype(str), t["default_rate"] * 100, color=[BLUE, BLUE, BLUE, RED])
ax.axhline(base * 100, color=GREY, ls="--", label=f"Overall {base:.1%}")
for b_, v in zip(bars, t["default_rate"] * 100):
    ax.text(b_.get_x() + b_.get_width() / 2, v + 1, f"{v:.0f}%", ha="center")
ax.set_ylabel("Default rate (%)")
ax.set_title("Default rate by latest repayment status")
ax.legend()
plt.xticks(rotation=15)
save("01_default_by_delay_status")

# 2 default by months delayed
t = rate_by("MONTHS_DELAYED")
fig, ax = plt.subplots(figsize=(8, 4.5))
ax.plot(t.index, t["default_rate"] * 100, marker="o", color=RED)
ax.axhline(base * 100, color=GREY, ls="--", label="Overall")
ax.set_xlabel("Months delayed (out of 6)")
ax.set_ylabel("Default rate (%)")
ax.set_title("More months of delay, higher default")
ax.legend()
save("02_default_by_months_delayed")

# 3 limit band and age band
fig, axes = plt.subplots(1, 2, figsize=(12, 4.5))
for ax, col, title in zip(axes, ["LIMIT_BAND", "AGE_BAND"], ["Credit limit band", "Age band"]):
    t = rate_by(col)
    ax.bar(t.index.astype(str), t["default_rate"] * 100, color=BLUE)
    ax.axhline(base * 100, color=GREY, ls="--")
    ax.set_title(f"Default rate by {title.lower()}")
    ax.set_ylabel("Default rate (%)")
save("03_default_by_limit_and_age")

# 4 utilization distribution
fig, ax = plt.subplots(figsize=(8, 4.5))
sns.kdeplot(data=df, x="UTIL_AVG", hue="DEFAULT", common_norm=False, fill=True,
            palette={0: BLUE, 1: RED}, ax=ax)
ax.set_xlim(0, 1.5)
ax.set_title("Average utilization: defaulters vs non-defaulters")
save("04_utilization_distribution")

# 5 correlation heatmap
corr_cols = ["DEFAULT", "LIMIT_BAL", "AGE", "PAY_1", "MONTHS_DELAYED", "MAX_DELAY", "DELAY_TREND",
             "UTIL_LATEST", "UTIL_AVG", "PAYMENT_RATIO_AVG", "AVG_BILL", "AVG_PAYMENT"]
fig, ax = plt.subplots(figsize=(9, 7))
sns.heatmap(df[corr_cols].corr(), annot=True, fmt=".2f", cmap="RdBu_r", center=0, ax=ax, annot_kws={"size": 8})
ax.set_title("Correlation heatmap")
save("05_correlation_heatmap")

# 6 delay trend
t = rate_by("TREND_LABEL")
fig, ax = plt.subplots(figsize=(6.5, 4.5))
ax.bar(t.index.astype(str), t["default_rate"] * 100, color=[BLUE, GREY, RED])
ax.axhline(base * 100, color=GREY, ls="--")
ax.set_ylabel("Default rate (%)")
ax.set_title("Default rate by delay trend (Apr to Sep)")
save("06_default_by_trend")

# ---------------------------------------------------------------- 6. EXPOSURE
df["EXPOSURE"] = bills_pos["BILL_AMT1"]
total_exp = df["EXPOSURE"].sum()
risky = df[(df["PAY_1"] >= 2)]
log("\n=== EXPOSURE (NT$, latest month bill) ===")
log(f"Total outstanding bill: {total_exp:,.0f}")
log(f"Customers 2+ months late in latest month: {len(risky)} ({len(risky)/len(df):.1%}), "
    f"default rate {risky['DEFAULT'].mean():.1%}, outstanding {risky['EXPOSURE'].sum():,.0f} "
    f"({risky['EXPOSURE'].sum()/total_exp:.1%} of total)")
defaulted_exp = df.loc[df.DEFAULT == 1, "EXPOSURE"].sum()
log(f"Outstanding bill held by customers who defaulted: {defaulted_exp:,.0f} ({defaulted_exp/total_exp:.1%} of total)")

(ROOT / "docs/stats_results.txt").write_text("\n".join(out))
