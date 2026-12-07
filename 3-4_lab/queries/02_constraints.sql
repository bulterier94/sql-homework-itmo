-- Integration tests for important constraints and triggers.
-- All test rows are rolled back; the database is not changed after this script.
BEGIN;

DO $$
DECLARE
    v_user_id       BIGINT;
    v_area_id       BIGINT;
    v_room_id       BIGINT;
    v_amenity_id    BIGINT;
    v_price_id      BIGINT;
    v_booking_id    BIGINT;
    v_second_rate   BIGINT;
    v_rate          NUMERIC(10,2);
    v_currency      VARCHAR(3);
    v_event_count   INTEGER;
BEGIN
    -- Positive path: user, parent area, bookable room, amenity and tariff.
    INSERT INTO app_user (email, full_name)
    VALUES ('constraints.user@example.test', 'Constraint Test User')
    RETURNING user_id INTO v_user_id;

    INSERT INTO room (room_code, room_name, space_type, capacity)
    VALUES ('TEST-AREA', 'Test area', 'area', NULL)
    RETURNING room_id INTO v_area_id;

    INSERT INTO room (room_code, room_name, space_type, capacity, parent_room_id)
    VALUES ('TEST-ROOM', 'Test meeting room', 'room', 6, v_area_id)
    RETURNING room_id INTO v_room_id;

    -- Negative test: updating the parent to a descendant must raise check_violation (23514).
    BEGIN
        UPDATE room SET parent_room_id = v_room_id WHERE room_id = v_area_id;
        RAISE EXCEPTION 'TEST FAILED: room hierarchy cycle was accepted';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'PASS: room hierarchy cycle rejected';
    END;

    INSERT INTO amenity (amenity_code, amenity_name)
    VALUES ('TEST-WIFI', 'Test Wi-Fi')
    RETURNING amenity_id INTO v_amenity_id;

    INSERT INTO room_amenity (room_id, amenity_id)
    VALUES (v_room_id, v_amenity_id);

    -- Negative test: duplicate (room_id, amenity_id) must raise unique_violation (23505).
    BEGIN
        INSERT INTO room_amenity (room_id, amenity_id)
        VALUES (v_room_id, v_amenity_id);
        RAISE EXCEPTION 'TEST FAILED: duplicate room_amenity pair was accepted';
    EXCEPTION WHEN unique_violation THEN
        RAISE NOTICE 'PASS: duplicate room/amenity pair rejected';
    END;

    INSERT INTO user_phone (user_id, phone_number, phone_label)
    VALUES (v_user_id, '+358401112233', 'mobile');

    -- Negative test: malformed phone must raise check_violation (23514).
    BEGIN
        INSERT INTO user_phone (user_id, phone_number)
        VALUES (v_user_id, 'not-a-phone');
        RAISE EXCEPTION 'TEST FAILED: invalid phone was accepted';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'PASS: invalid phone rejected';
    END;

    -- Negative test: duplicate email ignoring case must raise unique_violation (23505).
    BEGIN
        INSERT INTO app_user (email, full_name)
        VALUES ('CONSTRAINTS.USER@example.test', 'Duplicate Email');
        RAISE EXCEPTION 'TEST FAILED: duplicate email was accepted';
    EXCEPTION WHEN unique_violation THEN
        RAISE NOTICE 'PASS: duplicate email rejected';
    END;

    -- Negative test: missing full_name must raise not_null_violation (23502).
    BEGIN
        INSERT INTO app_user (email, full_name)
        VALUES ('null-name@example.test', NULL);
        RAISE EXCEPTION 'TEST FAILED: NULL user name was accepted';
    EXCEPTION WHEN not_null_violation THEN
        RAISE NOTICE 'PASS: NULL full_name rejected';
    END;

    -- Negative test: capacity zero for a physical room must raise check_violation (23514).
    BEGIN
        INSERT INTO room (room_code, room_name, space_type, capacity)
        VALUES ('TEST-BAD-CAP', 'Bad capacity', 'room', 0);
        RAISE EXCEPTION 'TEST FAILED: zero room capacity was accepted';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'PASS: non-positive room capacity rejected';
    END;

    INSERT INTO room_price (room_id, hourly_rate, currency, valid_from)
    VALUES (v_room_id, 500.00, 'RUB', TIMESTAMPTZ '2030-01-01 00:00:00+03')
    RETURNING price_id INTO v_price_id;

    -- Negative test: overlapping tariff ranges must raise exclusion_violation (23P01).
    BEGIN
        INSERT INTO room_price (room_id, hourly_rate, currency, valid_from, valid_to)
        VALUES (
            v_room_id, 550.00, 'RUB',
            TIMESTAMPTZ '2030-01-05 00:00:00+03',
            TIMESTAMPTZ '2030-01-20 00:00:00+03'
        );
        RAISE EXCEPTION 'TEST FAILED: overlapping tariff period was accepted';
    EXCEPTION WHEN exclusion_violation THEN
        RAISE NOTICE 'PASS: overlapping tariff period rejected';
    END;

    -- Negative test: unknown status must raise check_violation (23514).
    BEGIN
        INSERT INTO booking (booking_code, user_id, room_id, start_at, end_at, status)
        VALUES (
            'TEST-INVALID-STATUS', v_user_id, v_room_id,
            TIMESTAMPTZ '2030-01-10 08:00:00+03',
            TIMESTAMPTZ '2030-01-10 09:00:00+03',
            'unknown'
        );
        RAISE EXCEPTION 'TEST FAILED: unknown booking status was accepted';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'PASS: unknown booking status rejected';
    END;

    -- Price selection trigger snapshots the tariff and adds a creation event.
    INSERT INTO booking (booking_code, user_id, room_id, start_at, end_at)
    VALUES (
        'TEST-BOOKING-1', v_user_id, v_room_id,
        TIMESTAMPTZ '2030-01-10 10:00:00+03',
        TIMESTAMPTZ '2030-01-10 11:00:00+03'
    )
    RETURNING booking_id INTO v_booking_id;

    SELECT hourly_rate_at_booking, currency_at_booking
    INTO v_rate, v_currency
    FROM booking WHERE booking_id = v_booking_id;

    IF v_rate <> 500.00 OR v_currency <> 'RUB' THEN
        RAISE EXCEPTION 'TEST FAILED: booking price snapshot is incorrect';
    END IF;

    SELECT count(*) INTO v_event_count
    FROM booking_event
    WHERE booking_id = v_booking_id AND event_type = 'created';

    IF v_event_count <> 1 THEN
        RAISE EXCEPTION 'TEST FAILED: booking creation event was not written';
    END IF;
    RAISE NOTICE 'PASS: booking tariff snapshot and creation event written';

    -- Negative test: missing user FK target must raise foreign_key_violation (23503).
    BEGIN
        INSERT INTO booking (booking_code, user_id, room_id, start_at, end_at)
        VALUES (
            'TEST-INVALID-USER', 9223372036854770000, v_room_id,
            TIMESTAMPTZ '2030-01-10 12:00:00+03',
            TIMESTAMPTZ '2030-01-10 13:00:00+03'
        );
        RAISE EXCEPTION 'TEST FAILED: booking with missing user was accepted';
    EXCEPTION WHEN foreign_key_violation THEN
        RAISE NOTICE 'PASS: booking with missing user rejected';
    END;

    -- Negative test: end_at <= start_at must raise check_violation (23514).
    BEGIN
        INSERT INTO booking (booking_code, user_id, room_id, start_at, end_at)
        VALUES (
            'TEST-INVALID-PERIOD', v_user_id, v_room_id,
            TIMESTAMPTZ '2030-01-10 13:00:00+03',
            TIMESTAMPTZ '2030-01-10 12:00:00+03'
        );
        RAISE EXCEPTION 'TEST FAILED: invalid booking interval was accepted';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'PASS: invalid booking interval rejected';
    END;

    -- Negative test: no tariff for the booking period must raise check_violation (23514).
    BEGIN
        INSERT INTO booking (booking_code, user_id, room_id, start_at, end_at)
        VALUES (
            'TEST-NO-TARIFF', v_user_id, v_room_id,
            TIMESTAMPTZ '2029-12-10 10:00:00+03',
            TIMESTAMPTZ '2029-12-10 11:00:00+03'
        );
        RAISE EXCEPTION 'TEST FAILED: booking without applicable tariff was accepted';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'PASS: booking without applicable tariff rejected';
    END;

    -- Negative test: overlapping active booking must raise exclusion_violation (23P01). [start, end) permits adjacency.
    BEGIN
        INSERT INTO booking (booking_code, user_id, room_id, start_at, end_at)
        VALUES (
            'TEST-OVERLAP', v_user_id, v_room_id,
            TIMESTAMPTZ '2030-01-10 10:30:00+03',
            TIMESTAMPTZ '2030-01-10 11:30:00+03'
        );
        RAISE EXCEPTION 'TEST FAILED: overlapping booking was accepted';
    EXCEPTION WHEN exclusion_violation THEN
        RAISE NOTICE 'PASS: overlapping active booking rejected';
    END;

    -- A future booking is created before the price change and receives the old tariff.
    INSERT INTO booking (booking_code, user_id, room_id, start_at, end_at)
    VALUES (
        'TEST-FUTURE-OLD-TARIFF', v_user_id, v_room_id,
        TIMESTAMPTZ '2030-01-12 10:00:00+03',
        TIMESTAMPTZ '2030-01-12 11:00:00+03'
    );

    -- Price change at the exact end of the first booking. The already-created future booking
    -- deliberately keeps its old price snapshot (grandfathered booking).
    v_second_rate := change_room_price(
        v_room_id, 600.00, TIMESTAMPTZ '2030-01-10 11:00:00+03', NULL
    );

    IF NOT EXISTS (SELECT 1 FROM room_price WHERE price_id = v_second_rate AND hourly_rate = 600.00) THEN
        RAISE EXCEPTION 'TEST FAILED: new tariff row was not created';
    END IF;

    INSERT INTO booking (booking_code, user_id, room_id, start_at, end_at)
    VALUES (
        'TEST-BOOKING-2', v_user_id, v_room_id,
        TIMESTAMPTZ '2030-01-10 11:00:00+03',
        TIMESTAMPTZ '2030-01-10 12:00:00+03'
    );

    IF (SELECT hourly_rate_at_booking FROM booking WHERE booking_code = 'TEST-BOOKING-2') <> 600.00 THEN
        RAISE EXCEPTION 'TEST FAILED: new booking did not receive new tariff';
    END IF;
    IF (SELECT hourly_rate_at_booking FROM booking WHERE booking_id = v_booking_id) <> 500.00 THEN
        RAISE EXCEPTION 'TEST FAILED: old booking price changed after tariff update';
    END IF;
    IF (SELECT hourly_rate_at_booking FROM booking WHERE booking_code = 'TEST-FUTURE-OLD-TARIFF') <> 500.00 THEN
        RAISE EXCEPTION 'TEST FAILED: previously created future booking was repriced';
    END IF;
    RAISE NOTICE 'PASS: tariff update affects new bookings; existing bookings keep their price snapshots';

    -- Negative test: changing a referenced tariff amount must raise check_violation (23514).
    BEGIN
        UPDATE room_price SET hourly_rate = 999.00 WHERE price_id = v_price_id;
        RAISE EXCEPTION 'TEST FAILED: referenced tariff amount was changed';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'PASS: referenced tariff amount is protected';
    END;

    -- Status transition is written to the event history.
    UPDATE booking
    SET status = 'confirmed', changed_by_user_id = v_user_id
    WHERE booking_id = v_booking_id;

    SELECT count(*) INTO v_event_count
    FROM booking_event
    WHERE booking_id = v_booking_id AND event_type = 'status_changed';

    IF v_event_count <> 1 THEN
        RAISE EXCEPTION 'TEST FAILED: status change event was not written';
    END IF;
    RAISE NOTICE 'PASS: status change event written';
END;
$$;

ROLLBACK;
