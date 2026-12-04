# Data Model: Referral with Extra Quota

## bonuses (extended)

| Column | Type | Rule |
| --- | --- | --- |
| sub | text PK | account |
| until | bigint NOT NULL | Unix seconds; also the period this bonus belongs to |
| stacks | integer NOT NULL DEFAULT 1 | number of +50% grants active until `until` (1-3) |

A row is active while `until > now`. Granting in the same period (`until` unchanged) increments `stacks` up to the
cap; a different `until` starts again at 1.

## accounts (new)

| Column | Type | Rule |
| --- | --- | --- |
| sub | text PK | account |
| created | bigint NOT NULL | first sign-in (Unix seconds); starts the seven-day window |

## referrers (new)

| Column | Type | Rule |
| --- | --- | --- |
| sub | text PK | account that owns the code |
| code | text NOT NULL UNIQUE | six chars from `ABCDEFGHJKMNPQRSTUVWXYZ23456789` |
| created | bigint NOT NULL | when the code was minted |

## referrals (new)

| Column | Type | Rule |
| --- | --- | --- |
| invited | text PK | the account that entered a code; one row ever |
| inviter | text NOT NULL | the code's owner |
| code | text NOT NULL | the code as entered (uppercased) |
| at | bigint NOT NULL | when it was entered |
| rewarded | bigint NOT NULL DEFAULT 0 | when the reward was granted; 0 = still waiting for the first paid period |

Index on `(inviter, rewarded)` for the inviter's stats.

## Quota math

```
budget(tier, stacks)  = quota_usd(tier) * (1 + 0.5 * stacks)
free messages/day     = FREE_MESSAGES_PER_DAY * (1 + 0.5 * stacks)      # 30 -> 45 with one bonus
free speech/day       = unchanged (a cap, not a budget)
inviter stacks/period = at most 3
invitee stacks        = 1, once (one code per account)
```

## API

`GET /referral`

```json
{
  "kode": "ABC234",
  "teman": 2,
  "aktif": 1,
  "bonus": 1,
  "bisa_isi": false,
  "sisa_hari": 0,
  "kode_teman": "ABC234"
}
```

- `teman`: friends who entered my code.
- `aktif`: friends who have started paying (the reward was granted).
- `bonus`: active stacks this period (0-3).
- `bisa_isi`: I may still enter a code (no code yet, inside seven days).
- `sisa_hari`: whole days left in my window (0 once closed).
- `kode_teman`: the friend's code I entered, null when I have not entered one.

`POST /referral/redeem` with `{"kode": "abc234"}` returns the same object on success.

Refusals (code → HTTP): `invalid_referral_code` 400, `own_referral_code` 400, `already_referred` 409,
`referral_expired` 409, `too_many_requests` 429.

`GET /quota` gains `"bonus": 0..3` beside the existing fields.
