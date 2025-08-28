--STAGE--

--creating a table with initial data 
create table if not exists superstore_edited (
"Row ID" INT,
"Order ID" VARCHAR(50),
"Order Date" VARCHAR(50),
"Ship Date" VARCHAR(50),
"Ship Mode" VARCHAR(50),
"Customer ID" VARCHAR(50),
"Customer Name" VARCHAR(50),
"Segment" VARCHAR(50),
"Country" VARCHAR(50),
"City" VARCHAR(50),
"State" VARCHAR(50),
"Postal Code" INT,
"Region" VARCHAR(50),
"Product ID" VARCHAR(50),
"Category" VARCHAR(50),
"Sub-Category" VARCHAR(50),
"Product Name" VARCHAR(128),
"Sales" REAL,
"Quantity" INT,
"Discount" NUMERIC,
"Profit" REAL
);

--importing the data using Import Data Wizard

--CORE--

--building a normalized structure

-- This is a snowflake dimension for product categories.
CREATE TABLE IF NOT EXISTS prod_category_dim (
    CATEGORY_ID              INTEGER PRIMARY KEY,
    CATEGORY_NAME       VARCHAR(50),
    SUB_CATEGORY_NAME   VARCHAR(50)
);

-- This table references the prod_category_dim table, creating a snowflake.
CREATE TABLE IF NOT EXISTS prod_dim (
    PRODUCT_ID          VARCHAR(20) PRIMARY KEY,
    PRODUCT_NAME        VARCHAR(200),
    CATEGORY_ID              INTEGER REFERENCES prod_category_dim (CATEGORY_ID)
);

-- This is a snowflake dimension for customer segments.
CREATE TABLE IF NOT EXISTS cust_segment_dim (
    SEGMENT_ID          INTEGER PRIMARY KEY,
    SEGMENT_NAME        VARCHAR(50)
);

-- This table references the cust_segment_dim table.
CREATE TABLE IF NOT EXISTS cust_dim (
    CUSTOMER_ID         VARCHAR(20) PRIMARY KEY,
    CUSTOMER_NAME       VARCHAR(100),
    SEGMENT_ID          INTEGER REFERENCES cust_segment_dim (SEGMENT_ID)
);

-- This dimension contains the shipping method attributes.
CREATE TABLE IF NOT EXISTS ship_mode_dim (
    SHIP_MODE_ID        INTEGER PRIMARY KEY,
    SHIP_MODE_NAME      VARCHAR(50)
);

-- A standard dimension table for location attributes.
CREATE TABLE IF NOT EXISTS geography_dim (
    LOCATION_ID         INTEGER PRIMARY KEY,
    COUNTRY             VARCHAR(50),
    STATE               VARCHAR(50),
    CITY                VARCHAR(50),
    POSTAL_CODE         VARCHAR(10),
    REGION              VARCHAR(50),
    start_date          DATE,
    end_date            DATE,
    is_current          BOOLEAN
);

-- The single dimension table used for multiple date roles.
CREATE TABLE IF NOT EXISTS date_dim (
    FULL_DATE           DATE primary KEY,
    YEAR                INTEGER,
    MONTH               INTEGER,
    DAY_OF_WEEK         VARCHAR(10)
);

-- This central fact table contains measures and all foreign keys.
-- We've added "Row ID" as the primary key to prevent duplicate rows.
CREATE TABLE IF NOT EXISTS orders_fact (
    "Row ID"            INT PRIMARY KEY,
    ORDER_ID          VARCHAR(20),
    CUSTOMER_ID       VARCHAR(20) REFERENCES cust_dim(CUSTOMER_ID),
    PRODUCT_ID          VARCHAR(20) REFERENCES prod_dim(PRODUCT_ID),
    LOCATION_ID         INTEGER REFERENCES geography_dim(LOCATION_ID),
    SHIP_MODE_ID        INTEGER REFERENCES ship_mode_dim(SHIP_MODE_ID),    
    ORDER_DATE_KEY      DATE REFERENCES date_dim(FULL_DATE),
    SHIP_DATE_KEY       DATE REFERENCES date_dim(FULL_DATE),    
    SALES             DECIMAL(10, 2),
    QUANTITY          INTEGER,
    DISCOUNT          DECIMAL(5, 2),
    PROFIT            DECIMAL(10, 2)
);

