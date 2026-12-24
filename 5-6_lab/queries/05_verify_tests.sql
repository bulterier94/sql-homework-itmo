-- Read-only verification of the database state after 01_seed.sql and 02_constraints.sql.
-- Each check reports PASS when no invalid rows are found.
-- IMPORTANT: 02_constraints.sql runs inside a transaction and ends with ROLLBACK.
-- Therefore its TEST-* fixture rows are intentionally absent here; this script checks
-- the persisted database state and the constraints/triggers that protect it.

\echo ''
\echo 'V01. Case-insensitive duplicate user emails (expected: PASS, 0 violations)'
SELECT CASE WHEN count(*) = 0 THEN 'PASS' ELSE 'FAIL' END AS result,
       count(*) AS violations
FROM (
    SELECT lower(email)
    FROM app_user
    GROUP BY lower(email)
    HAVING count(*) > 1
) AS duplicates;

\echo ''
\echo 'V02. Missing or blank user names (expected: PASS, 0 violations)'
SELECT CASE WHEN count(*) = 0 THEN 'PASS' ELSE 'FAIL' END AS result,
       count(*) AS violations
FROM app_user
WHERE full_name IS NULL OR length(trim(full_name)) = 0;

\echo ''
\echo 'V03. Room hierarchy cycles (expected: PASS, 0 rows)'
WITH RECURSIVE hierarchy_walk(start_room_id, current_room_id, path, has_cycle) AS (
    SELECT room_id, parent_room_id, ARRAY[room_id]::BIGINT[], FALSE
    FROM room
    WHERE parent_room_id IS NOT NULL
    UNION ALL
    SELECT w.start_room_id,
           r.parent_room_id,
           w.path || r.room_id,
           r.room_id = ANY(w.path)
    FROM hierarchy_walk AS w
    JOIN room AS r ON r.room_id = w.current_room_id
    WHERE w.current_room_id IS NOT NULL AND NOT w.has_cycle
)
SELECT start_room_id, path AS cycle_path
FROM hierarchy_walk
WHERE has_cycle;

\echo ''
\echo 'V04. Duplicate room/amenity assignments (expected: PASS, 0 rows)'
SELECT room_id, amenity_id, count(*) AS occurrences
FROM room_amenity
GROUP BY room_id, amenity_id
HAVING count(*) > 1;

\echo ''
\echo 'V05. Invalid phone numbers (expected: PASS, 0 rows)'
SELECT user_id, phone_number
FROM user_phone
WHERE phone_number !~ '^\+[1-9][0-9]{7,14}$';

\echo ''
\echo 'V06. Invalid room capacities/type combinations (expected: PASS, 0 rows)'
SELECT room_id, room_code, space_type, capacity
FROM room
WHERE (space_type = 'area' AND capacity IS NOT NULL)
   OR (space_type = 'room' AND (capacity IS NULL OR capacity <= 0))
   OR space_type NOT IN ('area', 'room');

\echo ''
\echo 'V07. Overlapping tariff periods for the same room (expected: PASS, 0 rows)'
SELECT p1.room_id, p1.price_id AS first_price_id, p2.price_id AS second_price_id
FROM room_price AS p1
JOIN room_price AS p2
  ON p1.room_id = p2.room_id
 AND p1.price_id < p2.price_id
 AND tstzrange(p1.valid_from, COALESCE(p1.valid_to, 'infinity'::timestamptz), '[)')
     && tstzrange(p2.valid_from, COALESCE(p2.valid_to, 'infinity'::timestamptz), '[)');

\echo ''
\echo 'V08. Invalid booking statuses (expected: PASS, 0 rows)'
SELECT booking_id, booking_code, status
FROM booking
WHERE status NOT IN ('pending', 'confirmed', 'cancelled', 'completed');

\echo ''
\echo 'V09. Booking price snapshots differ from their referenced tariff (expected: PASS, 0 rows)'
SELECT b.booking_id, b.booking_code,
       b.hourly_rate_at_booking, p.hourly_rate,
       b.currency_at_booking, p.currency
FROM booking AS b
LEFT JOIN room_price AS p
  ON p.price_id = b.price_id
 AND p.room_id = b.room_id
