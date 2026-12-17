USE credit_risk;
INSERT INTO dim_date (month_key, month_name, year_num, month_num, month_seq) VALUES
(200504, 'Apr', 2005, 4, 1),
(200505, 'May', 2005, 5, 2),
(200506, 'Jun', 2005, 6, 3),
(200507, 'Jul', 2005, 7, 4),
(200508, 'Aug', 2005, 8, 5),
(200509, 'Sep', 2005, 9, 6);
INSERT INTO dim_repayment_status (status_key, status_label, months_delayed, is_delayed) VALUES
(-2, 'No consumption', 0, 0),
(-1, 'Paid in full', 0, 0),
(0, 'Revolving (minimum payment)', 0, 0),
(1, '1 month late', 1, 1),
(2, '2 months late', 2, 1),
(3, '3 months late', 3, 1),
(4, '4 months late', 4, 1),
(5, '5 months late', 5, 1),
(6, '6 months late', 6, 1),
(7, '7 months late', 7, 1),
(8, '8 months late', 8, 1);
