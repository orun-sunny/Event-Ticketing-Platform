import { describe, expect, it } from "vitest";
import { createHoldSchema } from "../reservation.validation.js";

describe("createHoldSchema", () => {
  const validInput = {
    eventId: "1",
    inventoryIds: ["10", "11"],
    idempotencyKey: "test-hold-001",
  };

  it("accepts a valid hold request", () => {
    const result = createHoldSchema.safeParse(validInput);

    expect(result.success).toBe(true);
  });

  it("rejects an invalid event ID", () => {
    const result = createHoldSchema.safeParse({
      ...validInput,
      eventId: "0",
    });

    expect(result.success).toBe(false);
  });

  it("rejects more than six seats", () => {
    const result = createHoldSchema.safeParse({
      ...validInput,
      inventoryIds: ["1", "2", "3", "4", "5", "6", "7"],
    });

    expect(result.success).toBe(false);
  });

  it("rejects duplicate seat IDs", () => {
    const result = createHoldSchema.safeParse({
      ...validInput,
      inventoryIds: ["10", "10"],
    });

    expect(result.success).toBe(false);
  });

  it("rejects an empty seat selection", () => {
    const result = createHoldSchema.safeParse({
      ...validInput,
      inventoryIds: [],
    });

    expect(result.success).toBe(false);
  });

  it("rejects an empty idempotency key", () => {
    const result = createHoldSchema.safeParse({
      ...validInput,
      idempotencyKey: "   ",
    });

    expect(result.success).toBe(false);
  });

  it("trims whitespace from the idempotency key", () => {
    const result = createHoldSchema.safeParse({
      ...validInput,
      idempotencyKey: "  test-hold-001  ",
    });

    expect(result.success).toBe(true);

    if (result.success) {
      expect(result.data.idempotencyKey).toBe("test-hold-001");
    }
  });
});