-- TRANSFORMATIONS --

-- STEP 1: LOAD DIMENSION TABLES

-- 1a. Load cust_segment_dim
-- This is a simple insert of new, unique segment names.
INSERT INTO cust_segment_dim (SEGMENT_ID, SEGMENT_NAME)
SELECT
    ROW_NUMBER() OVER (ORDER BY "Segment") + (SELECT COALESCE(MAX(SEGMENT_ID), 0) FROM cust_segment_dim) AS SEGMENT_ID,
    "Segment" AS SEGMENT_NAME
FROM (
    -- Select only new, unique segment names that are not already in the dimension table.
    SELECT DISTINCT "Segment"
    FROM superstore_edited
    WHERE "Segment" NOT IN (SELECT SEGMENT_NAME FROM cust_segment_dim)
) AS new_segments;


-- 1b. Load ship_mode_dim
-- Similar to segments, ship modes are static, so we do a simple insert.
INSERT INTO ship_mode_dim (SHIP_MODE_ID, SHIP_MODE_NAME)
SELECT
    ROW_NUMBER() OVER (ORDER BY "Ship Mode") + (SELECT COALESCE(MAX(SHIP_MODE_ID), 0) FROM ship_mode_dim) AS SHIP_MODE_ID,
    "Ship Mode" AS SHIP_MODE_NAME
FROM (
    SELECT DISTINCT "Ship Mode"
    FROM superstore_edited
    WHERE "Ship Mode" NOT IN (SELECT SHIP_MODE_NAME FROM ship_mode_dim)
) AS new_ship_modes;


-- 1c. Load geography_dim (SCD Type 2 Change for City)
-- First, update existing records that have a changed 'City'.
-- We find old records that are now outdated and set their 'is_current' flag to FALSE
-- and populate the 'end_date' to indicate their expiration.

BEGIN;

-- Step 1: Update the old records that have a change in 'City'.
UPDATE geography_dim AS dim
SET
    end_date = CURRENT_DATE,
    is_current = FALSE
WHERE EXISTS (
    SELECT 1
    FROM superstore_edited AS init
    WHERE
        dim.COUNTRY = init."Country" AND
        dim.STATE = init."State" AND
        dim.POSTAL_CODE = CAST(init."Postal Code" AS VARCHAR) AND
        dim.REGION = init."Region" AND
        dim.CITY != init."City"
)
AND dim.is_current = TRUE;

-- Step 2: Insert new records (for new locations or for changed cities).
INSERT INTO geography_dim (LOCATION_ID, COUNTRY, STATE, CITY, POSTAL_CODE, REGION, start_date, end_date, is_current)
SELECT
    ROW_NUMBER() OVER (ORDER BY "Postal Code") + (SELECT COALESCE(MAX(LOCATION_ID), 0) FROM geography_dim) AS LOCATION_ID,
    "Country",
    "State",
    "City",
    CAST("Postal Code" AS VARCHAR) AS "Postal Code",
    "Region",
    CURRENT_DATE AS start_date,
    '9999-12-31'::date AS end_date,
    TRUE AS is_current
FROM (
    SELECT DISTINCT "Country", "State", "City", "Postal Code", "Region"
    FROM superstore_edited AS init
    WHERE NOT EXISTS (
        SELECT 1
        FROM geography_dim AS dim
        WHERE
            dim.COUNTRY = init."Country" AND
            dim.STATE = init."State" AND
            dim.CITY = init."City" AND
            dim.POSTAL_CODE = CAST(init."Postal Code" AS VARCHAR) AND
            dim.REGION = init."Region" AND
            dim.is_current = TRUE
    )
) AS new_locations;

COMMIT;

-- 1d. Load date_dim
INSERT INTO date_dim (FULL_DATE, YEAR, MONTH, DAY_OF_WEEK)
SELECT
    dt,
    EXTRACT(YEAR FROM dt) AS YEAR,
    EXTRACT(MONTH FROM dt) AS MONTH,
    EXTRACT(DOW FROM dt) AS DAY_OF_WEEK -- Day of Week (e.g., Sunday=0)
FROM (
    -- Union all unique dates from both date columns.
    SELECT DISTINCT CAST("Order Date" AS DATE) AS dt FROM superstore_edited
    UNION
    SELECT DISTINCT CAST("Ship Date" AS DATE) AS dt FROM superstore_edited
) AS new_dates
WHERE dt NOT IN (SELECT FULL_DATE FROM date_dim);


