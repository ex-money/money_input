# TODO

Follow-up work for `ex_money_input`, found in the 0.3.4 release review.

## Open

* [ ] **Localize the "Recents" heading** — the `CurrencyPicker` hook writes the heading in English; render it from the Gettext catalog (a `data-` attribute on the picker) like the other picker strings.

* [ ] **Localize the country names in the picker** — `Money.Input.Components.Flags` holds English country names for `data-country`; read them from `Localize.Territory` in the picker's locale.

## Done

* [x] **Configurable formatter options** — `<.money_input formatter_options={...}>` and `Money.Input.FormatterOptions`, for ex-money/money_input#3. 2026-12-09, unreleased.

* [x] **Update `mix.lock`** — `mix deps.update --all`: localize 1.12.1, ex_money 6.4.0, ecto 3.15.0, phoenix_live_view 1.2.15, plug 1.20.4 and the rest at their latest. 2026-12-09, unreleased.
