
# Event Ticketing Platform — Database ERD

## 1. Overview

The database separates physical venue configuration from event-specific seat inventory.

This allows different venues, sections, rows, seat counts, and prices to be loaded without changing application code.

## 2. Entity Relationship Diagram

```mermaid
erDiagram
    USERS ||--o{ EVENTS : organizes
    VENUES ||--o{ EVENTS : hosts
    VENUES ||--o{ SECTIONS : contains
    SECTIONS ||--o{ VENUE_ROWS : contains
    VENUE_ROWS ||--o{ SEATS : contains

    EVENTS ||--o{ EVENT_ROWS : creates
    VENUE_ROWS ||--o{ EVENT_ROWS : maps
    EVENTS ||--o{ EVENT_SECTION_PRICES : defines
    SECTIONS ||--o{ EVENT_SECTION_PRICES : priced_as

    EVENTS ||--o{ EVENT_SEAT_INVENTORY : tracks
    SEATS ||--o{ EVENT_SEAT_INVENTORY : listed_as
    EVENT_ROWS ||--o{ EVENT_SEAT_INVENTORY : groups

    USERS ||--o{ HOLDS : creates
    EVENTS ||--o{ HOLDS : receives
    HOLDS ||--o{ HOLD_SEATS : contains
    EVENT_SEAT_INVENTORY ||--o{ HOLD_SEATS : requested

    USERS ||--o{ BOOKINGS : makes
    EVENTS ||--o{ BOOKINGS : receives
    HOLDS ||--o| BOOKINGS : converts_to
    BOOKINGS ||--o{ BOOKING_SEATS : contains
    EVENT_SEAT_INVENTORY ||--o{ BOOKING_SEATS : booked_as

    USERS {
        bigint id PK
        varchar email UK
        varchar password_hash
        varchar role
        timestamptz created_at
    }

    VENUES {
        bigint id PK
        varchar name
        varchar address
        timestamptz created_at
    }

    SECTIONS {
        bigint id PK
        bigint venue_id FK
        varchar name
        integer display_order
    }

    VENUE_ROWS {
        bigint id PK
        bigint section_id FK
        varchar row_label
        integer display_order
    }

    SEATS {
        bigint id PK
        bigint venue_row_id FK
        integer seat_number
    }

    EVENTS {
        bigint id PK
        bigint venue_id FK
        bigint organizer_id FK
        varchar name
        timestamptz starts_at
        varchar timezone
        varchar status
    }

    EVENT_ROWS {
        bigint id PK
        bigint event_id FK
        bigint venue_row_id FK
    }

    EVENT_SECTION_PRICES {
        bigint id PK
        bigint event_id FK
        bigint section_id FK
        bigint price_poisha
    }

    EVENT_SEAT_INVENTORY {
        bigint id PK
        bigint event_id FK
        bigint seat_id FK
        bigint event_row_id FK
        varchar status
        uuid hold_id
        timestamptz hold_expires_at
    }

    HOLDS {
        uuid id PK
        bigint user_id FK
        bigint event_id FK
        varchar idempotency_key
        varchar status
        timestamptz expires_at
        timestamptz created_at
    }

    HOLD_SEATS {
        bigint id PK
        uuid hold_id FK
        bigint inventory_id FK
    }

    BOOKINGS {
        bigint id PK
        bigint user_id FK
        bigint event_id FK
        uuid hold_id FK
        varchar status
        bigint gross_amount
        bigint early_bird_discount
        bigint booking_discount
        bigint service_fee
        bigint vat_amount
        bigint payable_amount
        timestamptz created_at
    }

    BOOKING_SEATS {
        bigint id PK
        bigint booking_id FK
        bigint inventory_id FK
        bigint net_price_poisha
    }

    
```

## 3. Important constraints

- `sections`: unique `(venue_id, name)`.
- `venue_rows`: unique `(section_id, row_label)`.
- `seats`: unique `(venue_row_id, seat_number)`.
- `event_rows`: unique `(event_id, venue_row_id)`.
- `event_section_prices`: unique `(event_id, section_id)`.
- `event_seat_inventory`: unique `(event_id, seat_id)`.
- `holds`: unique `(user_id, idempotency_key)`.
- `hold_seats`: unique `(hold_id, inventory_id)`.
- `bookings`: unique `(hold_id)`.
- `booking_seats`: unique `(booking_id, inventory_id)`.

All monetary values are stored as integer poisha, not floating-point numbers.

## 4. Concurrency strategy

The application locks affected `event_rows` records using PostgreSQL `SELECT FOR UPDATE`.

All affected rows are locked in ascending ID order.

Within the transaction, the application checks inventory, validates neighbouring seats, creates the hold, and updates inventory atomically.

## 5. Important design note

Expired holds remain in the database for historical tracking.

An inventory seat is considered available when its hold has expired, even if its stored status is still HELD.

Availability checks use the database clock.

The background worker is not responsible for making expired seats available.
```
