{{ config(materialized='table') }}

WITH base_tiering AS (
    SELECT
        *,
        -- Natural log-transformed target variable for ML price regression
        LN(price) AS log_price,
        -- Local neighbourhood price tercile (tie-broken by listing_id for determinism)
        NTILE(3) OVER (
            PARTITION BY neighbourhood
            ORDER BY price ASC, listing_id ASC
        ) AS tier_id
    FROM {{ ref('stg_airbnb_listings') }}
    WHERE price > 0
      AND price IS NOT NULL
)

SELECT
    base_tiering.*,
    CASE tier_id
        WHEN 1 THEN 'Budget'
        WHEN 2 THEN 'Mid-Range'
        WHEN 3 THEN 'Luxury'
    END AS price_tier
FROM base_tiering