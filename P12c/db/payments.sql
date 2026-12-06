CREATE TABLE accounts (
    guest_email text PRIMARY KEY,
    balance numeric(10,2) NOT NULL CHECK (balance >= 0)
);
CREATE TABLE payments (
    reservation_id text PRIMARY KEY,
    guest_email text NOT NULL,
    amount numeric(10,2) NOT NULL CHECK (amount > 0)
);
INSERT INTO accounts VALUES ('maya@example.com',500), ('omar@example.com',500),
 ('nora@example.com',500), ('ali@example.com',100);
INSERT INTO accounts SELECT format('guest%s%s@example.com', night, room),500
 FROM generate_series(1,15) AS night, unnest(ARRAY['R7','R8']) AS room;

ALTER TABLE accounts ADD COLUMN closed boolean NOT NULL DEFAULT false;
CREATE TABLE charges (
 request_id text PRIMARY KEY, reservation_id text NOT NULL, guest_email text NOT NULL,
 kind text NOT NULL CHECK (kind IN ('charge','declined','refund','void')),
 amount numeric(10,2) NOT NULL CHECK (amount>=0)
);
