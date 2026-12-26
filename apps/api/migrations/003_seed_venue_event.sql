-- =========================================================
-- 003_seed_venue_event.sql
-- Dhaka Winter Concert - Assessment Seed Data
-- =========================================================

DO $$
DECLARE
    v_organizer_id BIGINT;
    v_venue_id BIGINT;
    v_event_id BIGINT;
BEGIN

    -- 1. DEVELOPMENT ORGANIZER
    INSERT INTO users (
        name,
        email,
        password_hash,
        role
    )
    VALUES (
        'Winter Concert Organizer',
        'organizer@winterconcert.local',
        '$2b$12$BaD3EzpyeaYVjuJqwSIrK.9Ca8uQjmIDJQ/fulujP/fqz/R1U2Wwm',
        'organizer'
    )
    ON CONFLICT (LOWER(email)) DO NOTHING;

    SELECT id
    INTO v_organizer_id
    FROM users
    WHERE LOWER(email) = LOWER('organizer@winterconcert.local');

    -- 2. VENUE
    -- The assessment does not specify a venue name or address.
    INSERT INTO venues (
        name,
        city,
        country
    )
    SELECT
        'Dhaka Winter Concert - Assessment Venue',
        'Dhaka',
        'Bangladesh'
    WHERE NOT EXISTS (
        SELECT 1
        FROM venues
        WHERE name = 'Dhaka Winter Concert - Assessment Venue'
    );

    SELECT id
    INTO v_venue_id
    FROM venues
    WHERE name = 'Dhaka Winter Concert - Assessment Venue'
    ORDER BY id
    LIMIT 1;

    -- 3. VENUE SECTIONS
    INSERT INTO venue_sections (
        venue_id,
        name,
        display_order
    )
    VALUES
        (v_venue_id, 'VIP', 1),
        (v_venue_id, 'GOLD', 2),
        (v_venue_id, 'SILVER', 3)
    ON CONFLICT (venue_id, name) DO NOTHING;

    -- 4. VENUE ROWS
    -- Row I intentionally does not exist.
    INSERT INTO venue_rows (
        venue_id,
        section_id,
        row_label,
        display_order
    )
    SELECT
        v_venue_id,
        vs.id,
        r.row_label,
        r.row_order
    FROM (
        VALUES
            ('VIP',    'A',  1),
            ('VIP',    'B',  2),

            ('GOLD',   'C',  3),
            ('GOLD',   'D',  4),
            ('GOLD',   'E',  5),
            ('GOLD',   'F',  6),

            ('SILVER', 'G',  7),
            ('SILVER', 'H',  8),
            ('SILVER', 'J',  9),
            ('SILVER', 'K', 10),
            ('SILVER', 'L', 11),
            ('SILVER', 'M', 12)
    ) AS r(section_name, row_label, row_order)
    JOIN venue_sections vs
        ON vs.venue_id = v_venue_id
       AND vs.name = r.section_name
    WHERE NOT EXISTS (
        SELECT 1
        FROM venue_rows existing
        WHERE existing.venue_id = v_venue_id
          AND existing.row_label = r.row_label
    );

    -- 5. PHYSICAL VENUE SEATS
    -- VIP: 2 rows x 10 seats = 20
    -- GOLD: 4 rows x 12 seats = 48
    -- SILVER: 6 rows x 15 seats = 90

    INSERT INTO venue_seats (
        venue_row_id,
        seat_number
    )
    SELECT
        vr.id,
        seat.seat_number
    FROM (
        VALUES
            ('A', 10), ('B', 10),
            ('C', 12), ('D', 12),
            ('E', 12), ('F', 12),
            ('G', 15), ('H', 15),
            ('J', 15), ('K', 15),
            ('L', 15), ('M', 15)
    ) AS r(row_label, seat_count)
    JOIN venue_rows vr
        ON vr.venue_id = v_venue_id
       AND vr.row_label = r.row_label
    CROSS JOIN LATERAL
        generate_series(1, r.seat_count) AS seat(seat_number)
    ON CONFLICT (venue_row_id, seat_number) DO NOTHING;

    -- 6. EVENT
    INSERT INTO events (
        venue_id,
        organizer_id,
        name,
        description,
        starts_at,
        status,
        max_seats_per_booking,
        hold_duration_minutes
    )
    SELECT
        v_venue_id,
        v_organizer_id,
        'Dhaka Winter Concert',
        'Dhaka Winter Concert - Event Ticketing Assessment',
        TIMESTAMP '2027-01-15 19:00:00'
            AT TIME ZONE 'Asia/Dhaka',
        'published',
        6,
        8
    WHERE NOT EXISTS (
        SELECT 1
        FROM events
        WHERE venue_id = v_venue_id
          AND organizer_id = v_organizer_id
          AND name = 'Dhaka Winter Concert'
          AND starts_at =
              TIMESTAMP '2027-01-15 19:00:00'
              AT TIME ZONE 'Asia/Dhaka'
    );

    SELECT id
    INTO v_event_id
    FROM events
    WHERE venue_id = v_venue_id
      AND organizer_id = v_organizer_id
      AND name = 'Dhaka Winter Concert'
      AND starts_at =
          TIMESTAMP '2027-01-15 19:00:00'
          AT TIME ZONE 'Asia/Dhaka'
    ORDER BY id
    LIMIT 1;

    -- 7. EVENT SECTION PRICES
    -- All prices are stored in poisha.

    INSERT INTO event_sections (
        event_id,
        venue_id,
        venue_section_id,
        price_poisha
    )
    SELECT
        v_event_id,
        v_venue_id,
        vs.id,
        p.price_poisha
    FROM (
        VALUES
            ('VIP',    350000::BIGINT),
            ('GOLD',   225000::BIGINT),
            ('SILVER', 127500::BIGINT)
    ) AS p(section_name, price_poisha)
    JOIN venue_sections vs
        ON vs.venue_id = v_venue_id
       AND vs.name = p.section_name
    ON CONFLICT (event_id, venue_section_id) DO NOTHING;

    -- 8. EVENT ROWS
    INSERT INTO event_rows (
        event_id,
        venue_row_id,
        venue_section_id
    )
    SELECT
        v_event_id,
        vr.id,
        vr.section_id
    FROM venue_rows vr
    WHERE vr.venue_id = v_venue_id
    ON CONFLICT (event_id, venue_row_id) DO NOTHING;

    -- 9. EVENT SEAT INVENTORY
    INSERT INTO event_seat_inventory (
        event_id,
        venue_row_id,
        venue_section_id,
        venue_seat_id
    )
    SELECT
        er.event_id,
        er.venue_row_id,
        er.venue_section_id,
        seat.id
    FROM event_rows er
    JOIN venue_seats seat
        ON seat.venue_row_id = er.venue_row_id
    WHERE er.event_id = v_event_id
      AND seat.is_active = TRUE
    ON CONFLICT (event_id, venue_seat_id) DO NOTHING;

END $$;