# D2 Schema notes: NomadStay

Files: `sql/schema.sql` (runs on an empty Postgres database, tested on Postgres 16 and 17), `docs/schema.dbml` (the DBML source for dbdiagram.io), `docs/schema_diagram.png` (the picture exported from dbdiagram.io) and `docs/schema_diagram_overview.png` (a simpler picture that also shows the EXCLUDE rule). Both pictures are explained below.

## Diagrams

**1. The dbdiagram.io picture (`docs/schema_diagram.png`).** Exported from dbdiagram.io with the DBML in `docs/schema.dbml`. It shows all 10 tables with their columns and types, the primary keys (key icon), the foreign keys (link icon) and NOT NULL (NN). Each line joins a foreign key to the table it refers to. Read it from the left: `country`, `hostel`, `room`, `bed`, `booking`. `payment` points to `booking` and, with `(currency_code, rate_date)`, to `exchange_rate`.

![dbdiagram.io picture of the 10 NomadStay tables](schema_diagram.png)

**2. The overview picture (`docs/schema_diagram_overview.png`).** The same 10 tables in a shape that is easier to read: the place tables on top, `booking` in the centre (green) and `payment` below it. Each line joins one parent (the bar) to many children (the crow's foot). The box inside `booking` is the EXCLUDE rule that stops double bookings. dbdiagram.io does not draw it, so it is only here. We use this picture in the slides.

![Overview of the 10 NomadStay tables, with the EXCLUDE rule in booking](schema_diagram_overview.png)

## Normal form

The tables are in 3NF, with two deliberate exceptions listed below. Every other fact is stored once: a hostel's country is only in `hostel`, and a room's type is only in `room`.

- **Deliberate denormalisation 1, `booking.price_paid`:** the price is saved on the booking. Prices change later, and the guest must keep the price they were given.
- **Deliberate denormalisation 2, converted payment amounts:** `amount_usd` and `amount_hostel` can be computed from the amount and the exchange rates of the payment day. We store them as generated columns, so the database calculates them from the saved amount and rates. Rates change later, but a payment must keep the value it had when it was paid. Reports are easy: Q3 and Q7 use a plain SUM of `amount_usd`.
- **Honest limit:** the database cannot check that the saved rates are the right ones (the foreign key checks only the currency and the day). The seed takes the rates from `exchange_rate` with a join, and check queries in `queries.sql` find 0 wrong rates. A composite foreign key that also includes the rate would catch this; we did not add it.

## Decisions

- **Payment currency, `payment.currency_code`:** a guest may pay in any of the four currencies, so the payment keeps its own currency. It cannot be found through the hostel, so it is not a copy. A CHECK allows only THB, VND, IDR or MYR.
- **Amounts:** `price_paid` is the agreed price in the hostel currency. `payment.amount` is the money received, in `payment.currency_code`. `amount_hostel` is that money converted to the hostel's currency, so it can be compared with `price_paid`.
- **Booking currency:** `booking` has no currency column. Its currency is the one of the hostel's country, so it is stored once, in `country`.
- **Stay dates:** a stay is one `daterange` value, check-in included and check-out not included. An EXCLUDE constraint stops two active bookings of the same bed from overlapping.
- **Private rooms:** a private room has one bed row that stands for the whole room, so every booking is for a bed. The seed has 98 beds per hostel and 1,960 in total.
- **Cancelled bookings** are kept (needed for Q6) but do not block the bed.
- **Time columns:** `created_at` and `paid_at` are `timestamptz`.
- **Personal data (plan, not built):** `guest` (name, email, home country) is personal data. A guest reads only their own rows (row level security). Staff read the guests of their own hostel. The manager role reads reports through views with no email column. The search role reads only a `bed_taken` view. These roles and views are not created yet. In the seed, guests have IDs, not real names.
- **Constraints in `schema.sql`:** all primary keys and foreign keys, NOT NULL, UNIQUE (country name, guest email, room number per hostel, bed label per room, channel name, one price per hostel/room type/weekday/start date), CHECK (room type, booking status, currencies, amounts above 0, check-out after check-in, price period, day of week 0 to 6, rates above 0), and the EXCLUDE constraint.
- **Known gaps:** nothing stops two price periods of the same hostel, room type and weekday from overlapping, and the database does not check that a payment belongs to a confirmed booking.

## Tables used by each question

Q1 bed, room, booking (the index of the EXCLUDE rule also serves this search). Q2 booking, bed, room, hostel. Q3 payment, booking, bed, room, hostel, country. Q4 booking only. Q5 guest, booking, bed, room, hostel. Q6 booking, channel. Q7 booking, bed, room, payment. Q8 booking (one row per night, made with `generate_series`).
