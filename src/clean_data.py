"""
clean_data.py
Turns the raw MSD Benefit Fact Sheet Excel files into clean, tidy CSV tables.

Input  (data/raw/):
    MSD "National level data tables" (Excel), as downloaded from msd.govt.nz:
    September 2016 release (covers Sep 2011 - Sep 2016)
    September 2021 release (covers Sep 2016 - Sep 2021)
    September 2026 release (covers Sep 2021 - Sep 2026)
    Files are found by the year in their name, e.g. ...-sep-2016.xlsx

    Stats NZ "Labour market statistics: September 2026 quarter - CSV" (ZIP), as downloaded
    from stats.govt.nz. Only the Household Labour Force Survey file inside it is read.

Output (data/processed/):
    benefits_by_type.csv            quarter x benefit type, Sep 2011 - Sep 2026
    benefits_by_characteristic.csv  quarter x characteristic (age, gender, duration,
                                    Jobseeker subgroup), Sep 2016 - Sep 2026
    release_overlap_check.csv       same quarter reported in two releases, side by side
    unemployment.csv                quarterly unemployment rate and number unemployed
                                    (seasonally adjusted), 2011 - 2026

Run from the project folder:
    python src/clean_data.py
"""

from datetime import date, datetime
from pathlib import Path
import warnings
import zipfile

import openpyxl
import pandas as pd

warnings.filterwarnings("ignore", category=UserWarning)  # openpyxl header/footer noise

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "data" / "raw"
OUT = ROOT / "data" / "processed"

# Newest release first: when two releases report the same quarter, the newer one wins.
RELEASE_YEARS = {"2026-09": "2026", "2021-09": "2021", "2016-09": "2016"}


def release_file(release):
    """Find the downloaded Excel file for a release by the year in its file name."""
    year = RELEASE_YEARS[release]
    matches = [p for p in RAW.glob("*.xlsx") if year in p.stem and "national" in p.stem.lower()]
    if len(matches) != 1:
        raise FileNotFoundError(f"Expected one national tables file for {year} in {RAW}, "
                                f"found {len(matches)}")
    return matches[0]


RELEASES = list(RELEASE_YEARS)

# Benefit counts before the Welfare Reform (15 July 2013) are MSD estimates mapped onto
# the new benefit categories, so they are flagged and not used for modelling.
FIRST_ACTUAL_QUARTER = date(2013, 9, 30)

# The characteristic tables in the 2016 release are misaligned for several quarters
# (values sit on the group-heading row), and ethnicity reporting changed to "total
# response" in December 2021, so characteristic data use the 2021 and 2026 releases only
# and leave out ethnicity.
CHARACTERISTIC_RELEASES = ["2026-09", "2021-09"]
KEEP_CHARACTERISTICS = {"gender", "age group", "continuous duration", "benefit subgroup"}

