"""
forecast.py
Forecasts Jobseeker Support recipients four quarters ahead and tests whether the
forecast is better than simple rules a planner could use instead.

Approach
  1. Back-test: pretend it is each quarter from Sep 2022 to Sep 2025, forecast the next
     four quarters using only data up to that point, and compare with what happened.
  2. Compare three methods on the same back-test:
       - Seasonal naive : next year's quarter = this year's same quarter
       - Naive with drift: last value plus the average quarterly change
       - Holt-Winters    : exponential smoothing with damped trend and quarterly seasonality
  3. Fit the best method on all data and forecast Dec 2026 to Sep 2027 with an
     80% prediction interval.
  4. Early-warning check: correlation between the year-on-year change in unemployment
     and year-on-year Jobseeker growth, with unemployment shifted 0 to 4 quarters earlier.

Input : data/processed/benefits_by_type.csv, data/processed/unemployment.csv
Output: data/processed/forecast_backtest.csv   error by method and horizon
        data/processed/forecast_jobseeker.csv  history + forecast for Power BI
        data/processed/early_warning.csv       correlation by lag
        docs/figures/jobseeker_forecast.png    chart for the README

Run from the project folder:
    python src/forecast.py
"""

from pathlib import Path
import warnings

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from statsmodels.tsa.holtwinters import ExponentialSmoothing

warnings.filterwarnings("ignore")  # statsmodels convergence chatter on short series

ROOT = Path(__file__).resolve().parents[1]
PROCESSED = ROOT / "data" / "processed"
FIGURES = ROOT / "docs" / "figures"

HORIZON = 4                                  # quarters ahead
FIRST_ACTUAL = pd.Timestamp("2013-09-30")    # after the 2013 Welfare Reform
BACKTEST_FROM = pd.Timestamp("2022-09-30")   # first forecast origin (after COVID shock)
INTERVAL_SIMULATIONS = 2000


# ------------------------------------------------------------------- forecasting methods
def seasonal_naive(history, h):
    last_year = history.iloc[-4:].to_numpy()
    return np.array([last_year[i % 4] for i in range(h)])


def naive_drift(history, h):
    drift = (history.iloc[-1] - history.iloc[0]) / (len(history) - 1)
    return history.iloc[-1] + drift * np.arange(1, h + 1)


def holt_winters_model(history):
    return ExponentialSmoothing(history, trend="add", damped_trend=True,
                                seasonal="add", seasonal_periods=4,
                                initialization_method="estimated").fit()


def holt_winters(history, h):
    return holt_winters_model(history).forecast(h).to_numpy()


METHODS = {
    "Seasonal naive": seasonal_naive,
    "Naive with drift": naive_drift,
    "Holt-Winters (damped)": holt_winters,
}


# ---------------------------------------------------------------------------- back-test
def backtest(series):
    rows = []
    origins = [d for d in series.index if BACKTEST_FROM <= d <= series.index[-1 - HORIZON]]
    for origin in origins:
        history = series[:origin]
        actual = series[series.index > origin].iloc[:HORIZON]
        for name, method in METHODS.items():
            predicted = method(history, HORIZON)
            for step, (when, act) in enumerate(actual.items(), start=1):
                rows.append({"origin": origin.date(), "method": name, "horizon": step,
                             "quarter_end": when.date(), "actual": act,
                             "forecast": round(float(predicted[step - 1])),
                             "abs_pct_error": abs(predicted[step - 1] - act) / act * 100})
    return pd.DataFrame(rows)


# ------------------------------------------------------------------------- early warning
def early_warning(jobseeker, unemployment):
    js_growth = jobseeker.pct_change(4) * 100
    ue_change = unemployment.diff(4)
    out = []
    for lag in range(0, 5):
        pair = pd.concat([js_growth, ue_change.shift(lag)], axis=1).dropna()
        out.append({"lag_quarters": lag, "quarters_compared": len(pair),
                    "correlation": round(pair.iloc[:, 0].corr(pair.iloc[:, 1]), 3)})
    return pd.DataFrame(out)


