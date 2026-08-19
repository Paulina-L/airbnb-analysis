{{ config(materialized='table') }}

WITH base_tiering AS (
    SELECT 
        *,
        -- Log-transformed target variable -> for machine learning model
        LN(price) AS log_price,
        -- Local neighborhood tier by quantile
        NTILE(3) OVER (PARTITION BY neighbourhood ORDER BY price) AS tier_id

    FROM {{ ref('stg_airbnb_listings') }}
    WHERE price > 0 
      AND price IS NOT NULL
)
SELECT 
    -- Pulls every single original column from stg_airbnb_listings plus log_price and tier_id
    base_tiering.*,
    
    -- Price tier labels -> for Streamlit and Python
    CASE tier_id
        WHEN 1 THEN 'Budget'
        WHEN 2 THEN 'Mid-Range'
        WHEN 3 THEN 'Luxury'
    END AS price_tier

FROM base_tiering