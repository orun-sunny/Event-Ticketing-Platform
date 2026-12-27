-- =========================================================
-- 004_create_booking_schema.sql
-- Booking and Seat Allocation Foundation
-- =========================================================

-- =========================================================
-- 1. HOLDS
-- A hold temporarily reserves seats for a customer.
-- =========================================================

CREATE TABLE holds (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    event_id BIGINT NOT NULL,
    user_id BIGINT NOT NULL,
    idempotency_key VARCHAR(255) NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'active' CHECK (
        status IN (
            'active',
            'converted',
            'expired',
            'cancelled'
        )
    ),
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_holds_event FOREIGN KEY (event_id) REFERENCES events (id),
    CONSTRAINT fk_holds_user FOREIGN KEY (user_id) REFERENCES users (id),
    CONSTRAINT uq_holds_user_idempotency UNIQUE (user_id, idempotency_key),
    CONSTRAINT uq_holds_id_event UNIQUE (id, event_id),
    CONSTRAINT uq_holds_id_event_user UNIQUE (id, event_id, user_id)
);

CREATE INDEX idx_holds_event_status_expiry ON holds (event_id, status, expires_at);

CREATE INDEX idx_holds_user_created ON holds (user_id, created_at DESC);

-- =========================================================
-- Composite key for event-specific inventory references
-- =========================================================

ALTER TABLE event_seat_inventory
ADD CONSTRAINT uq_inventory_id_event UNIQUE (id, event_id);

-- =========================================================
-- 2. HOLD SEATS
-- Stores seats included in a hold.
-- Price is snapshotted at hold creation.
-- =========================================================


CREATE TABLE hold_seats (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    hold_id BIGINT NOT NULL,
    inventory_id BIGINT NOT NULL,
    event_id BIGINT NOT NULL,

    price_poisha BIGINT NOT NULL
        CHECK (price_poisha >= 0),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

-- Hold and seat must belong to the same event.
CONSTRAINT fk_hold_seats_hold_event FOREIGN KEY (hold_id, event_id) REFERENCES holds (id, event_id),
CONSTRAINT fk_hold_seats_inventory_event FOREIGN KEY (inventory_id, event_id) REFERENCES event_seat_inventory (id, event_id),

-- Prevent duplicate seats within one hold.
CONSTRAINT uq_hold_seats_hold_inventory UNIQUE (hold_id, inventory_id),

-- Required for event-safe seat allocation references.
CONSTRAINT uq_hold_seats_id_inventory_event
        UNIQUE (id, inventory_id, event_id)
);

CREATE INDEX idx_hold_seats_inventory ON hold_seats (inventory_id);

-- =========================================================
-- 3. BOOKINGS
-- Represents a customer's booking, including pending payment.
-- =========================================================


CREATE TABLE bookings (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    event_id BIGINT NOT NULL,
    user_id BIGINT NOT NULL,
    hold_id BIGINT NOT NULL,

    booking_reference VARCHAR(50) NOT NULL UNIQUE,

    status VARCHAR(20) NOT NULL DEFAULT 'pending'
        CHECK (
            status IN (
                'pending',
                'confirmed',
                'cancelled',
                'refunded'
            )
        ),

    payment_status VARCHAR(20) NOT NULL DEFAULT 'pending'
        CHECK (
            payment_status IN (
                'pending',
                'paid',
                'failed',
                'refunded'
            )
        ),

    total_amount_poisha BIGINT NOT NULL
        CHECK (total_amount_poisha >= 0),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT fk_bookings_event
        FOREIGN KEY (event_id)
        REFERENCES events (id),

    CONSTRAINT fk_bookings_user
        FOREIGN KEY (user_id)
        REFERENCES users (id),

-- One hold can produce at most one booking.
CONSTRAINT uq_bookings_hold UNIQUE (hold_id),
CONSTRAINT uq_bookings_id_event UNIQUE (id, event_id),

-- Booking must belong to the same event and user as its hold.
CONSTRAINT fk_bookings_hold_event_user
        FOREIGN KEY (hold_id, event_id, user_id)
        REFERENCES holds (id, event_id, user_id)
);

CREATE INDEX idx_bookings_event_created ON bookings (event_id, created_at DESC);

CREATE INDEX idx_bookings_user_created ON bookings (user_id, created_at DESC);

CREATE INDEX idx_bookings_status ON bookings (status, payment_status);

-- =========================================================
-- 4. BOOKING SEATS
-- Permanent history of seats purchased in a booking.
-- Price is snapshotted to preserve the original purchase price.
-- =========================================================


CREATE TABLE booking_seats (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    booking_id BIGINT NOT NULL,
    inventory_id BIGINT NOT NULL,
    event_id BIGINT NOT NULL,

    price_poisha BIGINT NOT NULL
        CHECK (price_poisha >= 0),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

-- Booking and seat must belong to the same event.
CONSTRAINT fk_booking_seats_booking_event FOREIGN KEY (booking_id, event_id) REFERENCES bookings (id, event_id),
CONSTRAINT fk_booking_seats_inventory_event FOREIGN KEY (inventory_id, event_id) REFERENCES event_seat_inventory (id, event_id),

-- A booking cannot contain the same seat twice.
CONSTRAINT uq_booking_seats_booking_inventory UNIQUE (booking_id, inventory_id),

-- Required for event-safe seat allocation references.
CONSTRAINT uq_booking_seats_id_inventory_event
        UNIQUE (id, inventory_id, event_id)
);

CREATE INDEX idx_booking_seats_inventory ON booking_seats (inventory_id);

-- =========================================================
-- 5. SEAT ALLOCATIONS
-- Tracks current ownership of each event inventory seat.
-- Historical records remain in hold_seats and booking_seats.
-- Only one current allocation can exist per inventory seat.
-- =========================================================


CREATE TABLE seat_allocations (
    inventory_id BIGINT PRIMARY KEY,
    event_id BIGINT NOT NULL,

    hold_seat_id BIGINT,
    booking_seat_id BIGINT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

-- Exactly one owner must exist.
CONSTRAINT chk_seat_allocation_owner CHECK (
    (
        hold_seat_id IS NOT NULL
        AND booking_seat_id IS NULL
    )
    OR (
        hold_seat_id IS NULL
        AND booking_seat_id IS NOT NULL
    )
),

-- Inventory and event must match.
CONSTRAINT fk_seat_allocations_inventory_event FOREIGN KEY (inventory_id, event_id) REFERENCES event_seat_inventory (id, event_id),

-- Held seat must belong to this inventory and event.
CONSTRAINT fk_seat_allocations_hold_seat FOREIGN KEY (
    hold_seat_id,
    inventory_id,
    event_id
) REFERENCES hold_seats (id, inventory_id, event_id),

-- Purchased seat must belong to this inventory and event.
CONSTRAINT fk_seat_allocations_booking_seat
        FOREIGN KEY (booking_seat_id, inventory_id, event_id)
        REFERENCES booking_seats (id, inventory_id, event_id)
);

-- =========================================================
-- SEAT ALLOCATION INDEXES
-- =========================================================

CREATE INDEX idx_seat_allocations_hold_seat ON seat_allocations (hold_seat_id)
WHERE
    hold_seat_id IS NOT NULL;

CREATE INDEX idx_seat_allocations_booking_seat ON seat_allocations (booking_seat_id)
WHERE
    booking_seat_id IS NOT NULL;