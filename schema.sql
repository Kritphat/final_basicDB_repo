-- schema.sql: NomadStay (D2)
-- Runs on an empty Postgres database. Tested on Postgres 17.
-- Same tables as the schema in the Google Doc "NomadStay". The stray
-- "Edit test by ChatGPT" comment was removed, and the payment foreign key
-- moved below the columns so the table is easier to read.

CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE TABLE country (
    country_id    serial PRIMARY KEY,
    name          text NOT NULL UNIQUE,
    currency_code char(3) NOT NULL
        CHECK (currency_code IN ('THB', 'VND', 'IDR', 'MYR'))
);

CREATE TABLE exchange_rate (
    currency_code char(3) NOT NULL
        CHECK (currency_code IN ('THB', 'VND', 'IDR', 'MYR')),
    rate_date     date NOT NULL,
    rate_to_usd   numeric(18, 8) NOT NULL CHECK (rate_to_usd > 0),
    PRIMARY KEY (currency_code, rate_date)
);

CREATE TABLE hostel (
    hostel_id  serial PRIMARY KEY,
    name       text NOT NULL,
    city       text NOT NULL,
    country_id int NOT NULL REFERENCES country (country_id)
);

CREATE TABLE room (
    room_id     serial PRIMARY KEY,
    hostel_id   int NOT NULL REFERENCES hostel (hostel_id),
    room_number text NOT NULL,
    room_type   text NOT NULL CHECK (room_type IN ('dorm', 'private')),
    UNIQUE (hostel_id, room_number)
);

CREATE TABLE bed (
    bed_id  serial PRIMARY KEY,
    room_id int NOT NULL REFERENCES room (room_id),
    label   text NOT NULL,
    UNIQUE (room_id, label)
);

CREATE TABLE guest (
    guest_id     serial PRIMARY KEY,
    full_name    text NOT NULL,
    email        text NOT NULL UNIQUE,
    home_country text
);

CREATE TABLE channel (
    channel_id serial PRIMARY KEY,
    name       text NOT NULL UNIQUE
);

CREATE TABLE booking (
    booking_id serial PRIMARY KEY,
    guest_id   int NOT NULL REFERENCES guest (guest_id),
    bed_id     int NOT NULL REFERENCES bed (bed_id),
    channel_id int NOT NULL REFERENCES channel (channel_id),
    stay       daterange NOT NULL,
    status     text NOT NULL CHECK (status IN ('confirmed', 'cancelled')),
    price_paid numeric(12, 2) NOT NULL CHECK (price_paid >= 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (NOT isempty(stay) AND upper(stay) > lower(stay)),
    EXCLUDE USING gist (bed_id WITH =, stay WITH &&)
        WHERE (status <> 'cancelled')
);

CREATE TABLE price (
    price_id        serial PRIMARY KEY,
    hostel_id       int NOT NULL REFERENCES hostel (hostel_id),
    room_type       text NOT NULL CHECK (room_type IN ('dorm', 'private')),
    day_of_week     int NOT NULL CHECK (day_of_week BETWEEN 0 AND 6),
    valid_from      date NOT NULL,
    valid_to        date NOT NULL,
    price_per_night numeric(12, 2) NOT NULL CHECK (price_per_night > 0),
    CHECK (valid_to >= valid_from),
    UNIQUE (hostel_id, room_type, day_of_week, valid_from)
);

CREATE TABLE payment (
    payment_id         serial PRIMARY KEY,
    booking_id         int NOT NULL REFERENCES booking (booking_id),
    amount             numeric(12, 2) NOT NULL CHECK (amount > 0),
    currency_code      char(3) NOT NULL
        CHECK (currency_code IN ('THB', 'VND', 'IDR', 'MYR')),
    rate_date          date NOT NULL,
    rate_to_usd        numeric(18, 8) NOT NULL CHECK (rate_to_usd > 0),
    hostel_rate_to_usd numeric(18, 8) NOT NULL CHECK (hostel_rate_to_usd > 0),
    amount_usd         numeric(12, 2)
        GENERATED ALWAYS AS (round(amount * rate_to_usd, 2)) STORED,
    amount_hostel      numeric(12, 2)
        GENERATED ALWAYS AS (round(amount * rate_to_usd / hostel_rate_to_usd, 2)) STORED,
    paid_at            timestamptz NOT NULL DEFAULT now(),
    FOREIGN KEY (currency_code, rate_date)
        REFERENCES exchange_rate (currency_code, rate_date)
);
