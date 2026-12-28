
import { pool } from "../../config/database.js";
import type { PoolClient } from "pg";
import type { CreateHoldInput } from "./reservation.validation.js";

type HoldSeat = {
  inventoryId: string;
  pricePoisha: string;
};

type CreateHoldResult = {
  holdId: string;
  eventId: string;
  status: "active";
  expiresAt: Date;
  totalAmountPoisha: string;
  seats: HoldSeat[];
};

type SeatRow = {
  inventory_id: string;
  venue_row_id: string;
  row_label: string;
  seat_number: number;
  price_poisha: string;
};

type RowSeatState = {
  inventory_id: string;
  venue_row_id: string;
  row_label: string;
  seat_number: number;
  is_active: boolean;
  is_unallocated: boolean;
};

export class ReservationError extends Error {
  constructor(
    message: string,
    public readonly statusCode: number,
  ) {
    super(message);
    this.name = "ReservationError";
  }
}

/**
 * Returns true if any contiguous group of available seats
 * contains exactly one seat.
 *
 * Inactive or allocated seats split available groups.
 */
function hasLonelySeat(seats: RowSeatState[]): boolean {
  const rows = new Map<string, RowSeatState[]>();

  for (const seat of seats) {
    const rowSeats = rows.get(seat.venue_row_id) ?? [];
    rowSeats.push(seat);
    rows.set(seat.venue_row_id, rowSeats);
  }

  for (const rowSeats of rows.values()) {
    rowSeats.sort((a, b) => a.seat_number - b.seat_number);

    let availableRun = 0;
    let previousSeatNumber: number | null = null;

    for (const seat of rowSeats) {
      const isAvailable = seat.is_active && seat.is_unallocated;

      const isConsecutive =
        previousSeatNumber !== null &&
        seat.seat_number === previousSeatNumber + 1;

      if (isAvailable && (availableRun === 0 || isConsecutive)) {
        availableRun++;
      } else {
        if (availableRun === 1) {
          return true;
        }

        availableRun = isAvailable ? 1 : 0;
      }

      previousSeatNumber = seat.seat_number;
    }

    if (availableRun === 1) {
      return true;
    }
  }

  return false;
}

