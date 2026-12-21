# NYC Airbnb Analytics & ML Pricing Pipeline

An end-to-end analytics engineering and machine learning project built on **NYC Airbnb Open Data (102,599 raw rows / 101,811 deduplicated staging rows)**. Designed to mirror a production cloud data workflow at zero cost—combining Hive-partitioned **AWS S3**, containerized **PostgreSQL 17**, layered **dbt Core**, **scikit-learn**, automated **pytest** contract tests in **GitHub Actions**, and an interactive **Streamlit** application.

Rather than chasing an inflated R² with leakage features, this project prioritizes **data integrity, evidence-based modeling, honest evaluation metrics (5-fold CV `log_r2 ≈ 0.015`)**, and thorough root-cause investigation.

---

## Architecture

```text
AWS S3 Raw Landing Zone (eu-north-1, private, Hive-partitioned)
  raw/nyc_airbnb/ingestion_date=2026-12-06/airbnb_data.csv
        │
        ▼  src/ingest_s3_to_postgres.py (boto3 + psycopg v3 COPY FROM STDIN)
Dockerized PostgreSQL 17 (nyc_airbnb_dw)
  raw.airbnb_listings (all TEXT + _loaded_at TIMESTAMPTZ, 102,599 rows)
        │
        ▼  dbt Core (airbnb_analysis) — airbnb_dbt_svc service role
  ├── staging/ (views):      stg_airbnb_listings.sql   (dedup, regex casts, bounds, 101,811 rows)
  ├── intermediate/ (views): int_airbnb_listings.sql   (clamping, host/market windows, flags)
  └── marts/ (tables):
        ├── mart_nyc_airbnb_analytics.sql  (BI / reporting & KPI slicing)
        └── mart_ml_pricing_features.sql   (leakage-free ML feature contract)
        │
        ├──▶ GitHub Actions CI (.github/workflows/ci.yml)
        │      ├── dbt-parse: dbt deps && dbt parse --no-partial-parse
        │      └── ml-tests:  python -m pytest -v (synthetic contract & leakage tests)
        │
        ▼  ml/ (scikit-learn ColumnTransformer: Ridge vs. HistGradientBoostingRegressor)
models_artifacts/airbnb_pricing_model.joblib
        │
        ▼
Streamlit Web App (app/streamlit_app.py)
  ├── Market Overview
  ├── Price Estimator (dependent Borough → Neighbourhood filtering)
  └── Model Evaluation
```

---

## Key Data Quality Finding: Why CV `log_r2 ≈ 0.015`

After stripping target-leakage columns (such as `service_fee`, which has a deterministic \~20% ratio to `price`) and preserving genuine `NULL` values instead of silent imputation, the 5-fold cross-validated `log_r2` settled at **\~0.015**.

When the Streamlit Price Estimator predicted nearly identical nightly rates for `Entire home/apt` and `Private room`, a dbt diagnostic query (`analyses/check_room_type.sql`) against `mart_nyc_airbnb_analytics` confirmed it was **a quirk of the source Kaggle dataset itself**, not a pipeline or encoder bug:

| Room Type | Listings | Median Price | Mean Price |
| --- | ---: | ---: | ---: |
| Shared room | 2,200 | \$651.50 | \$634.83 |
| Hotel room | 115 | \$643.00 | \$666.39 |
| Entire home/apt | 53,296 | \$624.00 | \$625.24 |
| Private room | 46,200 | \$623.00 | \$624.94 |

Across nearly 100,000 primary listings, the median price gap between `Entire home/apt` and `Private room` is **\$1** (\$0.30 on the mean). Reporting \~0.015 transparently—and surfacing that disclaimer directly in the UI—demonstrates faithful modeling rather than overfitting to leakage.

---

## Empirical Data Quality & Anomaly Audit

Every column group in `stg_airbnb_listings` and `int_airbnb_listings` was profiled before transformation rules were written:

| Column / Domain | Anomaly Found | Resolution & Warehouse Contract |
| --- | --- | --- |
| `listing_id` | Duplicate records in raw CSV | Deduplicated in `stg_` via `ROW_NUMBER()`; enforced `unique` + `not_null` |
| `last_review_date` | 5 future dates (up to year **2058**) shifting global `MAX()` by 36 years | Anchored to `snapshot_date: '2022-05-21'` in `dbt_project.yml`; bounded `stg_` to `['2008-01-01', snapshot_date]` (nullifying only invalid dates) |
| `host_id` portfolio count | `calculated_host_listings_count` undercounted actual listings | Reconciled via `GREATEST(COALESCE(reported, 1), COUNT(*) OVER (PARTITION BY host_id))` |
| `minimum_nights` | 400 nulls, 13 negative (min `-1223`), 35 rows `> 365` | Preserved raw integer in `stg_` for auditability; clamped `minimum_nights_cleaned` to `[1, 365]` in `int_` |
| `availability_365` | 448 nulls, 430 negative, 2,743 rows `> 365` (max `3,677`), 23,385 rows (`23%`) equal to `0` | Clamped to `[0, 365]` and added `is_zero_availability` boolean flag to distinguish snoozed calendars from booked listings |
| `review_rate_number` | 319 missing ratings on a `[1, 5]` integer scale | Kept as `NULL` in SQL (avoiding `0` looking worse than 1 star); deferred imputation to `scikit-learn` after train/test split |
| `reviews_per_month` & `number_of_reviews` | 15,791 / 183 nulls on unreviewed listings | Coalesced to `0` in `int_` alongside boolean `has_reviews` flag (factually true for unreviewed listings) |
| `house_rules` | 51,707 nulls (`50.8%`); P75 length is `380` chars | Normalized blanks to `NULL`; engineered `has_house_rules` and P75-backed `is_extensive_house_rules (> 380)` |
| `neighbourhood` | Blank labels & sparse neighbourhoods (`< 10` listings) | Standardized blanks to `'Unknown'`; fell back to borough-level benchmarks when count `< 10` |
| `price` & `service_fee` | Currency strings (`$`, commas), zero/null prices, \~20% deterministic `service_fee` | Regex-guarded parsing in `stg_`; filtered `price > 0` in `int_`; stripped `service_fee` from `mart_ml_pricing_features` |
| `latitude` / `longitude` / `construction_year` | Out-of-NYC coordinates & invalid years | Bounded to NYC box (`[40.47, 40.92]`, `[-74.26, -73.70]`) and years `[1800, 2022]` |

