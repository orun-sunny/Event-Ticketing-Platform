-- =========================================================
-- 002_create_venue_event_schema.sql
-- Venue and Event Foundation
-- =========================================================

-- 1. USERS
CREATE TABLE users (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name VARCHAR(150) NOT NULL,
    email VARCHAR(255) NOT NULL,
    password_hash TEXT NOT NULL,
    role VARCHAR(20) NOT NULL CHECK (
        role IN ('customer', 'organizer')
    ),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX uq_users_email_lower ON users (LOWER(email));

-- 2. VENUES
CREATE TABLE venues (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name VARCHAR(200) NOT NULL,
    address TEXT,
    city VARCHAR(100),
    country VARCHAR(100),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 3. VENUE SECTIONS
-- Examples: VIP, GOLD, SILVER.
-- Section names are database-driven, not hardcoded.

CREATE TABLE venue_sections (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    venue_id BIGINT NOT NULL,
    name VARCHAR(100) NOT NULL,
    display_order INTEGER NOT NULL DEFAULT 0,
    CONSTRAINT fk_venue_sections_venue FOREIGN KEY (venue_id) REFERENCES venues (id),
    CONSTRAINT uq_venue_section_name UNIQUE (venue_id, name),
    CONSTRAINT uq_venue_section_id_venue UNIQUE (id, venue_id)
);

-- 4. VENUE ROWS
-- A row belongs to one section.

CREATE TABLE venue_rows (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    venue_id BIGINT NOT NULL,
    section_id BIGINT NOT NULL,
    row_label VARCHAR(20) NOT NULL,
    display_order INTEGER NOT NULL DEFAULT 0,
    CONSTRAINT fk_venue_rows_section FOREIGN KEY (section_id, venue_id) REFERENCES venue_sections (id, venue_id),
    CONSTRAINT uq_venue_row_label UNIQUE (venue_id, row_label),
    CONSTRAINT uq_venue_row_id_venue UNIQUE (id, venue_id),
    CONSTRAINT uq_venue_row_id_section UNIQUE (id, section_id)
);

-- 5. VENUE SEATS
-- Seat numbers are unique within each row.


CREATE TABLE venue_seats (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    venue_row_id BIGINT NOT NULL,
    seat_number INTEGER NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    CONSTRAINT fk_venue_seats_row
        FOREIGN KEY (venue_row_id)
        REFERENCES venue_rows(id),

    CONSTRAINT chk_seat_number
        CHECK (seat_number > 0),

    CONSTRAINT uq_venue_row_seat_number
        UNIQUE (venue_row_id, seat_number),

-- Required for composite inventory foreign key.
CONSTRAINT uq_venue_seat_id_row UNIQUE (id, venue_row_id) );

-- 6. EVENTS


CREATE TABLE events (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    venue_id BIGINT NOT NULL,
    organizer_id BIGINT NOT NULL,

    name VARCHAR(200) NOT NULL,
    description TEXT,

    starts_at TIMESTAMPTZ NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft', 'published', 'cancelled', 'completed')),

-- Business rules are configurable per event.


max_seats_per_booking INTEGER NOT NULL DEFAULT 6,
    hold_duration_minutes INTEGER NOT NULL DEFAULT 8,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT fk_events_venue
        FOREIGN KEY (venue_id)
        REFERENCES venues(id),

    CONSTRAINT fk_events_organizer
        FOREIGN KEY (organizer_id)
        REFERENCES users(id),

    CONSTRAINT chk_max_seats
        CHECK (max_seats_per_booking > 0),

    CONSTRAINT chk_hold_duration
        CHECK (hold_duration_minutes > 0),

    CONSTRAINT uq_event_id_venue
        UNIQUE (id, venue_id)
);

CREATE INDEX idx_events_organizer ON events (organizer_id);

CREATE INDEX idx_events_starts_at ON events (starts_at);

-- 7. EVENT SECTIONS

-- 7. EVENT SECTIONS

CREATE TABLE event_sections (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    event_id BIGINT NOT NULL,
    venue_id BIGINT NOT NULL,
    venue_section_id BIGINT NOT NULL,
    price_poisha BIGINT NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT fk_event_sections_event FOREIGN KEY (event_id, venue_id) REFERENCES events (id, venue_id),
    CONSTRAINT fk_event_sections_venue_section FOREIGN KEY (venue_section_id, venue_id) REFERENCES venue_sections (id, venue_id),
    CONSTRAINT chk_event_section_price CHECK (price_poisha >= 0),
    CONSTRAINT uq_event_section UNIQUE (event_id, venue_section_id)
);

-- 8. EVENT ROWS

-- 8. EVENT ROWS

CREATE TABLE event_rows (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    event_id BIGINT NOT NULL,
    venue_row_id BIGINT NOT NULL,
    venue_section_id BIGINT NOT NULL,
    CONSTRAINT fk_event_rows_event_section FOREIGN KEY (event_id, venue_section_id) REFERENCES event_sections (event_id, venue_section_id),
    CONSTRAINT fk_event_rows_venue_row_section FOREIGN KEY (
        venue_row_id,
        venue_section_id
    ) REFERENCES venue_rows (id, section_id),
    CONSTRAINT uq_event_row UNIQUE (event_id, venue_row_id),
    CONSTRAINT uq_event_row_section UNIQUE (
        event_id,
        venue_row_id,
        venue_section_id
    )
);
-- 9. EVENT SEAT INVENTORY
-- 9. EVENT SEAT INVENTORY

CREATE TABLE event_seat_inventory (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    event_id BIGINT NOT NULL,
    venue_row_id BIGINT NOT NULL,
    venue_section_id BIGINT NOT NULL,
    venue_seat_id BIGINT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_inventory_event_row FOREIGN KEY (
        event_id,
        venue_row_id,
        venue_section_id
    ) REFERENCES event_rows (
        event_id,
        venue_row_id,
        venue_section_id
    ),
    CONSTRAINT fk_inventory_venue_seat FOREIGN KEY (venue_seat_id, venue_row_id) REFERENCES venue_seats (id, venue_row_id),
    CONSTRAINT uq_event_inventory_seat UNIQUE (event_id, venue_seat_id)
);

CREATE INDEX idx_inventory_event_row ON event_seat_inventory (event_id, venue_row_id);