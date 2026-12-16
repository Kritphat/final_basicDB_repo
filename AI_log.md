## **D6 AI log**

Each entry: our design thinking, the prompt, what was wrong in the answer, and how we checked it.

### **How we used AI**

We made the design decisions. The AI (Claude Code) was a tool for drafting code and running checks, and we ran everything on Postgres before we trusted it.

Our decisions, which the AI did not make for us:
- **Double bookings are stopped by the database, not by the app.** One `daterange` column and an `EXCLUDE` constraint, chosen over an app-side check and over a row lock (ADR-001).
- **Postgres only.** No Redis and no analytics store, because our numbers are small (ADR-002).
- **A guest may pay in any of our four currencies.** The payment is converted at payment time to the hostel currency and to USD, and the result is stored, so reports use a plain `SUM`.
- **`booking` has no currency column.** The currency comes from the hostel's country, so it is stored once.
- **A 10-minute outage is acceptable**, with a backup target of about 5 minutes of data loss.

In each entry, "we" means our decision or review, and "the AI" means what the AI wrote or found. Entries 2 to 6 come from one Claude Code session on 17 Dec 2026. Prompts that were written in Thai are translated.

---

### **Entry 1. Migration: add `currency_code` to `booking` (AI pair block)**

> **Update (17 Dec):** in our final design `booking` has **no** currency column. A booking's currency is the currency of its hostel's country (stored once, in `country`). Entry 1 is from an earlier idea, and `schema.sql` does not contain `booking.currency_code`. We keep the entry because the lesson about migrations is still true. The "2,000 beds" below is the number we used at that time. [TEAM TO CONFIRM that this wording is right.]

**Context:** `booking` has about 1,000,000 rows. We want each booking to store its own currency (THB, VND, IDR or MYR) so that `price_paid` is self-describing.

**Prompt:**
> Write a Postgres migration to add a NOT NULL currency_code column to the booking table, for a table that already has 1 million rows.

**What the AI gave (first answer):**
```sql
ALTER TABLE booking ADD COLUMN currency_code char(3) NOT NULL
  CHECK (currency_code IN ('THB','VND','IDR','MYR'));
```

**Problems we found:**

| # | Check | Result |
|---|---|---|
| 1 | Run on seed data | Fails: `column "currency_code" of relation "booking" contains null values`. Existing rows have no value. |
| 2 | The usual "quick fix" `DEFAULT 'THB'` | Runs without error, but all 1,000,000 bookings get THB. About 750,000 are in Vietnam, Indonesia or Malaysia, so they get the wrong currency and Q3 (revenue in USD per country) would be wrong. Nothing warns us. |
| 3 | Drops or rewrites data? Way back? | The safe version drops nothing. Way back: `ALTER TABLE booking DROP COLUMN currency_code;` (tested). |
| 4 | Breaks the running app between deploys? | Yes, if done in one step: old app code inserts bookings without a currency and would fail once the column is NOT NULL. |

**Fix (expand and contract):**
1. **Expand:** `ALTER TABLE booking ADD COLUMN currency_code char(3);` (nullable, so the old app keeps working).
2. **Backfill** from the real source: booking, bed, room, hostel, country. One hostel per batch, committing each batch.
3. **Contract:** add `CHECK (...) NOT VALID`, then `VALIDATE CONSTRAINT` (does not block writes), then `SET NOT NULL`.

