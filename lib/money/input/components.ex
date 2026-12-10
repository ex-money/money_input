if Code.ensure_loaded?(Phoenix.Component) and
     Code.ensure_loaded?(Gettext.Backend) do
  defmodule Money.Input.Components do
    @moduledoc """
    HEEx components for locale-aware money input.

    Two components ship from this module:

    * `money_input/1` — money input with a fixed currency or an
      embedded `currency_picker/1`.

    * `currency_picker/1` — first-class searchable currency picker
      (flag glyphs, recents in `localStorage`, mobile sheet
      variant, keyboard nav).

    Both render their HTML baseline server-side and degrade
    gracefully when JS is disabled. With the JS hook loaded
    (`priv/static/money_input.js`), they upgrade to live
    formatting and full picker behaviour.

    For a plain *number* input (no currency), use
    [`Localize.Inputs.Number.Components.number_input/1`](https://hexdocs.pm/localize_number_inputs)
    from the sibling `localize_number_inputs` package.

    ## Setup

    Install the AutoNumeric peer dependency:

    ```bash
    npm install autonumeric
    ```

    And add the JS hooks in your `assets/js/app.js`:

    ```javascript
    import AutoNumeric from "autonumeric"
    import Hooks from "ex_money_input"

    Hooks.configure({ AutoNumeric })

    let liveSocket = new LiveSocket("/live", Socket, {
      hooks: { ...Hooks }
    })
    ```

    See `Money.Input` for a full feature overview.

    ## Tolerance of invalid input

    These components sit on the render path and never raise on
    bad input — the page always renders. Specifically:

    * **Unknown `:locale`** — each component validates `:locale`
      once with `Localize.validate_locale/1` and works from the
      resulting `t:Localize.LanguageTag.t/0`. An invalid locale
      renders without locale data: no `data-locale` or separator
      attributes, a blank amount, and the currencies' English
      names in the picker.

    * **Unknown `:default_currency`** (e.g. `:ZZZ`, `:""`,
      `nil`) — falls back to the locale's natural currency.
      Empty strings and the `:""` atom in form-submitted
      `currency` values are explicitly blacklisted by
      `normalize_currency_code/1` so they never reach a
      downstream `Money.Currency` lookup.

    * **Blank or unparseable `value`** — the visible input
      renders empty; the hidden currency carrier stays at
      the default. `Money.Input.Cast.cast/2` returns
      `{:ok, nil}` for blanks and `{:error, _}` for garbage,
      never raises.

    * **JS hook absent** — both components degrade to plain
      HTML form inputs. Live formatting and the picker
      overlay are off; the form still submits a valid
      `%{"amount", "currency"}` map for `Money.Ecto.Composite.Type`.

    * **A `:value`, `:min`, `:max`, `:allowed`, `:preferred` or
      `:current` of an unexpected shape** — a struct value other
      than `Money` or `Decimal` renders a blank amount, a bound
      that is not a number drops its `data-min` / `data-max`
      attribute, and entries of `:allowed` / `:preferred` that
      cannot be currency codes are left out.

    * **Any other attribute of the wrong type** — it is read as if
      it were absent. A class that is not a string or a list of
      strings, and an id, name or placeholder that is not a
      string, are dropped; `:variant` or `:symbol_position`
      outside its values is `:auto`; a `:recents_limit` that is
      not a non-negative integer is 5. A `:form` that is not a
      `Phoenix.HTML.Form` is no form: `money_input/1` names its
      inputs from `:field` (`price[amount]`), or `money` without a
      field, and `currency_picker/1` renders no hidden input
      unless it has a `:name`.

    * **An unknown or invalid `:formatter_options` entry** — it is
      left out of `data-formatter-options`, and the hook uses its
      own setting for it. Options that are not a map or a keyword
      list are left out altogether.

    """

    use Phoenix.Component
    use Localize.Message.Sigils, backend: Money.Input.Gettext

    alias Money.Input.Components.Flags
    alias Money.Input.Currency
    alias Money.Input.FormatterOptions

    @default_recents_limit 5
    @default_field_name "money"
    @symbol_positions [:auto, :prefix, :suffix]
    @variants [:auto, :dropdown, :sheet]

    @doc """
    Locale-aware money input.

    Returns `t:Money.t/0` on form submission. Renders the currency
    symbol as an adornment outside the input — the user only
    types digits and a decimal separator.

    With `currency_picker={true}`, embeds the bundled
    `currency_picker/1` in the symbol-adornment position so the
    user can switch currencies. Currency-aware precision: USD
    accepts 2 decimals, JPY 0, BHD 3.

    ### Arguments

    * `assigns` is the map of attributes listed under
      "Attributes" below.

    ### Returns

    * A `Phoenix.LiveView.Rendered` struct.

    ### Attributes

    * `:default_currency` — the currency used when the form value
      doesn't carry one and the user hasn't (yet) picked one. With
      the picker off this is the only currency the field accepts.
      With the picker on it pre-selects the trigger and acts as
      the fallback when the form value is blank.

    * `:formatter_options` — a map or keyword list of settings for
      the AutoNumeric formatter in the JS hook, such as
      `%{decimal_character_alternative: nil, allow_decimal_padding: true}`,
      or `[show_warnings: false]` to turn off AutoNumeric's console
      warnings. They change how the field behaves while the user types, never
      the separators, grouping, minus sign or decimals, which come
      from the locale and the currency.
      `Money.Input.FormatterOptions` lists the options. An unknown
      option or an invalid value is left out; check them with
      `Money.Input.FormatterOptions.validate/1`.

    ### Examples

        <.money_input form={@form} field={:price} default_currency={:USD} />

        <.money_input
          form={@form}
          field={:price}
          default_currency={:USD}
          currency_picker={true}
          preferred_currencies={[:USD, :EUR, :GBP]}
        />

        <.money_input
          form={@form}
          field={:price}
          default_currency={:USD}
          formatter_options={%{decimal_character_alternative: nil, allow_decimal_padding: true}}
        />

    """
    attr(:form, :any,
      required: true,
      doc:
        "A `Phoenix.HTML.Form`. Anything else renders without a form, naming the inputs from `:field`."
    )

    attr(:field, :atom, required: true)
    attr(:value, :any, default: nil)

    attr(:locale, :any,
      default: nil,
      doc:
        "A locale string, atom or `Localize.LanguageTag`. Defaults to the current locale (`Localize.get_locale/0`)."
    )

    attr(:default_currency, :atom,
      default: nil,
      doc: "The currency used when the form value doesn't carry one. Pre-selects the picker."
    )

    attr(:currency_field, :atom, default: nil)

    attr(:min, :any,
      default: nil,
      doc:
        "The least amount, rendered as `data-min`. The field lets the user type an amount below it, as `2` on the way to `25` with `min={18}`, and never changes it; pass the same bound to `Money.Input.Changeset.validate_money/3` to report it."
    )

    attr(:max, :any,
      default: nil,
      doc:
        "The greatest amount, rendered as `data-max`. The field lets the user type an amount above it and never changes it; pass the same bound to `Money.Input.Changeset.validate_money/3` to report it."
    )

    attr(:align, :atom, default: :right, values: [:left, :right, :center])
    attr(:placeholder, :string, default: nil)
    attr(:symbol_position, :atom, default: :auto, values: @symbol_positions)
    attr(:symbol_kind, :atom, default: :symbol, values: [:symbol, :iso, :narrow, :none])
    attr(:js, :boolean, default: true)

    attr(:formatter_options, :any,
      default: nil,
      doc:
        "A map or keyword list of AutoNumeric settings, listed in `Money.Input.FormatterOptions`. Invalid entries are left out."
    )

    attr(:class, :string, default: nil)
    attr(:input_class, :string, default: nil)
    attr(:symbol_class, :string, default: nil)

    attr(:currency_picker, :boolean, default: false)
    attr(:allowed_currencies, :list, default: nil)
    attr(:preferred_currencies, :list, default: [])
    attr(:rest, :global, include: ~w(disabled readonly required autofocus))

    def money_input(assigns) do
      assigns =
        assigns
        |> coerce_money_input_attributes()
        |> assign_money_field_names()
        |> assign_money_locale()
        |> assign_money_value()
        |> assign_money_locale_data()
        |> assign_symbol_position()

      ~H"""
      <div
        class={["money-input-wrapper", "money-input-money", @class]}
        data-money-input="money"
        data-locale={@locale_data.locale}
        data-currency={@effective_currency && to_string(@effective_currency)}
        data-decimal={@locale_data.decimal}
        data-group={@locale_data.group}
        data-grouping={grouping_attr(@locale_data.grouping)}
        data-number-system={@locale_data.number_system}
        data-minus={@locale_data.minus_sign}
        data-iso-digits={@locale_data.iso_digits}
        data-symbol-position={@symbol_position}
        data-min={value_attr(@min)}
        data-max={value_attr(@max)}
        data-formatter-options={FormatterOptions.encode(@formatter_options)}
        phx-hook={@js && "MoneyInput"}
        id={"#{@amount_id}-wrapper"}
      >
        <.money_adornment
          :if={@symbol_position == :prefix}
          symbol={@locale_data.symbol}
          symbol_class={@symbol_class}
          currency_picker={@currency_picker}
          currency={@effective_currency}
          locale={@language_tag || @locale}
          allowed_currencies={@allowed_currencies}
          preferred_currencies={@preferred_currencies}
          currency_name={@currency_name}
          currency_id={@currency_id}
          id={"#{@amount_id}-symbol"}
        />
        <input
          type="text"
          inputmode="decimal"
          name={@amount_name}
          id={@amount_id}
          value={@formatted_value}
          data-amount={@canonical_amount}
          class={["money-input-field", text_align_class(@align), @input_class]}
          autocomplete="off"
          dir="ltr"
          placeholder={@placeholder}
          aria-describedby={"#{@amount_id}-currency-name"}
          {@rest}
        />
        <%!-- When the picker is off, the currency travels alongside
              the amount as a hidden sibling. The server receives
              `params[field] = %{"amount" => ..., "currency" => ...}`
              either way, so `Money.Ecto.Composite.Type` and
              `Money.Input.Changeset.cast_money/3` cast in one step. --%>
        <input
          :if={!@currency_picker}
          type="hidden"
          name={@currency_name}
          id={@currency_id}
          value={@effective_currency && to_string(@effective_currency)}
        />
        <.money_adornment
          :if={@symbol_position == :suffix}
          symbol={@locale_data.symbol}
          symbol_class={@symbol_class}
          currency_picker={@currency_picker}
          currency={@effective_currency}
          locale={@language_tag || @locale}
          allowed_currencies={@allowed_currencies}
          preferred_currencies={@preferred_currencies}
          currency_name={@currency_name}
          currency_id={@currency_id}
          id={"#{@amount_id}-symbol"}
        />
        <span id={"#{@amount_id}-currency-name"} class="sr-only">
          {currency_name(@locale_data.currency, @language_tag)}
        </span>
      </div>
      """
    end

    attr(:symbol, :string, default: nil)
    attr(:symbol_class, :string, default: nil)
    attr(:currency_picker, :boolean, default: false)
    attr(:currency, :atom, default: nil)
    attr(:locale, :any, default: nil)
    attr(:allowed_currencies, :list, default: nil)
    attr(:preferred_currencies, :list, default: [])
    attr(:currency_name, :string, default: nil)
    attr(:currency_id, :string, default: nil)
    attr(:id, :string, required: true)

    defp money_adornment(assigns) do
      ~H"""
      <%= if @currency_picker do %>
        <.currency_picker
          name={@currency_name}
          input_id={@currency_id}
          current={@currency}
          allowed={@allowed_currencies}
          preferred={@preferred_currencies}
          locale={@locale}
          id={@id}
          class={Enum.join(["money-input-symbol", @symbol_class || ""], " ")}
        />
      <% else %>
        <span
          class={["money-input-symbol", @symbol_class]}
          aria-hidden="true"
        >{@symbol}</span>
      <% end %>
      """
    end

    @doc """
    First-class searchable currency picker.

    Renders as a trigger button (flag + ISO code). Clicking opens
    an overlay with a search input, recent selections (persisted
    in `localStorage`), pinned preferred currencies, and the full
    sorted currency list. On mobile, the overlay becomes a
    full-screen sheet.

    ### Arguments

    * `assigns` is the map of attributes listed under
      "Attributes" below.

    ### Returns

    * A `Phoenix.LiveView.Rendered` struct.

    ### Examples

        <.currency_picker
          form={@form}
          field={:currency}
          current={:USD}
          preferred={[:USD, :EUR, :GBP, :JPY]}
        />

    """
    attr(:form, :any, default: nil, doc: "A `Phoenix.HTML.Form`. Anything else is no form.")
    attr(:field, :atom, default: nil)

    attr(:name, :string,
      default: nil,
      doc:
        "Explicit hidden-input name. Overrides form+field. Used by `money_input/1` to inject a nested name like `price[currency]`."
    )

    attr(:input_id, :string,
      default: nil,
      doc: "Explicit id for the hidden value input."
    )

    attr(:current, :atom, required: true)
    attr(:allowed, :list, default: nil)
    attr(:preferred, :list, default: [])
    attr(:recents_limit, :integer, default: @default_recents_limit)

    attr(:locale, :any,
      default: nil,
      doc:
        "A locale string, atom or `Localize.LanguageTag`. Defaults to the current locale (`Localize.get_locale/0`)."
    )

    attr(:variant, :atom, default: :auto, values: @variants)
    attr(:id, :string, default: nil)
    attr(:class, :string, default: nil)
    attr(:button_class, :string, default: nil)
    attr(:overlay_class, :string, default: nil)
    attr(:row_class, :string, default: nil)

    def currency_picker(assigns) do
      assigns =
        assigns
        |> coerce_picker_attributes()
        |> assign_picker()

      ~H"""
      <div
        class={["currency-picker", @class]}
        id={@id}
        data-currency-picker
        data-locale={@locale_id}
        data-current={@current_code}
        data-variant={to_string(@variant)}
        data-recents-limit={@recents_limit}
        data-preferred={Enum.map_join(@preferred, ",", &currency_code_string/1)}
        phx-hook="CurrencyPicker"
      >
        <button
          type="button"
          class={["currency-picker-trigger", @button_class]}
          data-currency-picker-trigger
          aria-haspopup="listbox"
          aria-expanded="false"
        >
          <span class="currency-picker-flag" aria-hidden="true">{flag_for(@current)}</span>
          <span class="currency-picker-code">{@current_code}</span>
          <span class="currency-picker-caret" aria-hidden="true">▾</span>
        </button>
        <%= if @hidden_name do %>
          <input
            type="hidden"
            name={@hidden_name}
            id={@hidden_id}
            value={@current_code}
            data-currency-picker-value
          />
        <% end %>
        <div
          class={["currency-picker-overlay", @overlay_class]}
          data-currency-picker-overlay
          role="dialog"
          aria-label={~t"Choose currency"}
          hidden
        >
          <div class="currency-picker-search-row">
            <input
              type="search"
              class="currency-picker-search"
              data-currency-picker-search
              placeholder={~t"Search code, name, country, symbol…"}
              aria-label={~t"Filter currencies"}
            />
            <button
              type="button"
              class="currency-picker-close"
              data-currency-picker-close
              aria-label={~t"Close currency picker"}
            >×</button>
          </div>
          <ul class="currency-picker-list" role="listbox" data-currency-picker-list>
            <%= for {section_label, rows} <- @sections do %>
              <%= if match?([_ | _], rows) do %>
                <li class="currency-picker-section" role="presentation">{section_label}</li>
                <%= for row <- rows do %>
                  <li
                    class={["currency-picker-row", @row_class]}
                    role="option"
                    tabindex="-1"
                    data-currency-picker-row
                    data-code={row.code}
                    data-name={row.name}
                    data-country={row.country}
                    data-symbol={row.symbol}
                    data-iso-digits={row.iso_digits}
                    aria-selected={row.code == @current_code && "true"}
                  >
                    <span class="currency-picker-flag" aria-hidden="true">{row.flag}</span>
                    <span class="currency-picker-row-code">{row.code}</span>
                    <span class="currency-picker-row-name">{row.name}</span>
                    <span class="currency-picker-row-symbol">{row.symbol}</span>
                  </li>
                <% end %>
              <% end %>
            <% end %>
            <li class="currency-picker-empty" data-currency-picker-empty hidden>{~t"No matches"}</li>
          </ul>
        </div>
      </div>
      """
    end

    # ── Internal: shared assigns ──────────────────────────────

    # Validate the locale once, before anything formats with it,
    # and work from the tag from then on. The input's value and
    # its `data-decimal` / `data-group` attributes must come from
    # the same locale, or the JS hook reads the number with the
    # wrong separators. `:locale` keeps the caller's value.
    defp assign_money_locale(assigns) do
      assign(assigns, :language_tag, validated_locale(assigns.locale))
    end

    # The one place a caller-supplied locale is validated. `nil`
    # means the current locale, which is already a validated tag
    # (`Localize.validate_locale(nil)` would mean `en`). An
    # invalid locale becomes `nil`, and the components render
    # without locale data rather than raising.
    defp validated_locale(nil) do
      Localize.get_locale()
    end

    defp validated_locale(locale) do
      case Localize.validate_locale(locale) do
        {:ok, language_tag} -> language_tag
        {:error, _} -> nil
      end
    end

    defp assign_money_value(assigns) do
      explicit = assigns.value
      form_value = form_field_value(assigns.form, assigns.field)
      raw = explicit || form_value

      {amount, currency_from_value} = extract_amount_and_currency(raw)

      effective_currency =
        currency_from_value || normalize_currency_code(assigns.default_currency)

      {formatted, canonical} = format_amount(amount, effective_currency, assigns.language_tag)

      assigns
      |> assign(:formatted_value, formatted)
      |> assign(:canonical_amount, canonical)
      |> assign(:effective_currency, effective_currency)
    end

    # Format the amount portion only (no currency symbol) for the
    # input's `value` attribute, and return the plain decimal
    # string (`"1234.56"`) for its `data-amount` attribute.
    #
    # The symbol is rendered as a separate adornment outside the
    # input. `Money.to_string/2` with `currency_symbol: :none`
    # does the locale-correct rendering — separators, spacing,
    # direction marks and currency-aware fractional digits
    # (JPY 0, USD 2, BHD 3), never rounding an amount stored with
    # more.
    #
    # The JS hook starts AutoNumeric from `data-amount`, never
    # from the formatted text: AutoNumeric cannot parse direction
    # marks (`ar`, `he`, `fa`) and reads a grouped integer such
    # as `"1.234"` as 1.234.
    #
    # `Money.new/3` itself needs the locale to parse a
    # locale-formatted amount string (Path A fallback path) —
    # without it, `"1.234,56"` is read as `"1.23456"`.
    #
    # An unparseable amount (non-empty garbage like "abc") or a
    # locale that cannot format renders as blank rather than
    # crashing the page.
    defp format_amount(nil, _currency, _locale) do
      {"", nil}
    end

    defp format_amount("", _currency, _locale) do
      {"", nil}
    end

    defp format_amount(_amount, nil, _locale) do
      {"", nil}
    end

    defp format_amount(_amount, _currency, nil) do
      {"", nil}
    end

    defp format_amount(amount, currency, language_tag) do
      case Money.new(currency, amount, locale: language_tag) do
        %Money{} = money -> format_money(money, language_tag)
        {:error, _} -> {"", nil}
      end
    end

    defp format_money(money, language_tag) do
      options = [locale: language_tag, currency_symbol: :none] ++ fraction_digit_options(money)

      case Money.to_string(money, options) do
        {:ok, formatted} -> {formatted, Decimal.to_string(money.amount, :normal)}
        {:error, _} -> {"", nil}
      end
    end

    # The currency's digits stay the minimum (USD "100.00", JPY
    # "1,234"), but an amount stored with more is written with all
    # of them ("1.2345") instead of rounded, so saving the form
    # unchanged does not change it and the validator can report the
    # extra digits. Trailing zeros past the minimum are dropped.
    defp fraction_digit_options(%Money{currency: code, amount: amount}) do
      case Money.Currency.currency_for_code(code) do
        {:ok, %{digits: digits}} when is_integer(digits) ->
          [max_fractional_digits: max(digits, fraction_digits(amount))]

        _other ->
          []
      end
    end

    defp fraction_digits(%Decimal{coef: coef, exp: exp}) when is_integer(coef) do
      max(0, -exp)
    end

    defp fraction_digits(_amount) do
      0
    end

    # money_input receives values in four shapes; we normalise to
    # `{amount, currency}` so the rest of the render path doesn't
    # have to branch. Any other struct (a `Date`, say) has no
    # amount, and is read with `Map.get/2` rather than Access,
    # which a struct does not implement.
    defp extract_amount_and_currency(nil) do
      {nil, nil}
    end

    defp extract_amount_and_currency("") do
      {nil, nil}
    end

    defp extract_amount_and_currency(%Money{amount: amount, currency: currency}) do
      {amount, currency}
    end

    defp extract_amount_and_currency(%Decimal{} = amount) do
      {amount, nil}
    end

    defp extract_amount_and_currency(amount) when is_integer(amount) or is_float(amount) do
      {amount, nil}
    end

    defp extract_amount_and_currency(%_struct{}) do
      {nil, nil}
    end

    defp extract_amount_and_currency(%{} = map) do
      amount = Map.get(map, "amount") || Map.get(map, :amount)
      currency = normalize_currency_code(Map.get(map, "currency") || Map.get(map, :currency))

      {amount, currency}
    end

    defp extract_amount_and_currency(value) when is_binary(value) do
      {value, nil}
    end

    defp extract_amount_and_currency(_value) do
      {nil, nil}
    end

    defp normalize_currency_code(nil) do
      nil
    end

    defp normalize_currency_code(:"") do
      nil
    end

    defp normalize_currency_code("") do
      nil
    end

    defp normalize_currency_code(code) when is_atom(code) do
      code
    end

    defp normalize_currency_code(code) when is_binary(code) do
      String.to_existing_atom(String.upcase(code))
    rescue
      ArgumentError -> nil
    end

    defp normalize_currency_code(_code) do
      nil
    end

    defp assign_money_field_names(assigns) do
      {base_name, base_id} = field_name_and_id(assigns.form, assigns.field)

      assigns
      |> assign(:amount_name, "#{base_name}[amount]")
      |> assign(:currency_name, "#{base_name}[currency]")
      |> assign(:amount_id, "#{base_id}_amount")
      |> assign(:currency_id, "#{base_id}_currency")
      |> assign_new(:placeholder, fn -> nil end)
      |> assign_new(:class, fn -> nil end)
      |> assign_new(:input_class, fn -> nil end)
      |> assign_new(:symbol_class, fn -> nil end)
    end

    # Without a form the inputs are named from `:field` alone, and
    # without a field either from `"money"`, so they still submit.
    defp field_name_and_id(%Phoenix.HTML.Form{} = form, field) when not is_nil(field) do
      field_struct = form[field]
      {field_struct.name, field_struct.id}
    end

    defp field_name_and_id(_form, nil) do
      {@default_field_name, @default_field_name}
    end

    defp field_name_and_id(_form, field) do
      {to_string(field), to_string(field)}
    end

    defp form_field_value(%Phoenix.HTML.Form{} = form, field) when not is_nil(field) do
      form[field].value
    end

    defp form_field_value(_form, _field) do
      nil
    end

    # ── Internal: attribute coercion ──────────────────────────

    # Render-path code never raises on what a caller passes, so an
    # attribute of the wrong type is read as if it were absent: a
    # class that is not a string or a list of strings, and an id,
    # name or placeholder that is not a string, are dropped; an atom
    # outside its `values` takes its default; a `:recents_limit` that
    # is not a non-negative integer is the default limit; a `:form`
    # that is not a `Phoenix.HTML.Form` is no form; and a `:field`
    # that is not an atom or a non-empty string is no field.
    defp coerce_money_input_attributes(assigns) do
      assigns
      |> assign(:form, coerce_form(assigns[:form]))
      |> assign(:field, coerce_field(assigns[:field]))
      |> assign(:class, coerce_class(assigns[:class]))
      |> assign(:input_class, coerce_class(assigns[:input_class]))
      |> assign(:symbol_class, coerce_class(assigns[:symbol_class]))
      |> assign(:placeholder, coerce_string(assigns[:placeholder]))
      |> assign(
        :symbol_position,
        coerce_member(assigns[:symbol_position], @symbol_positions, :auto)
      )
    end

    defp coerce_picker_attributes(assigns) do
      assigns
      |> assign(:form, coerce_form(assigns[:form]))
      |> assign(:field, coerce_field(assigns[:field]))
      |> assign(:name, coerce_string(assigns[:name]))
      |> assign(:input_id, coerce_string(assigns[:input_id]))
      |> assign(:id, coerce_string(assigns[:id]))
      |> assign(:class, coerce_class(assigns[:class]))
      |> assign(:button_class, coerce_class(assigns[:button_class]))
      |> assign(:overlay_class, coerce_class(assigns[:overlay_class]))
      |> assign(:row_class, coerce_class(assigns[:row_class]))
      |> assign(:variant, coerce_member(assigns[:variant], @variants, :auto))
      |> assign(:recents_limit, coerce_recents_limit(assigns[:recents_limit]))
    end

    defp coerce_form(%Phoenix.HTML.Form{} = form) do
      form
    end

    defp coerce_form(_form) do
      nil
    end

    defp coerce_field(field) when is_atom(field) do
      field
    end

    defp coerce_field(field) when is_binary(field) and field != "" do
      field
    end

    defp coerce_field(_field) do
      nil
    end

    defp coerce_class(class) when is_binary(class) do
      class
    end

    defp coerce_class(classes) when is_list(classes) do
      classes
      |> Enum.filter(&is_binary/1)
      |> join_classes()
    end

    defp coerce_class(_class) do
      nil
    end

    defp join_classes([]) do
      nil
    end

    defp join_classes([_ | _] = classes) do
      Enum.join(classes, " ")
    end

    defp coerce_string(value) when is_binary(value) do
      value
    end

    defp coerce_string(_value) do
      nil
    end

    defp coerce_member(value, members, default) do
      if value in members do
        value
      else
        default
      end
    end

    defp coerce_recents_limit(limit) when is_integer(limit) and limit >= 0 do
      limit
    end

    defp coerce_recents_limit(_limit) do
      @default_recents_limit
    end

    defp assign_money_locale_data(assigns) do
      locale_data =
        money_locale_data(
          assigns.language_tag,
          assigns.effective_currency,
          assigns.symbol_kind
        )

      assign(assigns, :locale_data, locale_data)
    end

    # Components are render-path code — they MUST NOT raise on
    # invalid input. An invalid locale (`nil` tag) has no locale
    # data. If the caller-supplied currency isn't recognised
    # (unknown ISO code, empty picker carrier, etc.), fall back
    # to the locale's natural currency.
    #
    # The last resort is an empty `Money.Input.Currency` struct rather than a
    # bare `%{}`, which would crash `@locale_data.decimal` reads
    # with `KeyError`: every read resolves to `nil` and Phoenix
    # omits the attribute.
    defp money_locale_data(nil, _currency, _symbol_kind) do
      struct!(Currency, [])
    end

    defp money_locale_data(language_tag, currency, symbol_kind) do
      case Currency.currency_for_locale(language_tag,
             currency: currency,
             symbol_kind: symbol_kind
           ) do
        {:ok, data} -> data
        {:error, _} -> natural_currency_data(language_tag, symbol_kind)
      end
    end

    defp natural_currency_data(language_tag, symbol_kind) do
      case Currency.currency_for_locale(language_tag, symbol_kind: symbol_kind) do
        {:ok, data} ->
          data

        {:error, _} ->
          struct!(Currency, locale: language_tag.matched_locale_id, language_tag: language_tag)
      end
    end

    defp assign_symbol_position(assigns) do
      position =
        if assigns.symbol_position == :auto do
          assigns.locale_data.symbol_position || :prefix
        else
          assigns.symbol_position
        end

      assign(assigns, :symbol_position, position)
    end

    defp assign_picker(assigns) do
      # Coerce a non-list `:allowed` or `:preferred` (`nil`, a
      # bare atom, etc.) so the `Enum` calls downstream never
      # crash on a typo'd attr, and keep only entries that can be
      # currency codes so the template can write each one out.
      allowed = currency_codes(assigns.allowed, curated_currencies())
      preferred = currency_codes(assigns.preferred, [])
      language_tag = validated_locale(assigns.locale)

      id = assigns[:id] || "currency-picker-#{System.unique_integer([:positive])}"
      {hidden_name, hidden_id} = picker_hidden(assigns, id)

      assigns
      |> assign(:sections, picker_sections(preferred, allowed, language_tag))
      |> assign(:locale_id, matched_locale_id(language_tag))
      |> assign(:current_code, currency_code_string(assigns.current))
      # Write back the coerced list so the template's
      # `@preferred` reads the safe value, not the raw attr.
      |> assign(:preferred, preferred)
      |> assign(:allowed, allowed)
      |> assign(:id, id)
      |> assign(:hidden_name, hidden_name)
      |> assign(:hidden_id, hidden_id)
      |> assign_new(:class, fn -> nil end)
      |> assign_new(:button_class, fn -> nil end)
      |> assign_new(:overlay_class, fn -> nil end)
      |> assign_new(:row_class, fn -> nil end)
    end

    defp currency_codes(codes, _default) when is_list(codes) do
      Enum.filter(codes, &(is_atom(&1) or is_binary(&1)))
    end

    defp currency_codes(_codes, default) do
      default
    end

    # A currency code as the picker writes it: `:USD` and `"USD"`
    # are `"USD"`, and anything that is not a code is blank.
    defp currency_code_string(code) when is_atom(code) or is_binary(code) do
      to_string(code)
    end

    defp currency_code_string(_code) do
      ""
    end

    # An invalid locale (`nil` tag) renders no `data-locale`.
    defp matched_locale_id(nil) do
      nil
    end

    defp matched_locale_id(%Localize.LanguageTag{matched_locale_id: matched_locale_id}) do
      matched_locale_id
    end

    defp picker_sections(preferred, allowed, language_tag) do
      preferred_rows =
        preferred
        |> Enum.map(&currency_row(&1, language_tag))
        |> Enum.reject(&is_nil/1)

      all_rows =
        allowed
        |> Enum.reject(&(&1 in preferred))
        |> Enum.map(&currency_row(&1, language_tag))
        |> Enum.reject(&is_nil/1)
        |> Enum.sort_by(& &1.name)

      [
        {~t"Preferred", preferred_rows},
        {~t"All currencies", all_rows}
      ]
    end

    # The hidden value input is named via three priority levels:
    # 1) an explicit `name=` attr (used when embedded in money_input
    #    to inject a nested name like `price[currency]`),
    # 2) a form+field pair (standalone use),
    # 3) nothing — the picker is purely client-side state.
    defp picker_hidden(assigns, id) do
      case {assigns[:name], assigns[:form], assigns[:field]} do
        {explicit, _, _} when is_binary(explicit) ->
          {explicit, assigns[:input_id] || "#{id}-value"}

        {_, form, field} when not is_nil(form) and not is_nil(field) ->
          {Phoenix.HTML.Form.input_name(form, field), "#{id}-value"}

        _ ->
          {nil, nil}
      end
    end

    defp currency_row(code, language_tag) do
      case Money.Currency.currency_for_code(code) do
        {:ok, currency} ->
          %{
            code: to_string(code),
            name: localized_currency_name(code, currency, language_tag),
            country: Flags.country_for(code) || "",
            symbol: currency.symbol,
            flag: flag_for(code),
            iso_digits: currency.iso_digits
          }

        _ ->
          nil
      end
    end

    # CLDR display names for currencies vary by locale (e.g. "Euro"
    # in en, "Euro" in de, "ユーロ" in ja, "يورو" in ar). Fall
    # back to the struct's English `:name` if the locale lookup
    # doesn't carry this currency, or the locale is invalid
    # (`nil` tag).
    defp localized_currency_name(_code, fallback, nil) do
      to_string(fallback.name)
    end

    defp localized_currency_name(code, fallback, language_tag) do
      case Localize.Currency.display_name(code, locale: language_tag) do
        {:ok, name} -> name
        {:error, _} -> to_string(fallback.name)
      end
    end

    defp curated_currencies do
      ~w(USD EUR GBP JPY CHF CAD AUD NZD CNY HKD SGD KRW INR BRL MXN ZAR
         SEK NOK DKK PLN CZK HUF RON TRY RUB ILS AED SAR EGP THB IDR PHP
         MYR VND TWD UAH ARS COP PEN CLP PKR BDT NGN KES KZT MAD CHF BHD KWD)a
      |> Enum.uniq()
    end

    # `:min` / `:max` as a plain number for `data-min` /
    # `data-max`. The component is render-path code, so a value
    # that is not a number (`min={%{}}`, a list, an atom) drops
    # the attribute rather than crashing the page.
    defp value_attr(value) when is_binary(value) or is_number(value) do
      to_string(value)
    end

    defp value_attr(%Decimal{} = value) do
      Decimal.to_string(value, :normal)
    end

    defp value_attr(%Money{amount: %Decimal{} = amount}) do
      Decimal.to_string(amount, :normal)
    end

    defp value_attr(_value) do
      nil
    end

    # The digit grouping as "first,rest" ("3,2" for 12,34,567),
    # which the hook maps to AutoNumeric's group spacing.
    defp grouping_attr(%{first: first, rest: rest}) do
      "#{first},#{rest}"
    end

    defp grouping_attr(_grouping) do
      nil
    end

    defp text_align_class(:left) do
      "text-left"
    end

    defp text_align_class(:center) do
      "text-center"
    end

    defp text_align_class(_align) do
      "text-right"
    end

    # Used by the input's sr-only currency-name span. Prefers the
    # CLDR display name for the active locale; falls back to the
    # struct's English `:name` field if the CLDR lookup misses.
    defp currency_name(nil, _language_tag) do
      ""
    end

    defp currency_name(%{code: code, name: fallback}, language_tag) when not is_nil(code) do
      localized_currency_name(code, %{name: fallback}, language_tag)
    end

    defp currency_name(%{name: name}, _language_tag) when is_binary(name) do
      name
    end

    defp currency_name(_currency, _language_tag) do
      ""
    end

    defp flag_for(code) when is_atom(code) do
      Flags.flag_for(code)
    end

    defp flag_for(_code) do
      "🏳"
    end
  end
end
