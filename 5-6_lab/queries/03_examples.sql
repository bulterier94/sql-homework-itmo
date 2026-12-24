-- Run after 01_seed.sql. These are read-only examples.

-- 1. Current/open tariff for every bookable room.
SELECT
    r.room_code,
    r.room_name,
    rp.hourly_rate,
    rp.currency,
    rp.valid_from
FROM room AS r
JOIN room_price AS rp ON rp.room_id = r.room_id
WHERE r.space_type = 'room'
  AND rp.valid_to IS NULL
ORDER BY r.room_code;

-- 2. Full tariff history for one room.
SELECT
    r.room_code,
    rp.hourly_rate,
    rp.currency,
    rp.valid_from,
    rp.valid_to
FROM room_price AS rp
JOIN room AS r ON r.room_id = rp.room_id
WHERE r.room_code = 'MEET-101'
ORDER BY rp.valid_from;

-- 3. Rooms and their amenities.
SELECT
    r.room_code,
    r.room_name,
    array_agg(a.amenity_name ORDER BY a.amenity_name) AS amenities
FROM room AS r
LEFT JOIN room_amenity AS ra ON ra.room_id = r.room_id
LEFT JOIN amenity AS a ON a.amenity_id = ra.amenity_id
WHERE r.space_type = 'room'
GROUP BY r.room_id, r.room_code, r.room_name
ORDER BY r.room_code;

-- 4. Booking cost. The stored snapshot is used, not today's room tariff.
SELECT
    b.booking_code,
    u.full_name,
    r.room_name,
    b.start_at,
    b.end_at,
    b.hourly_rate_at_booking,
    b.currency_at_booking,
    round((extract(epoch FROM (b.end_at - b.start_at)) / 3600.0)::numeric
          * b.hourly_rate_at_booking, 2) AS total_cost,
    b.status
FROM booking AS b
JOIN app_user AS u ON u.user_id = b.user_id
JOIN room AS r ON r.room_id = b.room_id
ORDER BY b.start_at DESC;

-- 5. Audit history for one booking.
SELECT event_type, event_time, actor_user_id, details
FROM booking_event
WHERE booking_id = (
    SELECT booking_id FROM booking WHERE booking_code = 'DEMO-BOOKING-1'
)
ORDER BY event_time, event_id;
