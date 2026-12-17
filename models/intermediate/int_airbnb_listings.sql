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

        CASE
            WHEN construction_year IS NOT NULL
                THEN GREATEST(0, {{ var('snapshot_year') }} - construction_year)
            ELSE NULL
        END AS building_age_years,

        price,
        LN(price) AS log_price,
        COALESCE(service_fee, 0) AS service_fee,
        price + COALESCE(service_fee, 0) AS total_first_night_cost,
        ROUND(COALESCE(service_fee, 0) / NULLIF(price, 0), 3) AS service_fee_ratio,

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
        CASE
            WHEN last_review_date IS NOT NULL
                THEN GREATEST(0, CAST('{{ var("snapshot_date") }}' AS DATE) - last_review_date)
            ELSE NULL
        END AS days_since_last_review,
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

        CASE
            WHEN availability_365 IS NULL OR availability_365 <= 0 THEN TRUE
            ELSE FALSE
        END AS is_zero_availability,

        365 - CASE
            WHEN availability_365 IS NULL OR availability_365 < 0 THEN 0
            WHEN availability_365 > 365 THEN 365
            ELSE availability_365
        END AS estimated_booked_nights_365,

        ROUND(
            price * (
                365 - CASE
                    WHEN availability_365 IS NULL OR availability_365 < 0 THEN 0
                    WHEN availability_365 > 365 THEN 365
                    ELSE availability_365
                END
            ),
            2
        ) AS estimated_annual_revenue,

        house_rules,
        house_rules IS NOT NULL AS has_house_rules,
        COALESCE(LENGTH(house_rules) > 380, FALSE) AS is_extensive_house_rules,

        _loaded_at
    FROM {{ ref('stg_airbnb_listings') }}
    WHERE price > 0
      AND price IS NOT NULL
),

market_and_host_metrics AS (
    SELECT
        *,
        -- Host portfolio metrics (computed from deduplicated warehouse listings)
        GREATEST(
            COALESCE(calculated_host_listings_count, 1),
            COUNT(*) OVER (PARTITION BY host_id)
        ) AS host_listing_count,

        -- Local market context
        CASE
            WHEN neighbourhood IS NOT NULL
                THEN COUNT(*) OVER (PARTITION BY neighbourhood)
            ELSE NULL
        END AS neighbourhood_listing_count,
        CASE
            WHEN neighbourhood IS NOT NULL
                THEN ROUND(AVG(price) OVER (PARTITION BY neighbourhood), 2)
            ELSE NULL
        END AS neighbourhood_avg_price,
        CASE
            WHEN neighbourhood_group IS NOT NULL
                THEN ROUND(AVG(price) OVER (PARTITION BY neighbourhood_group), 2)
            ELSE NULL
        END AS borough_avg_price,

        -- Deterministic terciles at both neighbourhood and borough levels
        NTILE(3) OVER (
            PARTITION BY neighbourhood
            ORDER BY price ASC, listing_id ASC
        ) AS neighbourhood_tier_id,
        NTILE(3) OVER (
            PARTITION BY neighbourhood_group
            ORDER BY price ASC, listing_id ASC
        ) AS borough_tier_id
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
                WHEN neighbourhood IS NOT NULL AND neighbourhood_listing_count >= 10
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
    has_house_rules,
    is_extensive_house_rules,

    -- Pricing, tiers & revenue proxies
    price,
    log_price,
    service_fee,
    service_fee_ratio,
    total_first_night_cost,
    CASE
        -- Use neighbourhood tercile when known and sample size >= 10, else fall back to borough tercile
        WHEN neighbourhood IS NOT NULL AND neighbourhood_listing_count >= 10 THEN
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
    is_zero_availability,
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