def main():
    FIGURES.mkdir(parents=True, exist_ok=True)
    by_type = pd.read_csv(PROCESSED / "benefits_by_type.csv", parse_dates=["quarter_end"])
    unemp = pd.read_csv(PROCESSED / "unemployment.csv", parse_dates=["quarter_end"])

    js = (by_type[(by_type.benefit_type == "Jobseeker Support")
                  & (by_type.quarter_end >= FIRST_ACTUAL)]
          .set_index("quarter_end")["recipients"].astype(float).asfreq("QE-DEC"))
    # same quarters as the benefit series, so results match query Q5.1 in SQL
    ue = (unemp[unemp.quarter_end >= FIRST_ACTUAL]
          .set_index("quarter_end")["unemployment_rate_pct"].asfreq("QE-DEC"))

    # 1-2. back-test and compare methods
    bt = backtest(js)
    bt.to_csv(PROCESSED / "forecast_backtest.csv", index=False)
    summary = (bt.pivot_table(index="method", columns="horizon",
                              values="abs_pct_error", aggfunc="mean").round(1))
    summary["all horizons"] = bt.groupby("method")["abs_pct_error"].mean().round(1)
    summary = summary.sort_values("all horizons")
    best = summary.index[0]

    # 3. final forecast with the best method, 80% interval by simulation
    if best == "Holt-Winters (damped)":
        model = holt_winters_model(js)
        point = model.forecast(HORIZON)
        sims = model.simulate(HORIZON, repetitions=INTERVAL_SIMULATIONS, error="add",
                              anchor="end", random_state=42)
        lower, upper = sims.quantile(0.10, axis=1), sims.quantile(0.90, axis=1)
    else:
        idx = pd.date_range(js.index[-1], periods=HORIZON + 1, freq="QE-DEC")[1:]
        point = pd.Series(METHODS[best](js, HORIZON), index=idx)
        # empirical interval from back-test errors at each horizon
        errs = bt[bt.method == best].assign(
            pct=lambda d: (d.actual - d.forecast) / d.forecast)
        q = errs.groupby("horizon")["pct"].quantile([0.10, 0.90]).unstack()
        lower = point * (1 + q[0.10].to_numpy())
        upper = point * (1 + q[0.90].to_numpy())

    history = pd.DataFrame({"quarter_end": js.index.date, "type": "Actual",
                            "recipients": js.to_numpy().round(), "lower_80": np.nan,
                            "upper_80": np.nan})
    future = pd.DataFrame({"quarter_end": point.index.date, "type": "Forecast",
                           "recipients": point.to_numpy().round(),
                           "lower_80": np.asarray(lower).round(),
                           "upper_80": np.asarray(upper).round()})
    combined = pd.concat([history, future], ignore_index=True)
    combined["method"] = best
    combined.to_csv(PROCESSED / "forecast_jobseeker.csv", index=False)

    # 4. early warning
    ew = early_warning(js, ue)
    ew.to_csv(PROCESSED / "early_warning.csv", index=False)

    # chart
    fig, ax = plt.subplots(figsize=(10, 4.8))
    recent = js[js.index >= "2017-01-01"]
    ax.plot(recent.index, recent / 1000, color="#1f4e79", lw=2, label="Actual")
    joined = pd.concat([js.iloc[-1:], point])          # connect forecast to last actual
    ax.plot(joined.index, joined / 1000, color="#c55a11", lw=2, ls="--", marker="o",
            markevery=list(range(1, len(joined))), label=f"Forecast: {best}")
    ax.fill_between(point.index, np.asarray(lower) / 1000, np.asarray(upper) / 1000,
                    color="#c55a11", alpha=0.18, label="80% interval")
    ax.axvspan(pd.Timestamp("2020-04-01"), pd.Timestamp("2021-12-31"), color="grey",
               alpha=0.12, label="COVID-19 period")
    ax.set_title("Jobseeker Support recipients, with four-quarter forecast", loc="left")
    ax.set_ylabel("Recipients (thousands)")
    ax.grid(alpha=0.3)
    ax.legend(frameon=False, loc="upper left")
    for side in ("top", "right"):
        ax.spines[side].set_visible(False)
    ax.text(0, -0.13, "Source: MSD Benefit Fact Sheets. Forecast and chart by Avinash M.",
            transform=ax.transAxes, fontsize=8, color="grey")
    fig.tight_layout()
    fig.savefig(FIGURES / "jobseeker_forecast.png", dpi=150)

    # report
    print("Back-test: mean absolute % error by forecast horizon (quarters ahead)")
    print(summary.to_string())
    print(f"\nBest method: {best}")
    print("\nForecast for Jobseeker Support (80% interval):")
    for d, p, lo, hi in zip(point.index, point, np.asarray(lower), np.asarray(upper)):
        print(f"  {d:%b %Y}: {p:,.0f}  ({lo:,.0f} to {hi:,.0f})")
    print("\nEarly warning: correlation of unemployment change with Jobseeker growth")
    print(ew.to_string(index=False))
    print(f"\nSaved forecast files to {PROCESSED.relative_to(ROOT)} "
          f"and chart to {FIGURES.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