-- 1e. Load prod_category_dim (SCD Type 2 Example)
-- This logic remains an SCD2 example, tracking historical changes to a product's
-- category or sub-category.
INSERT INTO prod_category_dim (CATEGORY_ID, CATEGORY_NAME, SUB_CATEGORY_NAME)
SELECT
    ROW_NUMBER() OVER (ORDER BY "Category", "Sub-Category") + (SELECT COALESCE(MAX(CATEGORY_ID), 0) FROM prod_category_dim) AS CATEGORY_ID,
    "Category",
    "Sub-Category"
FROM (
    SELECT DISTINCT "Category", "Sub-Category"
    FROM superstore_edited AS init
    WHERE NOT EXISTS (
        SELECT 1
        FROM prod_category_dim AS dim
        WHERE
            dim.CATEGORY_NAME = init."Category" AND
            dim.SUB_CATEGORY_NAME = init."Sub-Category"
    )
) AS new_prod_categories;

-- 1f. Load cust_dim (SCD Type 1 for Customer Name)
-- First, insert new customers.
INSERT INTO cust_dim (CUSTOMER_ID, CUSTOMER_NAME, SEGMENT_ID)
SELECT
    init."Customer ID",
    MAX(init."Customer Name") AS CUSTOMER_NAME, 
    MAX(seg.SEGMENT_ID) AS SEGMENT_ID
FROM
    superstore_edited AS init
JOIN
    cust_segment_dim AS seg ON init."Segment" = seg.SEGMENT_NAME
WHERE
    init."Customer ID" NOT IN (SELECT CUSTOMER_ID FROM cust_dim)
GROUP BY
    init."Customer ID";

-- Second, handle updates for existing customers (SCD1).
UPDATE cust_dim
SET
    CUSTOMER_NAME = src.customer_name,
    SEGMENT_ID = src.segment_id
FROM (
    SELECT
        "Customer ID" AS customer_id,
        MAX("Customer Name") AS customer_name, 
        MAX(seg.SEGMENT_ID) AS segment_id
    FROM
        superstore_edited AS init
    JOIN
        cust_segment_dim AS seg ON init."Segment" = seg.SEGMENT_NAME
    GROUP BY
        "Customer ID"
) AS src
WHERE
    cust_dim.CUSTOMER_ID = src.customer_id AND
    (
        cust_dim.CUSTOMER_NAME != src.customer_name OR
        cust_dim.SEGMENT_ID != src.segment_id
    );

-- 1g. Load prod_dim (SCD Type 1 Example)
-- First, insert new products.
INSERT INTO prod_dim (PRODUCT_ID, PRODUCT_NAME, CATEGORY_ID)
SELECT
    init."Product ID",
    MAX(init."Product Name") AS PRODUCT_NAME, 
    MAX(cat.CATEGORY_ID) AS CATEGORY_ID       
FROM
    superstore_edited AS init
JOIN
    prod_category_dim AS cat ON init."Category" = cat.CATEGORY_NAME
    AND init."Sub-Category" = cat.SUB_CATEGORY_NAME
WHERE
    init."Product ID" NOT IN (SELECT PRODUCT_ID FROM prod_dim)
GROUP BY
    init."Product ID";

-- Second, update existing products with a new name.
UPDATE prod_dim
SET
    PRODUCT_NAME = src.product_name
FROM (
    SELECT
        "Product ID" AS product_id,
        MAX("Product Name") AS product_name
    FROM
        superstore_edited
    GROUP BY
        "Product ID"
) AS src
WHERE
    prod_dim.PRODUCT_ID = src.product_id AND
    prod_dim.PRODUCT_NAME != src.product_name;

