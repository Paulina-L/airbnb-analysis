{{ config(materialized='table') }}

WITH base_cleaned AS (
    SELECT
        listing_id,
        host_id,
        listing_name,
        host_name,
        host_identity_verified,
        COALESCE(LOWER(host_identity_verified) = 'verified', FALSE) AS is_verified_host,
        neighbourhood_group,
        neighbourhood,
        latitude,
        longitude,
        is_instant_bookable,
        cancellation_policy,
        room_type,
        construction_year,
        price,
        COALESCE(service_fee, 0) AS service_fee,
        minimum_nights,
        -- Clamp minimum_nights to realistic [1, 365] bounds for ML/BI stability
        CASE
            WHEN minimum_nights IS NULL OR minimum_nights < 1 THEN 1
            WHEN minimum_nights > 365 THEN 365
            ELSE minimum_nights
        END AS minimum_nights_cleaned,
        COALESCE(number_of_reviews, 0) AS number_of_reviews,
        COALESCE(number_of_reviews, 0) > 0 AS has_reviews,
        last_review_date,
        COALESCE(reviews_per_month, 0) AS reviews_per_month,
        review_rate_number,
        calculated_host_listings_count,
        availability_365,
        -- Clamp availability_365 into valid [0, 365] calendar bounds
        CASE
            WHEN availability_365 IS NULL OR availability_365 < 0 THEN 0
            WHEN availability_365 > 365 THEN 365
            ELSE availability_365
        END AS availability_365_cleaned,
        house_rules,
        _loaded_at,

        -- Dataset snapshot anchor date (prevents feature drift across run dates)
        MAX(last_review_date) OVER () AS dataset_snapshot_date
    FROM {{ ref('stg_airbnb_listings') }}
    WHERE price > 0
      AND price IS NOT NULL
),

market_and_host_metrics AS (
    SELECT
        *,
        -- ML target variable
        LN(price) AS log_price,

        -- Total cost & revenue proxies
        price + service_fee AS total_first_night_cost,
        ROUND(service_fee / NULLIF(price, 0), 3) AS service_fee_ratio,
        365 - availability_365_cleaned AS estimated_booked_nights_365,
        ROUND(price * (365 - availability_365_cleaned), 2) AS estimated_annual_revenue,

        -- Host portfolio metrics (computed from deduplicated warehouse listings)
        GREATEST(
            COALESCE(calculated_host_listings_count, 1),
             COUNT(*) OVER (PARTITION BY host_id)
        ) AS host_listing_count,

        -- Local market context
        COUNT(*) OVER (PARTITION BY neighbourhood) AS neighbourhood_listing_count,
        ROUND(AVG(price) OVER (PARTITION BY neighbourhood), 2) AS neighbourhood_avg_price,
        ROUND(AVG(price) OVER (PARTITION BY neighbourhood_group), 2) AS borough_avg_price,

        -- Deterministic terciles at both neighbourhood and borough levels
        NTILE(3) OVER (
            PARTITION BY neighbourhood
            ORDER BY price ASC, listing_id ASC
        ) AS neighbourhood_tier_id,
        NTILE(3) OVER (
            PARTITION BY neighbourhood_group
            ORDER BY price ASC, listing_id ASC
        ) AS borough_tier_id,

        -- Snapshot-relative temporal features
        (dataset_snapshot_date - last_review_date) AS days_since_last_review,
        CASE
            WHEN construction_year BETWEEN 1800 AND EXTRACT(YEAR FROM dataset_snapshot_date)::INT
                THEN EXTRACT(YEAR FROM dataset_snapshot_date)::INT - construction_year
            ELSE NULL
        END AS building_age_years
    FROM base_cleaned
)

SELECT
    -- Identifiers & descriptors
    listing_id,
    host_id,
    listing_name,
    host_name,
    host_identity_verified,
    is_verified_host,
    host_listing_count,
    CASE
        WHEN host_listing_count = 1 THEN 'Single-Listing Host'
        WHEN host_listing_count BETWEEN 2 AND 5 THEN 'Multi-Listing Host'
        ELSE 'Commercial Operator'
    END AS host_segment,

    -- Geography & market context
    neighbourhood_group,
    neighbourhood,
    latitude,
    longitude,
    neighbourhood_listing_count,
    neighbourhood_avg_price,
    borough_avg_price,
    ROUND(
        price / NULLIF(
            CASE
                WHEN neighbourhood <> 'Unknown' AND neighbourhood_listing_count >= 10
                    THEN neighbourhood_avg_price
                ELSE borough_avg_price
            END,
            0
        ),
        2
    ) AS price_vs_neighbourhood_ratio,

    -- Property & policy attributes
    room_type,
    cancellation_policy,
    is_instant_bookable,
    construction_year,
    building_age_years,
    minimum_nights,
    minimum_nights_cleaned,
    house_rules,

    -- Pricing, tiers & revenue proxies
    price,
    log_price,
    service_fee,
    service_fee_ratio,
    total_first_night_cost,
    CASE
        -- Use neighbourhood tercile when known and sample size >= 10, else fall back to borough tercile
        WHEN neighbourhood <> 'Unknown' AND neighbourhood_listing_count >= 10 THEN
            CASE neighbourhood_tier_id
                WHEN 1 THEN 'Budget'
                WHEN 2 THEN 'Mid-Range'
                WHEN 3 THEN 'Luxury'
            END
        ELSE
            CASE borough_tier_id
                WHEN 1 THEN 'Budget'
                WHEN 2 THEN 'Mid-Range'
                WHEN 3 THEN 'Luxury'
            END
    END AS price_tier,
    availability_365,
    availability_365_cleaned,
    estimated_booked_nights_365,
    estimated_annual_revenue,

    -- Reviews & demand signals
    number_of_reviews,
    has_reviews,
    last_review_date,
    days_since_last_review,
    reviews_per_month,
    review_rate_number,

    -- Lineage
    _loaded_at
FROM market_and_host_metrics