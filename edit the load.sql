--inserting new rows into superstore_edited table
insert into superstore_edited 
values 
(10000, 'US-2025-999999', '1/1/2025', '1/5/2025', 'Standard Class', 'AA-10001', 'Alice Ardent', 'Consumer', 'United States', 'New York City', 'New York', '10001', 'East', 'OFF-SU-10009999', 'Office Supplies', 'Supplies', 'New Product ABC', 150.00, 5, 0.1, 15.00),
(10001, 'US-2025-999999', '1/1/2025', '1/5/2025', 'Standard Class', 'AA-10001', 'Alice Ardent', 'Consumer', 'United States', 'New York City', 'New York', '10001', 'East', 'FUR-FU-10008888', 'Furniture', 'Furnishings', 'New Chair XYZ', 450.75, 2, 0, 90.15);

--new data inserted successfully

--inserting the exact duplicates from the table
insert into superstore_edited
values
(21, 'CA-2014-143336', '8/27/2014', '9/1/2014', 'Second Class', 'ZD-21925', 'Zuschuss Donatelli', 'Consumer', 'United States', 'San Francisco', 'California', '94109', 'West', 'OFF-BI-10002215', 'Office Supplies', 'Binders', 'Wilson Jones Hanging View Binder, White, 1"', 22.72, 4, 0.2 ,7.384),
(200, 'US-2017-124303', '7/6/2017', '7/13/2017', 'Standard Class', 'FH-14365', 'Fred Hopkins', 'Corporate', 'United States', 'Philadelphia', 'Pennsylvania', '19120', 'East', 'OFF-PA-10002749', 'Office Supplies', 'Paper', 'Wirebound Message Books, 5-1/2 x 4 Forms, 2 or 4 Forms per Page', 16.056, 3, 0.2, 5.8203);
----------------------------------------------------------
--first duplicate checked and not found!
--second duplicate checked and not found!

--creating scd1 trigger
insert into superstore_edited
values (7, 'CA-2014-115812', '6/9/2014', '6/14/2014', 'Standard Class',	'BH-11710', 'Brosina Hoffman', 'Consumer', 'United States', 'Los Angeles', 'California', '90032', 'West', 'OFF-AR-10002833', 'Office Supplies', 'Art', 'Newell 322 PRO',7.28, 4, 0, 1.9656);

---the name of the product got updated!!

--creating scd2 trigger
insert into superstore_edited 
values (70, 'CA-2016-119823', '6/4/2016', '6/6/2016', 'First Class', 'KD-16270', 'Karen Daniels', 'Consumer', 'United States', 'Summerfield', 'Virginia', '22153', 'South', 'OFF-PA-10000482', 'Office Supplies', 'Paper', 'Snap-A-Way Black Print Carbonless Ruled Speed Letter, Triplicate', 75.88, 2, 0, 35.6636);

--two rows exist, but the start_date, end_date, is_current are not updated((