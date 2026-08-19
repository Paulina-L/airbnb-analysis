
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
                -- more analysis needed later to fill NULL values
                CAST(instant_bookable AS SIGNED) AS instant_bookable, 
                COALESCE(cancellation_policy, "Unknown") AS cancellation_policy,
                -- more analysis needed later to fill NULL values
                `room type` AS room_type, 
                -- leave NULLs
                CAST(`Construction year` AS SIGNED) AS construction_year, 
                -- Clean price
                 CAST(REPLACE(REPLACE(price, '$', ''), ',', '') AS DECIMAL(10, 2)) AS price,
                -- Clean service fee
                CAST(REPLACE(REPLACE(`service fee`, '$', ''), ',', '') AS DECIMAL(10, 2)) AS service_fee,
                -- booking reqires at least 1 night, so set it to default
                CAST(COALESCE(`minimum nights`, 1) AS SIGNED) AS minimum_nights, 
                CAST(COALESCE(`number of reviews`, 0) AS SIGNED) AS number_of_reviews,
                -- leave NULL
                STR_TO_DATE(`last review`, '%m/%d/%Y') AS last_review,
                COALESCE(`reviews per month`, 0.0) AS reviews_per_month,
                CAST(COALESCE(`review rate number`, 0) AS SIGNED) AS review_rate_number,
                -- has to be at least 1, so set it to default
                CAST(COALESCE(`calculated host listings count`, 1) AS SIGNED) AS calculated_host_listings_count, 
                -- check later what to do with missing values, 0 might mean its fully booked
                CAST(`availability 365` AS SIGNED) AS availability_365, 
                COALESCE(house_rules, "Unknown") AS house_rules,
                -- there were duplicates in test, adding rn to remove them in final select
                ROW_NUMBER() OVER(PARTITION BY id ORDER BY price) AS rn 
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