-- STEP 2: LOAD FACT TABLE
-- The fact table is loaded by joining the initial data with all the
-- dimension tables to get the correct foreign keys. We now use "Row ID"
-- to ensure we don't load the same transaction multiple times.
INSERT INTO orders_fact (
    "Row ID", ORDER_ID, CUSTOMER_ID, PRODUCT_ID, LOCATION_ID, SHIP_MODE_ID,
    ORDER_DATE_KEY, SHIP_DATE_KEY, SALES, QUANTITY, DISCOUNT, PROFIT
)
SELECT
    init."Row ID",
    MAX(init."Order ID") as "Order ID",
    MAX(init."Customer ID") as "Customer ID",
    MAX(init."Product ID") as "Product ID",
    MAX(geo.LOCATION_ID) as LOCATION_ID,
    MAX(ship.SHIP_MODE_ID) as SHIP_MODE_ID,
    MAX(CAST(init."Order Date" AS DATE)) as ORDER_DATE_KEY,
    MAX(CAST(init."Ship Date" AS DATE)) as SHIP_DATE_KEY,
    MAX(init."Sales") as SALES,
    MAX(init."Quantity") as QUANTITY,
    MAX(init."Discount") as DISCOUNT,
    MAX(init."Profit") as PROFIT
FROM
    superstore_edited AS init
JOIN
    cust_dim AS cust ON init."Customer ID" = cust.CUSTOMER_ID
JOIN
    prod_dim AS prod ON init."Product ID" = prod.PRODUCT_ID
JOIN
    geography_dim AS geo ON
        init."Country" = geo.COUNTRY AND
        init."State" = geo.STATE AND
        init."City" = geo.CITY AND
        CAST(init."Postal Code" AS VARCHAR) = geo.POSTAL_CODE AND
        init."Region" = geo.REGION
JOIN
    ship_mode_dim AS ship ON init."Ship Mode" = ship.SHIP_MODE_NAME
WHERE NOT EXISTS (
    SELECT 1 FROM orders_fact AS f WHERE f."Row ID" = init."Row ID"
)
GROUP BY init."Row ID";


---scd2 check
SELECT
    LOCATION_ID,
    COUNTRY,
    STATE,
    CITY,
    POSTAL_CODE,
    REGION,
    start_date,
    end_date,
    is_current
FROM
    geography_dim
WHERE
    -- Use the unique location attributes to identify all versions of a record.
    COUNTRY = 'United States' AND
    STATE = 'Virginia' AND
    POSTAL_CODE = '22153' AND
    REGION = 'South'
ORDER BY
    start_date DESC;
---------------------


-- IMPORTANT: After loading, a final step is to clean up the staging table
-- to prepare for the next data load.
--DELETE FROM superstore_init;

--MART--

--creating a star schema
CREATE TABLE IF NOT EXISTS s_prod_dim (
    PRODUCT_ID          VARCHAR(20) PRIMARY KEY,
    PRODUCT_NAME        VARCHAR(200),
    CATEGORY_NAME       VARCHAR(50),
    SUB_CATEGORY_NAME   VARCHAR(50)
);
---------------
CREATE TABLE IF NOT EXISTS s_geography_dim (
    LOCATION_ID         INTEGER PRIMARY KEY,
    COUNTRY             VARCHAR(50),
    STATE               VARCHAR(50),
    CITY                VARCHAR(50),
    POSTAL_CODE         VARCHAR(10),
    REGION              VARCHAR(50)
);
-----------
CREATE TABLE IF NOT EXISTS s_ship_mode_dim (
    SHIP_MODE_ID        INTEGER PRIMARY KEY,
    SHIP_MODE_NAME      VARCHAR(50)
);
------------
CREATE TABLE IF NOT EXISTS s_date_dim (
    FULL_DATE           DATE primary KEY,
    YEAR                INTEGER,
    MONTH               INTEGER,
    DAY_OF_WEEK         VARCHAR(10)
);
---------
CREATE TABLE IF NOT EXISTS s_cust_dim (
    CUSTOMER_ID         VARCHAR(20) PRIMARY KEY,
    CUSTOMER_NAME       VARCHAR(100),
    SEGMENT_NAME        VARCHAR(50)
);
------
CREATE TABLE IF NOT EXISTS s_orders_fact (
    ORDER_ID          VARCHAR(20),
    CUSTOMER_ID       VARCHAR(20) REFERENCES s_cust_dim(CUSTOMER_ID),
    PRODUCT_ID          VARCHAR(20) REFERENCES s_prod_dim(PRODUCT_ID),
    LOCATION_ID         INTEGER REFERENCES s_geography_dim(LOCATION_ID),
    SHIP_MODE_ID        INTEGER REFERENCES s_ship_mode_dim(SHIP_MODE_ID),    
    ORDER_DATE_KEY      DATE REFERENCES s_date_dim(FULL_DATE),
    SHIP_DATE_KEY       DATE REFERENCES s_date_dim(FULL_DATE),    
    SALES             DECIMAL(10, 2),
    QUANTITY          INTEGER,
    DISCOUNT          DECIMAL(5, 2),
    PROFIT            DECIMAL(10, 2)
);
---------
-- MART LAYER POPULATION --
-- STEP 1: ALTER MART TABLES
-- Add the necessary columns to the s_geography_dim table
-- to support the historical tracking from the core layer's SCD Type 2 logic.
ALTER TABLE s_geography_dim
ADD COLUMN start_date DATE,
ADD COLUMN end_date DATE,
ADD COLUMN is_current BOOLEAN;

