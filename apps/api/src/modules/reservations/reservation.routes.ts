
import { Router } from "express";
import { pool } from "../../config/database.js";
import { env } from "../../config/env.js";
import { createHold, ReservationError } from "./reservation.service.js";
import { createHoldSchema } from "./reservation.validation.js";

const router = Router();

router.post("/holds", async (req, res) => {
  // Development identity must never be used in production.
  if (env.NODE_ENV !== "development") {
    res.status(401).json({
      message: "Authentication is required",
    });
    return;
  }

  // Validate the request body. userId is deliberately not accepted.
  const parsed = createHoldSchema.safeParse(req.body);

  if (!parsed.success) {
    res.status(400).json({
      message: "Invalid reservation request",
      errors: parsed.error.issues.map((issue) => issue.message),
    });
    return;
  }

  try {
    // Resolve the development customer on the server.
    const customerResult = await pool.query<{ id: string }>(
      `SELECT id::text AS id
       FROM users
       WHERE email = $1
         AND role = 'customer'
       LIMIT 1`,
      ["customer@winterconcert.local"],
    );

    if (customerResult.rowCount === 0) {
      res.status(500).json({
        message: "Development customer is not configured",
      });
      return;
    }

    const userId = customerResult.rows[0].id;

    const hold = await createHold(userId, parsed.data);

    res.status(201).json({
      message: "Seats held successfully",
      data: hold,
    });
  } catch (error) {
    if (error instanceof ReservationError) {
      res.status(error.statusCode).json({
        message: error.message,
      });
      return;
    }

    console.error("Create reservation hold failed:", error);

    res.status(500).json({
      message: "Failed to create reservation hold",
    });
  }
});

export default router;
