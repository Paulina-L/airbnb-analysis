/*
  Post-Build Marts Sanity & Distribution Audit
  Purpose: Human-readable verification of mart row counts, pricing tiers,
           and ML feature distributions after `dbt build`.
  Usage:   Run `dbt compile --select analyses/marts_checks` and execute
           the compiled SQL from `target/compiled/` in your SQL client.
*/

-- 1. Layer-to-layer row count & grain parity check
SELECT
    'stg_airbnb_listings' AS layer,
    COUNT(*) AS total_rows,
    COUNT(DISTINCT listing_id) AS distinct_listings
FROM {{ ref('stg_airbnb_listings') }}
UNION ALL
SELECT
    'int_airbnb_listings' AS layer,
    COUNT(*) AS total_rows,
    COUNT(DISTINCT listing_id) AS distinct_listings
FROM {{ ref('int_airbnb_listings') }}
UNION ALL
SELECT
    'mart_nyc_airbnb_analytics' AS layer,
    COUNT(*) AS total_rows,
    COUNT(DISTINCT listing_id) AS distinct_listings
FROM {{ ref('mart_nyc_airbnb_analytics') }}
UNION ALL
SELECT
    'mart_ml_pricing_features' AS layer,
    COUNT(*) AS total_rows,
    COUNT(DISTINCT listing_id) AS distinct_listings
FROM {{ ref('mart_ml_pricing_features') }};

-- 2. BI Mart pricing tier & host segment distribution
SELECT
    price_tier,
    host_segment,
    COUNT(*) AS listing_count,
    ROUND(AVG(price), 2) AS avg_price,
    ROUND(AVG(total_first_night_cost), 2) AS avg_first_night_cost,
    ROUND(AVG(estimated_annual_revenue), 2) AS avg_est_annual_revenue
FROM {{ ref('mart_nyc_airbnb_analytics') }}
GROUP BY 1, 2
ORDER BY 1, 2;

-- 3. ML Feature Mart target & missingness sanity check
SELECT
    COUNT(*) AS total_rows,
    ROUND(AVG(log_price), 4) AS mean_log_price,
    ROUND(STDDEV(log_price), 4) AS std_log_price,
    COUNT(*) FILTER (WHERE building_age_years IS NULL) AS missing_building_age,
    COUNT(*) FILTER (WHERE days_since_last_review IS NULL) AS missing_days_since_review,
    COUNT(*) FILTER (WHERE review_rate_number IS NULL) AS missing_review_rate
FROM {{ ref('mart_ml_pricing_features') }};