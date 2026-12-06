-- =============================================================================
-- Raw NYC Airbnb Data Profiling (Pre-Staging)
-- Purpose: Document data quality anomalies in raw.airbnb_listings that drive
--          cleaning, casting, and deduplication rules in stg_airbnb_listings.
-- =============================================================================

-- 1. Check total row count vs. distinct listing IDs (identifies duplicates)
SELECT
    COUNT(*) AS total_raw_rows,
    COUNT(DISTINCT NULLIF(TRIM(id), '')) AS distinct_listing_ids,
    COUNT(*) - COUNT(DISTINCT NULLIF(TRIM(id), '')) AS duplicate_or_null_id_rows
FROM {{ source('raw_nyc_airbnb', 'airbnb_listings') }};

-- 2. Audit categorical values & typos in neighbourhood_group
SELECT
    neighbourhood_group,
    COUNT(*) AS row_count
FROM {{ source('raw_nyc_airbnb', 'airbnb_listings') }}
GROUP BY neighbourhood_group
ORDER BY row_count DESC;

-- 3. Audit room_type and host_identity_verified distinct values
SELECT
    room_type,
    COUNT(*) AS row_count
FROM {{ source('raw_nyc_airbnb', 'airbnb_listings') }}
GROUP BY room_type
ORDER BY row_count DESC;

SELECT
    host_identity_verified,
    COUNT(*) AS row_count
FROM {{ source('raw_nyc_airbnb', 'airbnb_listings') }}
GROUP BY host_identity_verified
ORDER BY row_count DESC;

-- 4. Check missing/zero prices and currency formatting ('$1,200 ')
SELECT
    COUNT(*) AS total_rows,
    COUNT(*) FILTER (WHERE NULLIF(TRIM(price), '') IS NULL) AS null_or_blank_price,
    COUNT(*) FILTER (
        WHERE NULLIF(TRIM(REPLACE(REPLACE(price, '$', ''), ',', '')), '')::NUMERIC <= 0
    ) AS zero_or_negative_price
FROM {{ source('raw_nyc_airbnb', 'airbnb_listings') }};

-- 5. Confirm 100% NULL / redundant columns dropped in staging
SELECT
    COUNT(*) AS total_rows,
    COUNT(NULLIF(TRIM(license), '')) AS non_null_license_count,
    COUNT(DISTINCT NULLIF(TRIM(country), '')) AS distinct_countries,
    COUNT(DISTINCT NULLIF(TRIM(country_code), '')) AS distinct_country_codes
FROM {{ source('raw_nyc_airbnb', 'airbnb_listings') }};