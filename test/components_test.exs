defmodule Money.Input.ComponentsTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest

  alias Money.Input.Components

  describe "money_input/1" do
    test "renders prefix symbol for en-US" do
      html =
        render_component(&Components.money_input/1, money_assigns(:price, default_currency: :USD))

      assert html =~ ~s(data-currency="USD")
      assert html =~ ~s(data-iso-digits="2")
      assert html =~ ~s(data-symbol-position="prefix")
      assert html =~ ~s($</span>)
    end

    test "renders a stored amount with all its digits, never rounded" do
      cases = [
        {Money.new(:USD, "1.2345"), "en", "1.2345", "1.2345"},
        {Money.new(:JPY, "1234.5"), "ja", "1,234.5", "1234.5"},
        {Money.new(:BHD, "1.23456"), "en", "1.23456", "1.23456"},
        {Money.new(:EUR, "1234.5678"), "de", "1.234,5678", "1234.5678"},
        {Money.new(:COP, "1234.5"), "en", "1,234.5", "1234.5"},
        {Money.new(:USD, "1234.5"), "en", "1,234.50", "1234.5"},
        {Money.new(:USD, "1.2300"), "en", "1.23", "1.2300"},
        {Money.new(:USD, "100"), "en", "100.00", "100"},
        {Money.new(:JPY, "1234"), "ja", "1,234", "1234"},
        {Money.new(:COP, "1234"), "en", "1,234", "1234"}
      ]

      for {money, locale, formatted, amount} <- cases do
        form = Phoenix.HTML.FormData.to_form(%{"price" => money}, as: :demo)
        assigns = %{form: form, field: :price, locale: locale}
        html = render_component(&Components.money_input/1, assigns)
        context = "#{inspect(money)} #{locale}"

        assert html =~ ~s(value="#{formatted}"), context
        assert html =~ ~s(data-amount="#{amount}"), context
      end
    end

    test "renders the digit grouping the amount is written with" do
      cases = [
        {"en", :USD, "3,3"},
        {"hi", :INR, "3,2"},
        {"bn", :INR, "3,2"},
        {"en-IN", :INR, "3,3"},
        {"tok", :USD, "2,2"}
      ]

      for {locale, currency, grouping} <- cases do
        html =
          render_component(
            &Components.money_input/1,
            money_assigns(:price, default_currency: currency, locale: locale)
          )

        assert html =~ ~s(data-grouping="#{grouping}"), locale
      end
    end

    test "renders the symbol and iso digits of a currency the locale does not list" do
      html =
        render_component(
          &Components.money_input/1,
          money_assigns(:price, default_currency: :BHD, locale: "az-Cyrl")
        )

      assert html =~ ~s(data-currency="BHD")
      assert html =~ ~s(data-iso-digits="3")
      assert html =~ "BHD</span>"
    end

    test "renders the separators a currency amount is written with" do
      for {locale, currency, formatted, decimal, group} <- [
            {"de-AT", :EUR, "1.234.567,89", ",", "."},
            {"fr-CH", :CHF, "1'234'567.89", ".", "'"}
          ] do
        html =
          render_component(&Components.money_input/1, %{
            form: money_form(Money.new(currency, "1234567.89")),
            field: :price,
            locale: locale
          })

        decoded = String.replace(html, "&#39;", "'")
        assert decoded =~ ~s(data-decimal="#{decimal}"), locale
        assert decoded =~ ~s(data-group="#{group}"), locale
        assert decoded =~ ~s(value="#{formatted}"), locale
      end
    end

    test "omits phx-hook when :js is false" do
      html =
        render_component(
          &Components.money_input/1,
          money_assigns(:price, default_currency: :USD, js: false)
        )

      refute html =~ "phx-hook"
    end

    test "writes a Money or Decimal bound as its plain amount" do
      html =
        render_component(
          &Components.money_input/1,
          money_assigns(:price,
            default_currency: :USD,
            min: Money.new(:USD, "0.01"),
            max: Decimal.new("9999")
          )
        )

      assert html =~ ~s(data-min="0.01")
      assert html =~ ~s(data-max="9999")
    end

    test "renders suffix symbol for de" do
      html =
        render_component(
          &Components.money_input/1,
          money_assigns(:price, default_currency: :EUR, locale: "de")
        )

      assert html =~ ~s(data-symbol-position="suffix")
      # Euro symbol rendered on the right side
      assert html =~ "€</span>"
    end

    test "JPY has zero iso digits" do
      html =
        render_component(
          &Components.money_input/1,
          money_assigns(:price, default_currency: :JPY, locale: "ja")
        )

      assert html =~ ~s(data-iso-digits="0")
    end

    test "embeds currency picker when currency_picker is true" do
      html =
        render_component(
          &Components.money_input/1,
          money_assigns(:price, default_currency: :USD, currency_picker: true)
        )

      assert html =~ ~s(data-currency-picker)
      assert html =~ ~s(phx-hook="CurrencyPicker")
    end

    test "renders the canonical (no_symbol) value in the input" do
      html =
        render_component(&Components.money_input/1, money_assigns(:price, default_currency: :USD))

      # The form data has "1234.56" canonical; the rendered value
      # should be the locale-formatted number portion (no $ inside
      # the input — the $ is the adornment).
      assert html =~ ~s(value="1,234.56")
      refute html =~ ~s(value="$1,234.56")
    end

    test "amount and currency are submitted as nested fields" do
      html =
        render_component(&Components.money_input/1, money_assigns(:price, default_currency: :USD))

      assert html =~ ~s(name="demo[price][amount]")
      assert html =~ ~s(name="demo[price][currency]")
    end

    test "hidden currency input is present even with fixed currency (no picker)" do
      html =
        render_component(&Components.money_input/1, money_assigns(:price, default_currency: :EUR))

      # Hidden currency input — picker off, fixed currency. Server
      # still receives both keys, so Money.Ecto.Composite.Type
      # casts in one step.
      assert html =~ ~r/type="hidden"[^>]*name="demo\[price\]\[currency\]"[^>]*value="EUR"/
    end

    test "embedded picker uses the nested currency name" do
      html =
        render_component(
          &Components.money_input/1,
          money_assigns(:price, default_currency: :USD, currency_picker: true)
        )

      # Picker's hidden value input replaces the standalone one,
      # using the same nested name.
      assert html =~ ~s(name="demo[price][currency]")
      assert html =~ ~s(data-currency-picker-value)
    end

    test "extracts amount and currency from a Money.t value" do
      form =
        Phoenix.HTML.FormData.to_form(%{"price" => Money.new(:JPY, "12345")}, as: :demo)

      html =
        render_component(&Components.money_input/1, %{
          form: form,
          field: :price,
          locale: "ja"
        })

      assert html =~ ~s(data-currency="JPY")
      assert html =~ ~s(data-iso-digits="0")
      # JPY: 0 fractional digits, so "12345" not "12,345.00"
      assert html =~ ~s(value="12,345")
    end

    test "extracts amount and currency from a nested-map value" do
      form =
        Phoenix.HTML.FormData.to_form(
          %{"price" => %{"amount" => "9876.54", "currency" => "GBP"}},
          as: :demo
        )

      html =
        render_component(&Components.money_input/1, %{
          form: form,
          field: :price,
          locale: "en"
        })

      assert html =~ ~s(data-currency="GBP")
      assert html =~ ~s(value="9,876.54")
    end

    test "formats the value in the process locale when no :locale is given" do
      {:ok, _} = Localize.put_locale("de")

      html =
        render_component(&Components.money_input/1, %{
          form: money_form(Money.new(:EUR, Decimal.new("1234.56"))),
          field: :price
        })

      # The value and the separators handed to the JS hook must
      # come from the same locale.
      assert html =~ ~s(data-decimal=",")
      assert html =~ ~s(data-group=".")
      assert amount_input(html) =~ ~s(value="1.234,56")
    end

    test "renders the plain amount as data-amount" do
      cases = [
        {Money.new(:USD, Decimal.new("1234.56")), "en", "1,234.56", "1234.56"},
        {Money.new(:JPY, Decimal.new("1234")), "de", "1.234", "1234"},
        {Money.new(:EUR, Decimal.new("1234.56")), "ar", "‏1,234.56", "1234.56"},
        {Money.new(:EUR, Decimal.new("-1234.5")), "fr", "-1 234,50", "-1234.5"},
        {%{"amount" => "1.234,56", "currency" => "EUR"}, "de", "1.234,56", "1234.56"}
      ]

      for {value, locale, formatted, canonical} <- cases do
        html =
          render_component(&Components.money_input/1, %{
            form: money_form(value),
            field: :price,
            locale: locale
          })

        input = amount_input(html)
        context = "value=#{inspect(value)} locale=#{locale}"
        assert input =~ ~s(value="#{formatted}"), context
        assert input =~ ~s(data-amount="#{canonical}"), context
      end
    end

    test "omits data-amount when there is no usable amount" do
      for value <- [nil, "", %{"amount" => "garbage", "currency" => "EUR"}] do
        html =
          render_component(&Components.money_input/1, %{
            form: money_form(value),
            field: :price,
            locale: "en",
            default_currency: :EUR
          })

        refute amount_input(html) =~ "data-amount", "value=#{inspect(value)}"
      end
    end

    test "renders no data-formatter-options without :formatter_options" do
      html =
        render_component(&Components.money_input/1, money_assigns(:price, default_currency: :USD))

      refute html =~ "data-formatter-options"
    end

    test "renders :formatter_options as AutoNumeric's options" do
      for options <- [
            [decimal_character_alternative: nil, allow_decimal_padding: true],
            %{decimal_character_alternative: false, allow_decimal_padding: true}
          ] do
        html =
          render_component(
            &Components.money_input/1,
            money_assigns(:price,
              default_currency: :DKK,
              locale: "da",
              formatter_options: options
            )
          )

        assert formatter_options(html) == %{
                 "allowDecimalPadding" => true,
                 "decimalCharacterAlternative" => :null
               }

        # The locale's separators are unchanged.
        assert html =~ ~s(data-decimal=",")
        assert html =~ ~s(data-group=".")
      end
    end

    test "renders show_warnings: false as AutoNumeric's showWarnings for the hook" do
      html =
        render_component(
          &Components.money_input/1,
          money_assigns(:price, default_currency: :USD, formatter_options: [show_warnings: false])
        )

      assert formatter_options(html) == %{"showWarnings" => false}
    end

    test "renders only the valid :formatter_options entries" do
      html =
        render_component(
          &Components.money_input/1,
          money_assigns(:price,
            default_currency: :USD,
            formatter_options: [
              decimal_character: ",",
              select_on_focus: "yes",
              caret_position_on_focus: :end,
              decimal_character_alternative: ~s(")
            ]
          )
        )

      assert formatter_options(html) == %{
               "caretPositionOnFocus" => "end",
               "decimalCharacterAlternative" => ~s(")
             }

      assert html =~ ~s(data-decimal=".")
    end
  end

  describe "locale handling" do
    test "money_input/1 accepts a string, atom, tag or nil locale" do
      {:ok, language_tag} = Localize.validate_locale("de")
      {:ok, _} = Localize.put_locale("de")

      for locale <- ["de", :de, language_tag, nil] do
        html =
          render_component(&Components.money_input/1, %{
            form: money_form(Money.new(:EUR, Decimal.new("1234.56"))),
            field: :price,
            locale: locale
          })

        context = "locale=#{inspect(locale)}"
        assert html =~ ~s(data-locale="de"), context
        assert html =~ ~s(data-decimal=","), context
        assert amount_input(html) =~ ~s(value="1.234,56"), context
      end
    end

    test "currency_picker/1 accepts a string, atom, tag or nil locale" do
      {:ok, language_tag} = Localize.validate_locale("de")
      {:ok, _} = Localize.put_locale("de")

      for locale <- ["de", :de, language_tag, nil] do
        html =
          render_component(&Components.currency_picker/1, %{
            current: :USD,
            preferred: [:USD],
            locale: locale
          })

        context = "locale=#{inspect(locale)}"
        assert html =~ ~s(data-locale="de"), context
        assert html =~ "US-Dollar", context
      end
    end

    test "the embedded picker uses the input's locale" do
      html =
        render_component(&Components.money_input/1, %{
          form: money_form(Money.new(:USD, Decimal.new("10"))),
          field: :price,
          locale: "de",
          currency_picker: true,
          preferred_currencies: [:USD]
        })

      assert html =~ ~r/data-currency-picker[^>]*data-locale="de"/
      assert html =~ "US-Dollar"
    end

    test "a submitted amount renders in locales with their own digits" do
      for locale <- ["fa", "ar-SA", "bn"] do
        text =
          Money.to_string!(Money.new(:USD, "1234.56"), locale: locale, currency_symbol: :none)

        html =
          render_component(&Components.money_input/1, %{
            form: money_form(%{"amount" => text, "currency" => "USD"}),
            field: :price,
            locale: locale
          })

        context = "locale=#{locale}"
        assert amount_input(html) =~ ~s(value="#{text}"), context
        assert amount_input(html) =~ ~s(data-amount="1234.56"), context
      end
    end

    test "an invalid locale renders without locale data" do
      input_html =
        render_component(&Components.money_input/1, %{
          form: money_form(Money.new(:USD, Decimal.new("1234.56"))),
          field: :price,
          locale: "garbage"
        })

      refute input_html =~ "data-locale"
      refute input_html =~ "data-decimal"
      assert amount_input(input_html) =~ ~s(value="")
      refute amount_input(input_html) =~ "data-amount"

      picker_html =
        render_component(&Components.currency_picker/1, %{
          current: :USD,
          preferred: [:USD],
          locale: "garbage"
        })

      refute picker_html =~ "data-locale"
      assert picker_html =~ "US Dollar"
    end
  end

  describe "currency_picker/1" do
    test "renders trigger, search input, and the listbox" do
      html =
        render_component(&Components.currency_picker/1, %{
          current: :USD,
          preferred: [:USD, :EUR, :GBP]
        })

      assert html =~ ~s(currency-picker-trigger)
      assert html =~ ~s(currency-picker-search)
      assert html =~ ~s(role="listbox")
      assert html =~ ~s(data-code="USD")
      assert html =~ ~s(data-code="EUR")
      assert html =~ ~s(data-code="GBP")
    end

    test "marks the current row as aria-selected" do
      html =
        render_component(&Components.currency_picker/1, %{
          current: :EUR,
          preferred: [:USD, :EUR]
        })

      # The row with EUR data-code should be aria-selected
      assert html =~ ~r/data-code="EUR"[^>]*aria-selected="true"/
      refute html =~ ~r/data-code="USD"[^>]*aria-selected/
    end

    test "includes flag glyphs" do
      html = render_component(&Components.currency_picker/1, %{current: :USD, preferred: [:USD]})
      # 🇺🇸 = U+1F1FA U+1F1F8
      assert html =~ "🇺🇸"
    end
  end

  describe "changeset" do
    test "cast_money/3 turns a nested-map submission into a Money.t" do
      changeset =
        Ecto.Changeset.cast(
          {%{}, %{price: :map}},
          %{"price" => %{"amount" => "1.234,56", "currency" => "EUR"}},
          [:price]
        )

      changeset = Money.Input.Changeset.cast_money(changeset, :price, locale: :de)

      money = Ecto.Changeset.get_change(changeset, :price)
      assert money.currency == :EUR
      assert Decimal.equal?(money.amount, Decimal.new("1234.56"))
    end

    test "cast_money/3 falls back to :currency option when the map omits it" do
      changeset =
        Ecto.Changeset.cast(
          {%{}, %{price: :map}},
          %{"price" => %{"amount" => "10.00"}},
          [:price]
        )

      changeset =
        Money.Input.Changeset.cast_money(changeset, :price, locale: :en, currency: :JPY)

      money = Ecto.Changeset.get_change(changeset, :price)
      assert money.currency == :JPY
    end

    test "validate_money/3 rejects mismatched currency" do
      # Stash the parsed Money directly — the schemaless cast path
      # would otherwise need ecto_sql for the composite type.
      changeset = Ecto.Changeset.change({%{price: Money.new(:USD, "10")}, %{price: :map}})
      changeset = Money.Input.Changeset.validate_money(changeset, :price, currency: :EUR)
      refute changeset.valid?
      assert {"must be EUR", _} = changeset.errors[:price]
    end
  end

  # ── helpers ─────────────────────────────────────────────────

  defp money_form(value) do
    Phoenix.HTML.FormData.to_form(%{"price" => value}, as: :demo)
  end

  defp amount_input(html) do
    [input] = Regex.run(~r/<input[^>]*money-input-field[^>]*>/, html)
    input
  end

  # The decoded JSON of the wrapper's `data-formatter-options`.
  defp formatter_options(html) do
    [_, escaped] = Regex.run(~r/data-formatter-options="([^"]*)"/, html)

    escaped
    |> String.replace("&quot;", ~s("))
    |> String.replace("&#39;", "'")
    |> String.replace("&lt;", "<")
    |> String.replace("&gt;", ">")
    |> String.replace("&amp;", "&")
    |> :json.decode()
  end

  defp money_assigns(field, overrides) do
    form = Phoenix.HTML.FormData.to_form(%{Atom.to_string(field) => "1234.56"}, as: :demo)

    overrides = Enum.into(overrides, %{})
    Map.merge(%{form: form, field: field, locale: "en"}, overrides)
  end
end
