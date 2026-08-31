{{ config(
    materialized='table',
    tags=['core', 'bi']
) }}

WITH enriched_listings AS (
    SELECT * FROM {{ ref('int_airbnb_listings') }}
)

SELECT 
    neighbourhood,
    room_type,
    COUNT(id) AS total_listings,
    ROUND(AVG(price), 2) AS avg_price,
    ROUND(AVG(minimum_nights), 1) AS avg_minimum_nights,
    SUM(number_of_reviews) AS total_reviews,
    ROUND(AVG(availability_365), 1) AS avg_annual_availability

FROM enriched_listings
GROUP BY neighbourhood, room_type