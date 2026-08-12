
/*
--------------------------------------------------------------------------------
-- Script Name: 02_clean_listings.sql
-- Purpose: Transforms raw Airbnb data into a clean analytical staging table.
-- EXCLUDED COLUMNS & REASONS:
-- - host id - not important info, there's already ID
-- - country and country code - dataset is only for US
-- - license - no data
--------------------------------------------------------------------------------
*/

WITH source as (
    SELECT * FROM {{source('airbnb', 'raw_listings')}}
),
cleaned AS(
            SELECT 
                id,
                COALESCE(NAME, "Unknown") AS listing_name,
                COALESCE(host_identity_verified, "unconfirmed") AS host_identity_verified,
                COALESCE(`host name`, "Unknown") AS host_name,
                COALESCE(`neighbourhood group`, "Unknown") AS neighbourhood_group,
                COALESCE(neighbourhood, "Unknown") AS neighbourhood,
                CAST(lat AS DECIMAL(10, 8)) AS latitude,
                CAST(`long` AS DECIMAL(10, 8)) AS longitude,
                instant_bookable AS instant_bookable, -- more analysis needed later to fill NULL values
                COALESCE(cancellation_policy, "Unknown") AS cancellation_policy,
                `room type` AS room_type, -- -- more analysis needed later to fill NULL values
                `Construction year` AS construction_year, -- leave NULL
                -- Clean price
                 CAST(REPLACE(REPLACE(price, '$', ''), ',', '') AS DECIMAL(10, 2)) AS price,
                -- Clean service fee
                CAST(REPLACE(REPLACE(`service fee`, '$', ''), ',', '') AS DECIMAL(10, 2)) AS service_fee,
                COALESCE(`minimum nights`, 1) AS minimum_nights, -- booking reqires at least 1 night, so set it to default
                COALESCE(`number of reviews`, 0) AS number_of_reviews,
                `last review` AS last_review, -- leave NULL
                COALESCE(`reviews per month`, 0.0) AS reviews_per_month,
                COALESCE(`review rate number`, 0) AS review_rate_number,
                COALESCE(`calculated host listings count`, 1) AS calculated_host_listings_count, -- has to be at least 1, so set it to default
                `availability 365` AS availability_365, -- check later what to do with missing values, 0 might mean its fully booked
                COALESCE(house_rules, "Unknown") AS house_rules,
                ROW_NUMBER() OVER(PARTITION BY id ORDER BY price) AS rn -- there were duplicates in test, adding rn to remove them in final select
            FROM source
            WHERE price IS NOT NULL 
            AND CAST(REPLACE(REPLACE(price, '$', ''), ',', '') AS DECIMAL(10, 2)) > 0
)
SELECT
        id,
        listing_name,
        host_identity_verified,
        host_name,
        neighbourhood_group,
        neighbourhood,
        latitude,
        longitude,
        instant_bookable,
        cancellation_policy,
        room_type,
        construction_year,
        price,
        service_fee,
        minimum_nights,
        number_of_reviews,
        last_review,
        reviews_per_month,
        review_rate_number,
        calculated_host_listings_count,
        availability_365,
        house_rules
FROM cleaned
WHERE rn = 1




