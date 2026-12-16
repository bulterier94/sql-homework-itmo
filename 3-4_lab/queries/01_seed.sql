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

COMMIT;