MONTHS = {m: i for i, m in enumerate(
    ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"], 1)}


def to_quarter_end(value):
    """Turn a header cell (datetime or text like 'Sep-21') into the quarter-end date."""
    if isinstance(value, datetime):
        year, month = value.year, value.month
    elif isinstance(value, str) and len(value.strip()) == 6 and value.strip()[3] == "-":
        text = value.strip().lower()
        if text[:3] not in MONTHS:
            return None
        year, month = 2000 + int(text[4:]), MONTHS[text[:3]]
    else:
        return None
    if month not in (3, 6, 9, 12):
        return None
    return (pd.Timestamp(year=year, month=month, day=1) + pd.offsets.MonthEnd(0)).date()


def clean_label(value):
    if not isinstance(value, str):
        return None
    text = value.replace("\xa0", " ").strip()
    return text if text and text != "." else None


def read_sheet(path, sheet_name):
    """Return (quarter_columns, rows) where rows are (labels, values-by-quarter)."""
    ws = openpyxl.load_workbook(path, data_only=True)[sheet_name]
    rows = list(ws.iter_rows(values_only=True))

    header_idx, quarter_cols = None, {}
    for i, row in enumerate(rows):
        found = {j: to_quarter_end(v) for j, v in enumerate(row) if to_quarter_end(v)}
        if len(found) >= 5:
            header_idx, quarter_cols = i, found
            break
    if header_idx is None:
        raise ValueError(f"No quarter header found in {path.name} / {sheet_name}")

    first_q = min(quarter_cols)
    parsed = []
    for row in rows[header_idx + 1:]:
        labels = [clean_label(v) for v in row[:first_q]]
        labels = [x for x in labels if x]
        values = {}
        for j, q in quarter_cols.items():
            v = row[j] if j < len(row) else None
            values[q] = float(v) if isinstance(v, (int, float)) else None
        if labels or any(v is not None for v in values.values()):
            parsed.append((labels, values))
    return quarter_cols, parsed


def find_sheet(path, starts_with):
    names = openpyxl.load_workbook(path, read_only=True).sheetnames
    return next(n for n in names if n.replace(" ", "").lower().startswith(starts_with))


# ---------------------------------------------------------------- benefit type totals
def benefits_by_type():
    records = []
    for release in RELEASES:
        path = release_file(release)
        _, rows = read_sheet(path, find_sheet(path, "summarytable-last5"))
        for labels, values in rows:
            if not labels:
                continue
            benefit = labels[-1]
            for q, v in values.items():
                if v is not None:
                    records.append((q, benefit, v, release))
    df = pd.DataFrame(records, columns=["quarter_end", "benefit_type", "recipients", "release"])
    return df


# ---------------------------------------------------------- recipient characteristics
def normalise_characteristic(text):
    t = text.lower().replace("sub group", "subgroup")
    return t


def normalise_category(text):
    return (text.replace("Jobseeker - ", "Jobseeker Support - ")
                .replace("  ", " ")
                .strip())


def benefits_by_characteristic():
    records = []
    sheets = {"Main benefits": "mainbenefits-last5", "Jobseeker Support": "js-last5"}
    for release in CHARACTERISTIC_RELEASES:
        path = release_file(release)
        for benefit, prefix in sheets.items():
            _, rows = read_sheet(path, find_sheet(path, prefix))
            group = None
            for labels, values in rows:
                has_values = any(v is not None for v in values.values())
                if len(labels) >= 2:            # 2026 layout: group and category on one row
                    group, category = labels[0], labels[1]
                elif len(labels) == 1 and not has_values:
                    group = labels[0]           # 2021 layout: group on its own row
                    continue
                elif len(labels) == 1:
                    category = labels[0]
                    if group is None and category.lower().startswith("total"):
                        continue
                    if len(labels) == 1 and category in ("Total", "Total All Main Benefits"):
                        continue
                else:
                    continue
                characteristic = normalise_characteristic(group)
                if characteristic not in KEEP_CHARACTERISTICS:
                    continue
                for q, v in values.items():
                    if v is not None:
                        records.append((q, benefit, characteristic.capitalize(),
                                        normalise_category(category), v, release))
    return pd.DataFrame(records, columns=["quarter_end", "benefit", "characteristic",
                                          "category", "recipients", "release"])


# ------------------------------------------------------------------- unemployment
# Household Labour Force Survey, Labour Force Status by Sex, seasonally adjusted, both sexes
HLFS_SERIES = {
    "HLFQ.S1F3S": "unemployment_rate_pct",
    "HLFQ.S1B3S": "unemployed_thousands",
}


def unemployment():
    zips = list(RAW.glob("labour-market-statistics*.zip"))
    if len(zips) != 1:
        raise FileNotFoundError(f"Expected one Stats NZ labour market ZIP in {RAW}")
    with zipfile.ZipFile(zips[0]) as z:
        name = next(n for n in z.namelist() if "/hlfs-" in n and n.endswith(".csv"))
        parts = []
        with z.open(name) as f:
            for chunk in pd.read_csv(f, usecols=["Series_reference", "Period", "Data_value"],
                                     dtype=str, encoding="utf-8-sig", chunksize=200_000):
                parts.append(chunk[chunk["Series_reference"].isin(HLFS_SERIES)])
    df = pd.concat(parts)
    # Period is written as YYYY.MM, e.g. 2026.09 = September 2026 quarter
    df["quarter_end"] = [
        (pd.Timestamp(year=int(p[:4]), month=int(p[5:7]), day=1) + pd.offsets.MonthEnd(0)).date()
        for p in df["Period"]]
    df["value"] = df["Data_value"].astype(float)
    wide = (df.pivot(index="quarter_end", columns="Series_reference", values="value")
              .rename(columns=HLFS_SERIES).reset_index())
    return wide[wide["quarter_end"] >= date(2011, 9, 30)].reset_index(drop=True)


# ------------------------------------------------------------------------ helpers
def dedupe_and_check(df, keys):
    """Keep the newest release per quarter and report quarters seen in two releases."""
    df = df.sort_values("release", ascending=False)
    dup = df[df.duplicated(keys, keep=False)]
    overlap = (dup.pivot_table(index=keys, columns="release", values="recipients")
                  .reset_index())
    clean = df.drop_duplicates(keys, keep="first").sort_values(keys)
    return clean.reset_index(drop=True), overlap


def main():
    OUT.mkdir(parents=True, exist_ok=True)

    by_type, overlap_type = dedupe_and_check(benefits_by_type(), ["quarter_end", "benefit_type"])
    by_type["is_estimate"] = by_type["quarter_end"] < FIRST_ACTUAL_QUARTER
    by_type["recipients"] = by_type["recipients"].astype(int)
    by_type.to_csv(OUT / "benefits_by_type.csv", index=False)

    by_char, overlap_char = dedupe_and_check(
        benefits_by_characteristic(), ["quarter_end", "benefit", "characteristic", "category"])
    by_char["recipients"] = by_char["recipients"].astype(int)
    by_char.to_csv(OUT / "benefits_by_characteristic.csv", index=False)

    overlap = pd.concat([overlap_type.assign(table="by_type"),
                         overlap_char.assign(table="by_characteristic")], ignore_index=True)
    overlap.to_csv(OUT / "release_overlap_check.csv", index=False)

    unemp = unemployment()
    unemp.to_csv(OUT / "unemployment.csv", index=False)

    # ---- data quality checks (fail loudly if something is wrong)
    quarters = sorted(by_type["quarter_end"].unique())
    expected = pd.date_range(quarters[0], quarters[-1], freq="QE").date
    assert list(quarters) == list(expected), "Missing quarters in benefits_by_type"
    parts = by_type[by_type.benefit_type != "Total"].groupby("quarter_end")["recipients"].sum()
    total = by_type[by_type.benefit_type == "Total"].set_index("quarter_end")["recipients"]
    worst_gap = (parts - total).abs().max()
    assert worst_gap <= 10, f"Benefit types do not add up to Total (gap {worst_gap})"

    print(f"benefits_by_type.csv            {len(by_type):>5} rows, "
          f"{quarters[0]} to {quarters[-1]} ({len(quarters)} quarters)")
    print(f"benefits_by_characteristic.csv  {len(by_char):>5} rows, "
          f"{by_char.quarter_end.min()} to {by_char.quarter_end.max()}")
    print(f"release_overlap_check.csv       {len(overlap):>5} overlapping values compared")
    print(f"unemployment.csv                {len(unemp):>5} rows, "
          f"{unemp.quarter_end.min()} to {unemp.quarter_end.max()}, latest rate "
          f"{unemp.unemployment_rate_pct.iloc[-1]}%")
    assert unemp["quarter_end"].max() == by_type["quarter_end"].max(), \
        "Unemployment and benefit data end in different quarters"
    print(f"Largest gap between benefit types and Total: {worst_gap:.0f} (random rounding)")


if __name__ == "__main__":
    main()