**How we checked it:**
- Test database: our `schema.sql` plus 1,000,000 generated bookings (2,000 beds x 500 one-night stays).
- Safe migration timing: add column 0.5 ms, backfill about 7.7 s, validations 131 ms and 57 ms.
- Mismatch query (booking currency versus hostel's country currency): **0 rows**.
- Rollback tested.

**What we learned:** a migration that runs without errors can still be wrong (the `DEFAULT` case). Always check the data afterwards, not only the error message.

---

### **Entry 2. Seed data: our own bed count did not add up**

**Our design thinking:** the seed must follow the rules of our design, not just fill tables. Prices change by season and day of week. A guest can pay in any of the four currencies. A payment is converted at the rate of its own day, so `exchange_rate` needs a row for every payment date. Stays on one bed must follow each other without overlap, because that is exactly what our `EXCLUDE` rule protects. We also set the size ourselves: 20 hostels x 10 rooms x 12 beds = 2,400 beds (we had corrected an earlier 2,000).

**Prompt (translated from Thai):**
> Yes, do seed.sql, queries.sql and the concurrency test first.

**What was wrong:** two of our own rules do not fit together. The size says 12 beds in every room. But our design says a private room has **one** bed row for the whole room. The AI wrote the seed with 8 dorms (12 beds each) and 2 private rooms (1 bed row each) per hostel. That is 98 beds per hostel and **1,960 beds**, not 2,400. The AI marked this with `[TO CONFIRM]` in `seed.sql` instead of hiding it. The mistake is in our assumptions, not in the code.

**How we checked it:** `SELECT count(*) FROM bed;` returns 1,960. The Q1 check also adds up: free beds + taken beds = 98 for hostel 1.

**Decision: open.** We must choose: change "2,400" in the documents, or change how private rooms are counted. Until then the seed and the documents disagree.

### **Entry 3. A check query that was wrong, not the data (payment amount)**

**Our design thinking:** we store the converted payment amounts (`amount_usd`, `amount_hostel`) so that reports are a plain `SUM`. The price of this design is that stored numbers must agree with each other, so the seed needs a data check for it: the money received, converted back to the hostel currency, should equal `price_paid`.

**Prompt:** same as Entry 2.

**What was wrong in the answer:** the AI wrote that check as "`amount_hostel` must not differ from `price_paid` by more than 1 unit". It returned **6,009 rows**, which looked like a data bug. The data was fine. When a guest pays in another currency (for example MYR), the amount is rounded to cents in that currency. Converted back to the hostel currency (for example VND), the difference is a few units. The check was too strict.

**How we checked it:** we changed the test to a relative one: more than 0.1% of `price_paid`. It returns **0 rows**, so all 6,009 gaps were under 0.1% (rounding only). The test is in `queries.sql` with a comment that explains why.

**What we learned:** when a check fails, first ask whether the check is right, then look at the data.

### **Entry 4. The second query for Q3 gave a different total**

**Our design thinking:** the brief wants every result checked, so each of our 8 questions has a second, different query that must agree. For Q3 (revenue in USD per country) the second query recomputes the total from `payment` and `exchange_rate`.

**Prompt:** same as Entry 2.

**What was wrong in the answer:** the recomputed total was **4,017,069.92**, and Q3 gave **4,017,075.35**. A difference of 5.43 USD. The AI's check rounded once at the end, but the stored column `amount_usd` rounds on every row, so the two totals could never be equal.

**How we checked it:** the check now rounds each row the same way (`round(amount * rate_to_usd, 2)` and then `SUM`). All three numbers are **4,017,075.35**. The check reads `exchange_rate` directly, so it also confirms that the rates stored in `payment` are the table rates.

### **Entry 5. Is the double booking test a real test? (negative control)**

**Our design thinking:** our decision in ADR-001 is that the **database** refuses an overlap, in every code path, with one statement and no application lock. So the test must show exactly that: no `SELECT` first, no lock in the app, only `INSERT`, and several real sessions at the same time.

**Prompt:** same as Entry 2.

**What could go wrong:** our test passed on the first run (16 of 16). A test that always passes proves nothing, and sessions that start one after another do not show a race.

**How we checked it:**
- The test uses separate `psql` processes. In test 1, session A holds an open transaction for 3 seconds, and session B starts 1 second later, waits, then gets error `23P01`. In test 4, 20 sessions wait on an advisory lock and are released at the same instant: **1 gets the bed, 19 get `23P01`**.
- The AI suggested a negative control and we agreed. We copied the database, **dropped the `EXCLUDE` constraint**, and ran the same script. Result: **9 checks failed, all 20 sessions got the same bed, and 192 pairs of bookings overlapped**.
- So the test can fail, and the `EXCLUDE` constraint is what makes it pass. This supports ADR-001.

### **Entry 6. The Google Doc said something that was not true**

**Our design thinking:** the documents must describe the database we really built. We asked for a review of the Doc against `CLAUDE.md` and against a real Postgres. Our payment design stays as decided: store the converted amounts so that reports use a plain `SUM`. What had to change was how we described it.

**Prompt (translated from Thai):**
> Read CLAUDE.md, then try checking the document.

**What was wrong:** the D2 notes said the converted amounts are stored as generated columns so "they can never be wrong". The AI ran the `schema.sql` from the Doc on Postgres 17 and tried a payment with `rate_to_usd` = 0.5 while `exchange_rate` said 0.028 for that day. **The database accepted it.** The foreign key only checks `(currency_code, rate_date)`, not the rate value, so a generated column is only as right as the rates saved with the payment. The AI also found the typo `stay date range` in the DBML (it must be `daterange`) and a leftover `-- Edit test by ChatGPT.` line in `schema.sql`.

**How we fixed and checked it:**
- Doc text changed: the database calculates the amounts but cannot check the saved rates, so the seed takes them from `exchange_rate` with a join and a check query tests them.
- `queries.sql` has data checks for a wrong hostel rate, a wrong paid rate and a wrong rate date. All return **0**.
- The DBML typo and the ChatGPT comment were fixed in the Doc, and the Doc was read again afterwards to confirm.
- Idea not done: a composite foreign key that includes `rate_to_usd` would also stop a wrong paid-currency rate. `hostel_rate_to_usd` would still need the seed and the check query.

---

> To add by the team (real prompts only): how we chose the `EXCLUDE` constraint (ADR-001), the Postgres-only decision (ADR-002), and the payment currency design. Do not write entries for work that was not done.
