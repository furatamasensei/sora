# Data Model: Subscription Tiers

## subscriptions (extended use)

| Column | Rule |
| --- | --- |
| product_id | Names the plan: `sora_bulanan` (Pro), `sora_max`, `sora_ultra`, or the Dodo product configured per plan. An unknown or empty value is Pro. |
| state | `active`/`in_grace_period`/`canceled` before expiry = paid (that product's tier). `on_hold`/`revoked` = locked. Anything else = Free. |

No new column: the plan is read from the product already stored, so existing rows become Pro without a data
migration.

## payment_links (extended)

| Column | Type | Rule |
| --- | --- | --- |
| tier | text NOT NULL DEFAULT 'pro' | The plan the buyer chose; the webhook stores the subscription under that plan's product even when the provider does not echo our product id. |

## daily_usage (new)

| Column | Type | Rule |
| --- | --- | --- |
| sub | text NOT NULL | account |
| day | text NOT NULL | `YYYY-MM-DD` in WIB; the Free day starts and ends at WIB midnight |
| messages | integer NOT NULL DEFAULT 0 | chat messages taken today |
| audio_secs | integer NOT NULL DEFAULT 0 | seconds of speech transcribed today |

Primary key `(sub, day)`. `messages` is incremented by one guarded statement
(`UPDATE … SET messages = messages + 1 WHERE messages < cap`), with an insert that does nothing on conflict for
the day's first message, so two racing chats cannot both take the last one.

## bonuses (new)

| Column | Type | Rule |
| --- | --- | --- |
| sub | text PK | account |
| until | bigint NOT NULL | Unix seconds; the +50% applies while `until > now` |

## Quota math

```
budget(tier)      = QUOTA_USD * price(tier) / price(pro)     # price(pro) = DODO_PLAN_USD (10)
budget(bonus)     = budget(tier) * 1.5
free messages/day = FREE_MESSAGES_PER_DAY (30)   * 1.5 with a bonus
free speech/day   = FREE_AUDIO_MINUTES_PER_DAY (10) minutes (not extended by the bonus: it is a cap, not a budget)
```

## `/quota` response

```json
{
  "aktif": true,
  "persen": 37,
  "reset": "2026-12-31",
  "tingkat": "max",
  "batas_harian": null,
  "model": ["anthropic/claude-haiku-5.5", "anthropic/claude-sonnet-5.5"]
}
```

Free accounts carry `batas_harian: {"sisa": 12, "reset": "2026-12-05"}`; a locked account `aktif: false`.