---

## Engineering Highlights

* **Resilient ELT Ingestion:** Raw CSV streams from S3 (or local dry-run via `--local`) into PostgreSQL via native `COPY FROM STDIN` as `TEXT` columns with `psycopg.sql.Identifier` quoting—preventing SQL injection and ensuring dirty CSV tokens never crash ingestion.
* **Zero-Secret Hygiene:** `.env` (git-ignored) + `.env.example` template, Docker Compose `${...}` substitution, `python-dotenv` strict `os.environ[...]` lookups, and dbt `env_var()` profiles using a dedicated `airbnb_dbt_svc` role.
* **Leakage Defense in Depth:** Separate BI (`mart_nyc_airbnb_analytics`) and ML (`mart_ml_pricing_features`) marts, paired with an explicit `ALL_FEATURE_COLS` allow-list and `FORBIDDEN_FEATURE_COLS` blocklist verified in CI by `tests/test_ml_pipeline.py`.
* **Regex-Guarded Casting:** Bounded PostgreSQL regular expressions (`~ '^-?[0-9]{1,9}(\.[0-9]+)?$'`) degrade malformed future strings cleanly to `NULL` instead of breaking the dbt DAG.
* **Production-Style Streamlit UX:** Dependent `Borough → Neighbourhood` filtering (outside `st.form`), integer sliders for review rating (`1–5`) and building age (`0–150`), a `Has Reviews` toggle, bucketed recency `st.select_slider`, internal `log_price` tucked inside the debug payload expander, and dtype-safe inference matching `ml/data_loader.py`.

---

## Screenshots

![Market Overview](docs/market_overview.png) ![Price Estimator](docs/price_estimator.png) ![Model Evaluation](docs/model_evaluation.png)

---

## Repository Structure

```text
├── .github/workflows/ci.yml        # Parallel dbt-parse and pytest CI jobs
├── analyses/                       # Portable diagnostic SQL (compiled via dbt compile)
│   ├── check_room_type.sql
│   ├── marts_checks.sql
│   └── raw_data_profiling.sql
├── app/streamlit_app.py            # Market Overview, Price Estimator & Model Evaluation UI
├── docs/                           # App screenshots for README
├── ml/                             # Feature config, data loader, pipeline & 5-fold CV training
├── models/
│   ├── staging/                    # stg_airbnb_listings.sql, sources.yml, schema.yml
│   ├── intermediate/               # int_airbnb_listings.sql, schema.yml
│   └── marts/                      # mart_nyc_airbnb_analytics & mart_ml_pricing_features
├── src/ingest_s3_to_postgres.py    # Idempotent S3/local → Postgres COPY loader
├── tests/                          # Synthetic unit, contract & leakage tests (pytest)
├── .env.example                    # Sanitized environment variable template
├── dbt_project.yml                 # Layer routing & snapshot_date / snapshot_year vars
├── docker-compose.yml              # Containerized PostgreSQL 17 with healthcheck
├── package-lock.yml                # Locked dbt package versions
├── packages.yml                    # dbt package dependencies (dbt_utils)
├── profiles.yml                    # env_var()-driven dbt connection profile
└── requirements.txt                # Pinned Python dependencies
```[cite: 20, 22]

Then push that one-line cleanup:
```powershell
git add README.md
git commit -m "docs: sync repository tree in README with repo"
git push

```

---

## How to Run Locally

```bash
# 1. Configure environment variables
cp .env.example .env
# Fill in POSTGRES_* and (optionally) AWS_* values in .env

# 2. Start PostgreSQL 17
docker compose up -d

# 3. Load raw CSV into PostgreSQL (use --local for offline dry run)
python src/ingest_s3_to_postgres.py --local

# 4. Build & test dbt models
dbt deps
dbt build

# 5. Run ML contract & leakage tests
python -m pytest -v

# 6. Train pricing model (optional if using saved artifact)
python -m ml.train

# 7. Launch Streamlit app
streamlit run app/streamlit_app.py
```

---

## Future Production Roadmap

* Swap local Docker PostgreSQL for a cloud warehouse (e.g., **Snowflake**).
* Add an ephemeral PostgreSQL service container in GitHub Actions so CI runs full `dbt build` on seed fixtures (beyond `dbt parse`).
* Orchestrate incremental dbt runs, `dbt source freshness`, and periodic retraining/drift monitoring via **Airflow** or **Dagster**.