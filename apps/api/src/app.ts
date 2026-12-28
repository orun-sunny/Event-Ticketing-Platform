import { pool } from "./config/database.js";
import reservationRoutes from "./modules/reservations/reservation.routes.js";
import express from "express";
import cors from "cors";
import helmet from "helmet";

const app = express();

// Security middleware
app.use(helmet());

// Allow frontend requests
app.use(
  cors({
    origin: "http://localhost:3000",
    credentials: true,
  }),
);

// Parse incoming JSON
app.use(express.json());

// General API health check
app.get("/health", (_req, res) => {
  res.status(200).json({
    status: "ok",
    service: "concert-booking-api",
  });
});

app.use("/api/reservations", reservationRoutes);

// Database health check
app.get("/health/db", async (_req, res) => {
  try {
    const result = await pool.query("SELECT NOW() AS current_time");

    res.status(200).json({
      status: "ok",
      database: "connected",
      time: result.rows[0].current_time,
    });
  } catch (error) {
    console.error("Database connection failed:", error);

    res.status(500).json({
      status: "error",
      database: "disconnected",
    });
  }
});


export default app;
