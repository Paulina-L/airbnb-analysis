{{ config(materialized='table') }}

SELECT
    -- Primary key & descriptive identifiers
    listing_id,
    host_id,
    listing_name,
    host_name,

    -- Host profile & segmentation
    is_verified_host,
    host_listing_count,
    host_segment,

    -- Geography & local market context
    neighbourhood_group,
    neighbourhood,
    latitude,
    longitude,
    neighbourhood_listing_count,
    neighbourhood_avg_price,
    borough_avg_price,
    price_vs_neighbourhood_ratio,

    -- Property & policy attributes
    room_type,
    cancellation_policy,
    is_instant_bookable,
    construction_year,
    building_age_years,
    minimum_nights_cleaned,
    has_house_rules,
    is_extensive_house_rules,

    -- Pricing, tiers & revenue proxies
    price,
    log_price,
    service_fee,
    service_fee_ratio,
    total_first_night_cost,
    price_tier,

    -- Calendar availability & utilization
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
FROM {{ ref('int_airbnb_listings') }}