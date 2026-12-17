# D1 Requirements: NomadStay (Case 5)

## Business and users

NomadStay is a chain of 20 hostels in Thailand, Vietnam, Indonesia and Malaysia. Guests book a bed in a dorm or a private room for a range of nights. Payments are in four currencies (we assume THB, VND, IDR and MYR): a guest may pay in the currency of the hostel's country or in one of the other three.

- **Guest:** searches for free beds, books, pays, cancels.
- **Hostel staff:** check guests in and out, see which beds are free, create walk-in bookings.
- **Manager (head office):** reads reports: occupancy, revenue in USD, cancellations, best room types.
- **Booking channels:** website, partner sites and walk-in. Each booking records its channel.

## Data we must store

| Data | What we keep |
| --- | --- |
| Country | name, currency (THB, VND, IDR, MYR) |
| Hostel | name, city, country |
| Room | hostel, type (dorm or private), room number |
| Bed | room, bed label (a private room has one bed row for the whole room) |
| Guest | name, email, home country |
| Booking | guest, bed, check-in and check-out dates, status (confirmed or cancelled), channel, price paid |
| Price | room type, season, day of week, price per night in local currency |
| Payment | booking, amount, currency, date, exchange rates of the payment day |
| Exchange rate | currency, date, rate to USD |

## The 8 questions

| # | Question | Who asks |
| --- | --- | --- |
| Q1 | Which beds are available in a hostel for a date range? | Guest, staff |
| Q2 | What is the occupancy rate per hostel per month? | Manager |
| Q3 | What is the revenue in USD per country? | Manager |
| Q4 | What is the average length of stay? | Manager |
| Q5 | Which guests stayed in 3 or more countries? | Manager |
| Q6 | What is the cancellation rate by booking channel? | Manager |
| Q7 | Which room type is the most profitable? | Manager |
| Q8 | How many nights are sold per day of week? | Manager |

## Non-functional needs

These numbers are our team's assumptions, not measured business data.

- **Size:** 20 hostels, 10 rooms per hostel: 8 dorms with 12 beds and 2 private rooms with 1 bed row each. That is 98 beds per hostel and **1,960 beds** in total. (Our first plan said 2,400 = 20 x 10 x 12. We changed it because a private room is sold as a whole, so it is one bed row.)
- **Bookings:** about 600 new bookings per day across the chain, so about 219,000 per year.
- **Reads:** about 5 availability searches per second at peak, and each answer must come back in under 200 ms.
- **Writes:** about 600 new bookings per day, so 0.007 per second on average and about 0.02 per second in a busy 4-hour evening (we assume half of the day's bookings come in those 4 hours). We plan for a burst of 1 write per second (bookings, payments and cancellations together).
- **Reports (Q2 to Q8):** run a few times a day by managers. Up to 5 seconds is fine.
- **Freshness:** availability must be live. Reports can be up to 1 hour old.
- **Must never happen:** the same bed booked twice for overlapping nights. Two guests can try at the same moment and exactly one succeeds.
- **Must never happen:** a payment saved without its currency.
- **Dates:** check-out day is free, so one guest can leave on the 14th and another arrive on the 14th.
- **Data size:** about 170 MB after one year (bookings 88 MB, payments 79 MB, other tables under 5 MB). This is a safe upper limit. On our seed data a booking row takes about 190 bytes and a payment row about 158 bytes with their indexes, so one year is about 42 MB and 31 MB.
- **Downtime:** we accept 10 minutes. About 4 bookings are affected (600 per day / 24 hours / 6). Online guests phone the reception or message our Facebook page. Walk-in guests are written on paper and entered later, in time order.
- **Backups (RPO):** we can lose about 5 minutes of data, which is about 2 bookings. Managed Postgres with point-in-time recovery (the target is not yet checked with a hosting provider).

## Business rules (always true)

- A bed cannot be booked twice for the same night.
- The check-out day is free.
- Check-out must be after check-in.
- A booking is either confirmed or cancelled. A cancelled booking does not block the bed.
- Every payment has a currency, and it is one of the four.
- A price is above 0, and a price period ends on or after its start.
- Two guests cannot share an email.
- A room type is dorm or private.
- An exchange rate is above 0, with one rate per currency per day.
