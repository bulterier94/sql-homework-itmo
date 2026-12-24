-- Только учебные данные P5. Запускать до опытов, вне транзакций A и B.
BEGIN;
INSERT INTO app_user(email,full_name) VALUES ('p5@example.test','Тест конкуренции')
ON CONFLICT (lower(email)) DO NOTHING;
INSERT INTO room(room_code,room_name,capacity)
VALUES ('P5-A','Переговорная А',10), ('P5-B','Переговорная Б',20)
ON CONFLICT (room_code) DO UPDATE SET capacity=excluded.capacity;
INSERT INTO room_price(room_id,hourly_rate,valid_from)
SELECT room_id,900,'2030-01-01 00:00+00' FROM room r
WHERE room_code='P5-A' AND NOT EXISTS (SELECT FROM room_price WHERE room_id=r.room_id);
UPDATE booking SET status='cancelled'
WHERE booking_code LIKE 'P5-%' AND status IN ('pending','confirmed')
  AND room_id=(SELECT room_id FROM room WHERE room_code='P5-A')
  AND user_id=(SELECT user_id FROM app_user WHERE lower(email)='p5@example.test');

-- Метод 1. В READ COMMITTED проверка получает свежий снимок после ожидания.
CREATE OR REPLACE FUNCTION reserve_locked(p_code text, p_user bigint, p_room bigint,
                                         p_start timestamptz, p_end timestamptz)
RETURNS bigint LANGUAGE plpgsql VOLATILE AS $$
DECLARE result bigint;
BEGIN
    PERFORM 1 FROM room WHERE room_id=p_room FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Помещение не найдено'; END IF;
    IF EXISTS (
        SELECT FROM booking
        WHERE room_id=p_room AND status IN ('pending','confirmed')
          AND tstzrange(start_at,end_at,'[)') && tstzrange(p_start,p_end,'[)')
    ) THEN
        RETURN NULL;
    END IF;
    INSERT INTO booking(booking_code,user_id,room_id,start_at,end_at)
    VALUES(p_code,p_user,p_room,p_start,p_end) RETURNING booking_id INTO result;
    RETURN result;
END $$;
COMMIT;
