# DAX measures

All measures live in `fact_monthly_billing`. Create each with **Home > New measure**, one at a time. Report pages use a month slicer set to **Sep** (month key 200509).

## Core

```DAX
Customers = DISTINCTCOUNT(fact_monthly_billing[customer_key])
```
```DAX
Defaulters = CALCULATE([Customers], dim_customer[default_flag] = 1)
```
```DAX
Default Rate = DIVIDE([Defaulters], [Customers])
```
```DAX
Overall Default Rate = CALCULATE([Default Rate], ALL(dim_customer), ALL(dim_repayment_status))
```

## Risk and exposure

```DAX
High Risk Customers =
CALCULATE([Customers], dim_repayment_status[months_delayed] >= 2, dim_date[month_key] = 200509)
```
```DAX
High Risk Default Rate =
CALCULATE([Default Rate], dim_repayment_status[months_delayed] >= 2, dim_date[month_key] = 200509)
```
```DAX
Outstanding Exposure =
SUMX(fact_monthly_billing,
     IF(fact_monthly_billing[bill_amount] > 0, fact_monthly_billing[bill_amount], 0))
```
```DAX
Exposure Sep = CALCULATE([Outstanding Exposure], dim_date[month_key] = 200509)
```
```DAX
Avg Utilization =
AVERAGEX(fact_monthly_billing,
    DIVIDE(MAX(fact_monthly_billing[bill_amount], 0), RELATED(dim_customer[limit_bal])))
```

## Trend

```DAX
Avg Bill = AVERAGE(fact_monthly_billing[bill_amount])
```
```DAX
Avg Payment = AVERAGE(fact_monthly_billing[payment_amount])
```
```DAX
Pay to Bill Ratio = DIVIDE([Avg Payment], [Avg Bill])
```
```DAX
Avg Bill MoM Change =
VAR prevSeq = MAX(dim_date[month_seq]) - 1
VAR prev = CALCULATE([Avg Bill], FILTER(ALL(dim_date), dim_date[month_seq] = prevSeq))
RETURN IF(ISBLANK(prev), BLANK(), [Avg Bill] - prev)
```
```DAX
Delayed Customer % =
DIVIDE(CALCULATE([Customers], dim_repayment_status[is_delayed] = 1), [Customers])
```
```DAX
Late 2+ Customer % =
DIVIDE(CALCULATE([Customers], dim_repayment_status[months_delayed] >= 2), [Customers])
```

## Calculated columns (in `dim_customer`, via New column)

```DAX
Limit Band Order =
SWITCH(dim_customer[limit_band], "Very low",1, "Low",2, "Medium",3, "High",4, "Very high",5)
```
```DAX
Default Status = IF(dim_customer[default_flag] = 1, "Defaulted", "Did not default")
```
```DAX
Limit Band Label = dim_customer[Limit Band Order] & ". " & dim_customer[limit_band]
```

## Validation (month = Sep)

| Measure | Expected |
|---|---|
| Customers | 30,000 |
| Default Rate | 22.12% |
| High Risk Customers | 3,130 |
| High Risk Default Rate | 69.55% |
| Exposure Sep | 1,537,381,257 |
