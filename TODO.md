# TODO

Follow-up work for `ex_money_input`, found in the 0.3.4 release review.

## Open

* [ ] **Update `mix.lock` once Localize 1.12 is on hex** — run `mix deps.update localize ecto phoenix phoenix_live_view plug plug_crypto` and commit the lock. The committed lock pins localize 1.8.0, below the `~> 1.12` requirement, and versions of the other five that carry security advisories.

* [ ] **Localize the "Recents" heading** — the `CurrencyPicker` hook writes the heading in English; render it from the Gettext catalog (a `data-` attribute on the picker) like the other picker strings.

* [ ] **Localize the country names in the picker** — `Money.Input.Components.Flags` holds English country names for `data-country`; read them from `Localize.Territory` in the picker's locale.
