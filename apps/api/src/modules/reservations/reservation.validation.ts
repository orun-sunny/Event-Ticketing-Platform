
import { z } from "zod";

const positiveBigIntId = z
  .string()
  .regex(/^[1-9]\d*$/, "ID must be a positive integer");

// Request validation for creating a seat hold.
export const createHoldSchema = z.object({
  eventId: positiveBigIntId,

  inventoryIds: z
    .array(positiveBigIntId)
    .min(1, "Select at least one seat")
    .max(6, "You can select at most 6 seats")
    .refine(
      (ids) => new Set(ids).size === ids.length,
      "Duplicate seats are not allowed",
    ),

  idempotencyKey: z
    .string()
    .trim()
    .min(1, "Idempotency key is required")
    .max(255, "Idempotency key is too long"),
});

export type CreateHoldInput = z.infer<typeof createHoldSchema>;