-- STEP 2: LOAD DIMENSION TABLES
-- Load the denormalized s_prod_dim from the core prod_dim and prod_category_dim tables.
-- This creates a single dimension table for all product-related attributes.
INSERT INTO s_prod_dim (PRODUCT_ID, PRODUCT_NAME, CATEGORY_NAME, SUB_CATEGORY_NAME)
SELECT
    p.PRODUCT_ID,
    p.PRODUCT_NAME,
    c.CATEGORY_NAME,
    c.SUB_CATEGORY_NAME
FROM
    prod_dim AS p
JOIN
    prod_category_dim AS c ON p.CATEGORY_ID = c.CATEGORY_ID
WHERE NOT EXISTS (
    SELECT 1 FROM s_prod_dim AS spd WHERE spd.PRODUCT_ID = p.PRODUCT_ID
);

-- Load the s_geography_dim with ALL records from the core geography_dim table.
-- This is a key step to preserve the full history of a customer's location,
-- as requested, since the core layer is using SCD Type 2.
INSERT INTO s_geography_dim (LOCATION_ID, COUNTRY, STATE, CITY, POSTAL_CODE, REGION, start_date, end_date, is_current)
SELECT
    LOCATION_ID,
    COUNTRY,
    STATE,
    CITY,
    POSTAL_CODE,
    REGION,
    start_date,
    end_date,
    is_current
FROM
    geography_dim;

-- Load the s_ship_mode_dim from the core ship_mode_dim.
-- This is a straightforward copy as the dimensions are identical.
INSERT INTO s_ship_mode_dim (SHIP_MODE_ID, SHIP_MODE_NAME)
SELECT * FROM ship_mode_dim;

-- Load the s_date_dim from the core date_dim.
-- This is a simple copy of the role-playing dimension.
INSERT INTO s_date_dim (FULL_DATE, YEAR, MONTH, DAY_OF_WEEK)
SELECT * FROM date_dim;

-- Load the denormalized s_cust_dim from the core cust_dim and cust_segment_dim tables.
-- This brings the segment name directly into the customer dimension for easier querying.
INSERT INTO s_cust_dim (CUSTOMER_ID, CUSTOMER_NAME, SEGMENT_NAME)
SELECT
    c.CUSTOMER_ID,
    c.CUSTOMER_NAME,
    s.SEGMENT_NAME
FROM
    cust_dim AS c
JOIN
    cust_segment_dim AS s ON c.SEGMENT_ID = s.SEGMENT_ID
WHERE NOT EXISTS (
    SELECT 1 FROM s_cust_dim AS scd WHERE scd.CUSTOMER_ID = c.CUSTOMER_ID
);

-- STEP 3: LOAD FACT TABLE
-- Load the s_orders_fact from the core orders_fact.
-- The foreign keys will correctly link to the denormalized dimensions in the mart layer.
INSERT INTO s_orders_fact (
    ORDER_ID, CUSTOMER_ID, PRODUCT_ID, LOCATION_ID, SHIP_MODE_ID,
    ORDER_DATE_KEY, SHIP_DATE_KEY, SALES, QUANTITY, DISCOUNT, PROFIT
)
SELECT
    ORDER_ID,
    CUSTOMER_ID,
    PRODUCT_ID,
    LOCATION_ID,
    SHIP_MODE_ID,
    ORDER_DATE_KEY,
    SHIP_DATE_KEY,
    SALES,
    QUANTITY,
    DISCOUNT,
    PROFIT
FROM
    orders_fact
WHERE NOT EXISTS (
    SELECT 1 FROM s_orders_fact AS sof WHERE sof.ORDER_ID = orders_fact.ORDER_ID
);
