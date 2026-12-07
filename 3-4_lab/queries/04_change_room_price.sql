-- Example of changing the price of MEET-101 from 1 January 2027.
-- Run once, after 01_seed.sql. The function closes the previous tariff and adds a new one atomically.
BEGIN;

SELECT change_room_price(
    (SELECT room_id FROM room WHERE room_code = 'MEET-101'),
    1500.00,
    TIMESTAMPTZ '2027-01-01 00:00:00+03',
    'RUB'
) AS created_price_id;

COMMIT;
