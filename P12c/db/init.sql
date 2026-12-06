-- The hotel booking app's tables. PostgreSQL runs this file once, when the database is first created.
-- Rooms owns the rooms table and Reservations owns the reservations table, so there is no foreign key
-- between them: each module keeps its own data (L03).

-- P09 Step 7: the overlap rule, enforced by PostgreSQL itself.
-- btree_gist lets a GiST index hold plain equality (room WITH =) next to a range test
-- (daterange WITH &&). Without it PostgreSQL refuses the constraint: gist has no
-- equality operator class for text on its own.
CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE TABLE rooms (
    number text PRIMARY KEY,
    type   text NOT NULL
);

CREATE TABLE reservations (
    id          text PRIMARY KEY,   -- R101, R102 ...: a second R101 is refused
    guest_name  text NOT NULL,
    guest_email text NOT NULL,
    room        text NOT NULL,
    check_in    date NOT NULL,
    check_out   date NOT NULL,
    status      text NOT NULL CHECK (status IN ('Pending', 'Confirmed', 'Cancelled')),
    CHECK (check_out > check_in),

    CONSTRAINT reservations_no_overlap EXCLUDE USING gist (
        room WITH =,
        daterange(check_in, check_out, '[)') WITH &&
    ) WHERE (status IN ('Pending', 'Confirmed'))
);

-- P09 Step 1: reservation ids come from here, not from counting the rows.
-- nextval never returns the same number twice, even to two transactions running at the same moment.
CREATE SEQUENCE reservation_ids START 101;

INSERT INTO rooms (number, type) VALUES ('R7', 'Standard'), ('R8', 'Deluxe');


-- P11 bridge: a successful key and its reservation are committed together.
CREATE TABLE idempotency_keys (
  key text PRIMARY KEY,
  payload_hash text NOT NULL,
  reservation_id text,
  notification_failed boolean NOT NULL DEFAULT false,
  expires_at timestamptz NOT NULL DEFAULT (now() + interval '24 hours')
);
-- P12: keep WAL until the replica catches up (bounded by Compose setting).
SELECT pg_create_physical_replication_slot('replica');

CREATE TABLE decisions (
    reservation_id text PRIMARY KEY,
    decision text NOT NULL CHECK (decision IN ('commit','abort')),
    decided_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE rooms ADD COLUMN in_service boolean NOT NULL DEFAULT true;
ALTER TABLE reservations ADD COLUMN special_request text CHECK (char_length(special_request) BETWEEN 1 AND 200), ADD COLUMN version jsonb NOT NULL DEFAULT '{}';
CREATE TABLE saga_runs (
 reservation_id text PRIMARY KEY, state text NOT NULL CHECK (state IN ('room_reserved','charged','done','compensating','compensated','stuck')),
 guest_email text NOT NULL, amount numeric(10,2) NOT NULL, charge_request text NOT NULL,
 refund_request text, outcome text, note text, updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE outbox (
 id bigint GENERATED ALWAYS AS IDENTITY (START WITH 9001) PRIMARY KEY, event text NOT NULL,
 reservation_id text NOT NULL, payload jsonb NOT NULL, sent boolean NOT NULL DEFAULT false,
 created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(reservation_id,event)
);
CREATE TABLE emails (note_id bigint PRIMARY KEY, reservation_id text NOT NULL, sent_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE clashes (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, reservation_id text NOT NULL,
 kept_request text, kept_version jsonb NOT NULL, other_request text, other_version jsonb NOT NULL,
 noticed_at timestamptz NOT NULL DEFAULT now(), UNIQUE NULLS NOT DISTINCT (reservation_id,other_version,other_request)
);
