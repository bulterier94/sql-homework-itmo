-- Small development dataset. Safe to run more than once.
BEGIN;

INSERT INTO app_user (email, full_name)
VALUES
    ('alex@example.test', 'Alex Morgan'),
    ('irina@example.test', 'Irina Petrova')
ON CONFLICT DO NOTHING;

INSERT INTO room (room_code, room_name, space_type, capacity)
VALUES ('AREA-A', 'Zone A', 'area', NULL)
ON CONFLICT (room_code) DO NOTHING;

INSERT INTO room (room_code, room_name, space_type, capacity, parent_room_id)
SELECT 'MEET-101', 'Meeting room 101', 'room', 8, r.room_id
FROM room AS r
WHERE r.room_code = 'AREA-A'
  AND NOT EXISTS (SELECT 1 FROM room WHERE room_code = 'MEET-101');

INSERT INTO room (room_code, room_name, space_type, capacity, parent_room_id)
SELECT 'FOCUS-102', 'Focus room 102', 'room', 4, r.room_id
FROM room AS r
WHERE r.room_code = 'AREA-A'
  AND NOT EXISTS (SELECT 1 FROM room WHERE room_code = 'FOCUS-102');

INSERT INTO amenity (amenity_code, amenity_name)
VALUES
    ('WHITEBOARD', 'Whiteboard'),
    ('PROJECTOR', 'Projector'),
    ('VIDEO', 'Video conference equipment'),
    ('COFFEE', 'Coffee machine')
ON CONFLICT DO NOTHING;

INSERT INTO room_amenity (room_id, amenity_id)
SELECT r.room_id, a.amenity_id
FROM room AS r
CROSS JOIN amenity AS a
WHERE r.room_code = 'MEET-101'
  AND a.amenity_code IN ('WHITEBOARD', 'PROJECTOR', 'VIDEO')
ON CONFLICT DO NOTHING;

INSERT INTO room_amenity (room_id, amenity_id)
SELECT r.room_id, a.amenity_id
FROM room AS r
CROSS JOIN amenity AS a
WHERE r.room_code = 'FOCUS-102'
  AND a.amenity_code IN ('COFFEE')
ON CONFLICT DO NOTHING;

INSERT INTO user_phone (user_id, phone_number, phone_label)
SELECT u.user_id, '+358401234567', 'mobile'
FROM app_user AS u
WHERE lower(u.email) = lower('alex@example.test')
ON CONFLICT DO NOTHING;

-- Default tariffs are open-ended. Later changes should use change_room_price().
INSERT INTO room_price (room_id, hourly_rate, currency, valid_from)
SELECT r.room_id, v.hourly_rate, 'RUB', TIMESTAMPTZ '2026-01-01 00:00:00+03'
FROM (VALUES ('MEET-101', 1200.00::numeric), ('FOCUS-102', 700.00::numeric)) AS v(room_code, hourly_rate)
JOIN room AS r ON r.room_code = v.room_code
WHERE NOT EXISTS (
    SELECT 1 FROM room_price AS rp
    WHERE rp.room_id = r.room_id AND rp.valid_to IS NULL
);

-- One persistent example booking demonstrates price snapshots and the audit trigger.
-- The date is intentionally in the past so it does not occupy a future timeslot.
INSERT INTO booking (booking_code, user_id, room_id, start_at, end_at, status, notes)
SELECT
    'DEMO-BOOKING-1',
    u.user_id,
    r.room_id,
    TIMESTAMPTZ '2026-11-30 10:00:00+03',
    TIMESTAMPTZ '2026-11-30 11:00:00+03',
    'pending',
    'Seed example for price snapshot and booking event history'
FROM app_user AS u
JOIN room AS r ON r.room_code = 'MEET-101'
WHERE lower(u.email) = lower('alex@example.test')
  AND NOT EXISTS (
      SELECT 1 FROM booking WHERE booking_code = 'DEMO-BOOKING-1'
  );

-- Confirm the example booking once; rerunning the seed does not add another event.
UPDATE booking AS b
SET status = 'confirmed',
    changed_by_user_id = u.user_id
FROM app_user AS u
WHERE b.booking_code = 'DEMO-BOOKING-1'
  AND lower(u.email) = lower('alex@example.test')
  AND b.status = 'pending';

COMMIT;
