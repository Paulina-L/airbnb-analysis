{{ config(materialized='table') }}

SELECT
    -- Row grain identifier (excluded from ML feature matrix X; used for evaluation joins)
    listing_id,

    -- Spatial & neighborhood supply features
    neighbourhood_group,
    neighbourhood,
    latitude,
    longitude,
    neighbourhood_listing_count,

    -- Property & policy features
    room_type,
    cancellation_policy,
    is_instant_bookable,
    building_age_years,
    minimum_nights_cleaned,
    has_house_rules,
    is_extensive_house_rules,

    -- Host scale & trust features
    is_verified_host,
    host_listing_count,
    host_segment,

    -- Availability & demand signals (target-independent)
    availability_365_cleaned,
    is_zero_availability,
    number_of_reviews,
    has_reviews,
    days_since_last_review,
    reviews_per_month,
    review_rate_number,

    -- Modeling targets (log_price for training; raw price for back-transformed dollar metrics)
    log_price,
    price
FROM {{ ref('int_airbnb_listings') }}