WHERE p.price_id IS NULL
   OR b.hourly_rate_at_booking IS DISTINCT FROM p.hourly_rate
   OR b.currency_at_booking IS DISTINCT FROM p.currency;

\echo ''
\echo 'V10. Bookings without a creation event (expected: PASS, 0 rows)'
SELECT b.booking_id, b.booking_code
FROM booking AS b
LEFT JOIN booking_event AS e
  ON e.booking_id = b.booking_id
 AND e.event_type = 'created'
WHERE e.event_id IS NULL;

\echo ''
\echo 'V11. Bookings with a missing user (expected: PASS, 0 rows)'
SELECT b.booking_id, b.booking_code, b.user_id
FROM booking AS b
LEFT JOIN app_user AS u ON u.user_id = b.user_id
WHERE u.user_id IS NULL;

\echo ''
\echo 'V12. Invalid booking time intervals (expected: PASS, 0 rows)'
SELECT booking_id, booking_code, start_at, end_at
FROM booking
WHERE end_at <= start_at;

\echo ''
\echo 'V13. Booking interval is not fully covered by its referenced tariff (expected: PASS, 0 rows)'
SELECT b.booking_id, b.booking_code,
       b.start_at, b.end_at,
       p.valid_from, p.valid_to
FROM booking AS b
LEFT JOIN room_price AS p
  ON p.price_id = b.price_id
 AND p.room_id = b.room_id
WHERE p.price_id IS NULL
   OR p.valid_from > b.start_at
   OR (p.valid_to IS NOT NULL AND b.end_at > p.valid_to);

\echo ''
\echo 'V14. Overlapping active bookings for the same room (expected: PASS, 0 rows)'
SELECT b1.room_id,
       b1.booking_code AS first_booking,
       b2.booking_code AS second_booking
FROM booking AS b1
JOIN booking AS b2
  ON b1.room_id = b2.room_id
 AND b1.booking_id < b2.booking_id
 AND b1.status IN ('pending', 'confirmed')
 AND b2.status IN ('pending', 'confirmed')
 AND tstzrange(b1.start_at, b1.end_at, '[)')
     && tstzrange(b2.start_at, b2.end_at, '[)');

\echo ''
\echo 'V15. Current and historical tariffs (inspect the returned rows)'
SELECT r.room_code, p.price_id, p.hourly_rate, p.currency,
       p.valid_from, p.valid_to
FROM room_price AS p
JOIN room AS r ON r.room_id = p.room_id
ORDER BY r.room_code, p.valid_from;

\echo ''
\echo 'V16. Latest status-change event differs from current booking status (expected: PASS, 0 rows)'
WITH latest_status_event AS (
    SELECT DISTINCT ON (booking_id)
           booking_id,
           details ->> 'new_status' AS new_status
    FROM booking_event
    WHERE event_type = 'status_changed'
    ORDER BY booking_id, event_time DESC, event_id DESC
)
SELECT b.booking_id, b.booking_code, b.status AS current_status,
       e.new_status AS last_logged_status
FROM booking AS b
JOIN latest_status_event AS e ON e.booking_id = b.booking_id
WHERE e.new_status IS DISTINCT FROM b.status;

\echo ''
\echo 'V17. Audit events (inspect the returned rows)'
SELECT e.event_id, b.booking_code, e.event_type, e.event_time,
       e.actor_user_id, e.details
FROM booking_event AS e
JOIN booking AS b ON b.booking_id = e.booking_id
ORDER BY e.event_time, e.event_id;

\echo ''
\echo 'V18. Constraints and triggers installed by schema.sql (inspect the returned rows)'
SELECT 'constraint' AS object_type, conname AS object_name
FROM pg_constraint
WHERE conrelid IN (
    'app_user'::regclass, 'room'::regclass, 'room_amenity'::regclass,
    'user_phone'::regclass, 'room_price'::regclass,
    'booking'::regclass, 'booking_event'::regclass
)
UNION ALL
SELECT 'trigger', tgname
FROM pg_trigger
WHERE tgrelid IN (
    'room'::regclass, 'room_price'::regclass,
    'booking'::regclass
)
  AND NOT tgisinternal
ORDER BY object_type, object_name;
