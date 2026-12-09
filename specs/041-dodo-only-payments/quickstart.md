# Quickstart: validate Dodo-only payments

## Server (sorarin/server)

- `cargo test --test payments_tests --test tiers_tests` and the unit tests in `services::payments`,
  `actions::payments`: pass; Dodo checkout/webhook tests unchanged.
- `rg -i "xendit|credit_order|CREDIT_PACKS|qris" server/src server/tests README.md`: no matches.
- Start the server with no `XENDIT_*` set: it serves `/payments/options` without `xendit`/`kredit`
  (see [contracts/server-api.md](contracts/server-api.md)); `POST /payments/xendit/webhook` → 404.

## App (sora/app)

- `flutter test test/features/subscription test/features/auth/profile_page_test.dart`: pass.
- `rg -i "xendit|qris|credits_page|CreditsCubit" app/lib app/test`: no matches (finance `kredit` = credit card
  method stays).
- Desktop run: subscribe page in Indonesian and English shows no provider selector, USD prices, and opens the
  Dodo checkout; the profile has no Credits row.