export async function createHold(
  userId: string,
  input: CreateHoldInput,
): Promise<CreateHoldResult> {
  const client: PoolClient = await pool.connect();

  try {
    await client.query("BEGIN");

    // 1. Lock the event to serialize reservation requests.
    const eventResult = await client.query(
      `SELECT
         id,
         status,
         max_seats_per_booking,
         hold_duration_minutes
       FROM events
       WHERE id = $1
       FOR UPDATE`,
      [input.eventId],
    );

    if (eventResult.rowCount === 0) {
      throw new ReservationError("Event not found", 404);
    }

    const event = eventResult.rows[0];

    if (event.status !== "published") {
      throw new ReservationError("Event is not available", 400);
    }

    if (input.inventoryIds.length > event.max_seats_per_booking) {
      throw new ReservationError(
        `Maximum ${event.max_seats_per_booking} seats allowed`,
        400,
      );
    }

    // 2. Release expired holds and their allocations.
    await client.query(
      `WITH expired_holds AS (
         UPDATE holds
         SET status = 'expired',
             updated_at = NOW()
         WHERE event_id = $1
           AND status = 'active'
           AND expires_at <= NOW()
         RETURNING id
       )
       DELETE FROM seat_allocations sa
       USING hold_seats hs, expired_holds eh
       WHERE sa.hold_seat_id = hs.id
         AND hs.hold_id = eh.id`,
      [input.eventId],
    );

    // 3. Check whether this idempotency key was used before.
    const existingHold = await client.query(
      `SELECT
         id::text AS hold_id,
         status,
         expires_at
       FROM holds
       WHERE user_id = $1
         AND idempotency_key = $2`,
      [userId, input.idempotencyKey],
    );

    if (existingHold.rowCount) {
      const existing = existingHold.rows[0];

      if (existing.status !== "active") {
        throw new ReservationError(
          "This idempotency key has already been used",
          409,
        );
      }

      const existingSeats = await client.query(
        `SELECT
           inventory_id::text AS inventory_id,
           price_poisha::text AS price_poisha
         FROM hold_seats
         WHERE hold_id = $1
         ORDER BY inventory_id`,
        [existing.hold_id],
      );

      const oldIds = existingSeats.rows
        .map((seat) => seat.inventory_id)
        .sort();

      const newIds = [...input.inventoryIds].sort();

      if (JSON.stringify(oldIds) !== JSON.stringify(newIds)) {
        throw new ReservationError(
          "Idempotency key reused with different seats",
          409,
        );
      }

      const total = existingSeats.rows.reduce(
        (sum, seat) => sum + BigInt(seat.price_poisha),
        0n,
      );

      const result: CreateHoldResult = {
        holdId: existing.hold_id,
        eventId: input.eventId,
        status: "active",
        expiresAt: existing.expires_at,
        totalAmountPoisha: total.toString(),
        seats: existingSeats.rows.map((seat) => ({
          inventoryId: seat.inventory_id,
          pricePoisha: seat.price_poisha,
        })),
      };

      await client.query("COMMIT");
      return result;
    }

    // 4. Fetch requested seats and lock their inventory rows.
    const seatResult = await client.query<SeatRow>(
      `SELECT
         esi.id::text AS inventory_id,
         esi.venue_row_id::text AS venue_row_id,
         vr.row_label,
         vs.seat_number,
         es.price_poisha::text AS price_poisha
       FROM event_seat_inventory esi
       JOIN event_rows er
         ON er.event_id = esi.event_id
        AND er.venue_row_id = esi.venue_row_id
       JOIN venue_rows vr
         ON vr.id = esi.venue_row_id
       JOIN venue_seats vs
         ON vs.id = esi.venue_seat_id
       JOIN event_sections es
         ON es.event_id = esi.event_id
        AND es.venue_section_id = esi.venue_section_id
       LEFT JOIN seat_allocations sa
         ON sa.inventory_id = esi.id
       WHERE esi.event_id = $1
         AND esi.id = ANY($2::bigint[])
         AND vs.is_active = TRUE
         AND es.is_active = TRUE
         AND sa.inventory_id IS NULL
       FOR UPDATE OF esi`,
      [input.eventId, input.inventoryIds],
    );

    if (seatResult.rowCount !== input.inventoryIds.length) {
      throw new ReservationError(
        "One or more seats are unavailable or invalid",
        409,
      );
    }

    // 5. Check the no-lonely-seat rule.
    const affectedRows = [
      ...new Set(seatResult.rows.map((seat) => seat.venue_row_id)),
    ];

    const rowSeatResult = await client.query<RowSeatState>(
      `SELECT
         esi.id::text AS inventory_id,
         esi.venue_row_id::text AS venue_row_id,
         vr.row_label,
         vs.seat_number,
         vs.is_active,
         (sa.inventory_id IS NULL) AS is_unallocated
       FROM event_seat_inventory esi
       JOIN venue_rows vr
         ON vr.id = esi.venue_row_id
       JOIN venue_seats vs
         ON vs.id = esi.venue_seat_id
       LEFT JOIN seat_allocations sa
         ON sa.inventory_id = esi.id
       WHERE esi.event_id = $1
         AND esi.venue_row_id = ANY($2::bigint[])
       ORDER BY esi.venue_row_id, vs.seat_number`,
      [input.eventId, affectedRows],
    );

    const requestedSeatIds = new Set(input.inventoryIds);

    const proposedLayout = rowSeatResult.rows.map((seat) => ({
      ...seat,
      is_unallocated:
        seat.is_unallocated && !requestedSeatIds.has(seat.inventory_id),
    }));

    if (hasLonelySeat(proposedLayout)) {
      throw new ReservationError(
        "This selection would leave an isolated seat. Please select different seats.",
        409,
      );
    }

    // 6. Calculate total using BigInt to avoid unsafe arithmetic.
    const totalAmount = seatResult.rows.reduce(
      (sum, seat) => sum + BigInt(seat.price_poisha),
      0n,
    );

    // 7. Create the hold using the event's configured duration.
    const holdResult = await client.query(
      `INSERT INTO holds (
         event_id,
         user_id,
         idempotency_key,
         expires_at
       )
       VALUES (
         $1,
         $2,
         $3,
         NOW() + ($4 * INTERVAL '1 minute')
       )
       RETURNING id::text AS hold_id, expires_at`,
      [
        input.eventId,
        userId,
        input.idempotencyKey,
        event.hold_duration_minutes,
      ],
    );

    const holdId = holdResult.rows[0].hold_id;
    const expiresAt = holdResult.rows[0].expires_at;

    // 8. Save seat and price snapshots.
    const heldSeats: HoldSeat[] = [];

    for (const seat of seatResult.rows) {
      const holdSeatResult = await client.query(
        `INSERT INTO hold_seats (
           hold_id,
           inventory_id,
           event_id,
           price_poisha
         )
         VALUES ($1, $2, $3, $4)
         RETURNING id`,
        [
          holdId,
          seat.inventory_id,
          input.eventId,
          seat.price_poisha,
        ],
      );

      const holdSeatId = holdSeatResult.rows[0].id;

      // 9. Allocate the seat to this hold.
      await client.query(
        `INSERT INTO seat_allocations (
           inventory_id,
           event_id,
           hold_seat_id
         )
         VALUES ($1, $2, $3)`,
        [seat.inventory_id, input.eventId, holdSeatId],
      );

      heldSeats.push({
        inventoryId: seat.inventory_id,
        pricePoisha: seat.price_poisha,
      });
    }

    // 10. Commit everything together.
    await client.query("COMMIT");

    return {
      holdId,
      eventId: input.eventId,
      status: "active",
      expiresAt,
      totalAmountPoisha: totalAmount.toString(),
      seats: heldSeats,
    };
  } catch (error) {
    await client.query("ROLLBACK");

    if (error instanceof ReservationError) {
      throw error;
    }

    throw error;
  } finally {
    client.release();
  }
}
