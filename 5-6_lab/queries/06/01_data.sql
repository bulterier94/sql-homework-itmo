\set ON_ERROR_STOP on
SET TIME ZONE 'UTC';
BEGIN;
INSERT INTO app_user(email, full_name) VALUES ('p6@example.test','Тест индексов')
ON CONFLICT (lower(email)) DO NOTHING;

INSERT INTO room(room_code,room_name,capacity)
SELECT 'P6-' || n, 'Кабинет ' || n, 8 FROM generate_series(1,100) AS s(n)
ON CONFLICT (room_code) DO NOTHING;

INSERT INTO room_price(room_id,hourly_rate,valid_from)
SELECT r.room_id, 500 + 10*n, '2031-01-01 00:00+00'
FROM generate_series(1,100) AS s(n)
JOIN room r ON r.room_code = 'P6-' || n
WHERE NOT EXISTS (SELECT FROM room_price p WHERE p.room_id=r.room_id);

-- За 365 дней равномерно распределяем начала. Каждая сотая бронь в одной комнате.
WITH slots AS (
    SELECT i, 'P6-B-' || i AS code, 1 + i%100 AS n,
           timestamptz '2031-01-01 00:00+00' + (i * 262.8) * interval '1 second' AS t,
           (i/100 + i)%20 AS k
    FROM generate_series(0,119999) AS s(i)
)
INSERT INTO booking(booking_code,user_id,room_id,start_at,end_at,status)
SELECT s.code,u.user_id,r.room_id,s.t,s.t+interval '1 hour',
       CASE WHEN k=0 THEN 'cancelled' WHEN k<4 THEN 'pending'
            WHEN k<10 THEN 'confirmed' ELSE 'completed' END
FROM slots s JOIN room r ON r.room_code='P6-' || s.n
JOIN app_user u ON lower(u.email)='p6@example.test'
WHERE NOT EXISTS (SELECT FROM booking b WHERE b.booking_code=s.code)
ORDER BY i;

DO $$
BEGIN
    IF (SELECT count(*) FROM booking WHERE booking_code LIKE 'P6-B-%') <> 120000 THEN
        RAISE EXCEPTION 'Ожидалось 120000 бронирований P6';
    END IF;
END $$;
COMMIT;
-- Обновляем статистику и карту видимости для Index Only Scan.
VACUUM (ANALYZE) booking;
ANALYZE room;
SELECT status,count(*),min(start_at),max(start_at) FROM booking
WHERE booking_code LIKE 'P6-B-%' GROUP BY status ORDER BY status;
