SELECT 
      id,
      price,
      neighbourhood,
      -- median price per quantile
      CASE NTILE(3) OVER (PARTITION BY neighbourhood ORDER BY price)
            WHEN 1 THEN "Budget"
            WHEN 2 THEN "Mid-Range"
            WHEN 3 THEN "Luxury"
      END AS price_tier
FROM stg_airbnb_listings
WHERE price > 0 AND price IS NOT NULL

