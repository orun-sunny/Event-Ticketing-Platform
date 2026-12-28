-- =========================================================
-- 005_seed_development_customer.sql
-- Development-only customer for reservation testing
-- =========================================================

INSERT INTO
    users (
        name,
        email,
        password_hash,
        role
    )
SELECT 'Development Customer', 'customer@winterconcert.local', '!development-only-no-password-login!', 'customer'
WHERE
    NOT EXISTS (
        SELECT 1
        FROM users
        WHERE
            LOWER(email) = LOWER(
                'customer@winterconcert.local'
            )
    );