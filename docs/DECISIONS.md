### C1 — Concurrent holds on neighbouring seats

Locking only the requested seats is insufficient because two concurrent transactions can lock different seats in the same row and independently pass the lonely-seat validation. For example, one transaction can hold E-1 and E-2 while another holds E-4 and E-5, leaving E-3 isolated.

Instead, we lock the affected `event_rows` records using PostgreSQL `SELECT FOR UPDATE`. Both transactions must acquire the same row lock before checking seat availability and neighbouring seats. This serializes conflicting operations within that row. When multiple rows are involved, we acquire locks in a consistent order to avoid deadlocks.