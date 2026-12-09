defmodule Money.Input.AdversarialRenderTest do
  use ExUnit.Case, async: true

  @moduledoc """
  Exercises every public component with adversarial attr
  values. Asserts no exception is raised — a render-path
  crash 500s the consumer's page on input they can't
  necessarily validate ahead of time.
  """

  alias Money.Input.{Cast, Components, Validator}

  @bad_atoms [nil, :"", :unknown, :__bad__]
  @bad_strings [nil, "", "garbage", "🙂", String.duplicate("a", 1000)]
  @bad_currencies [nil, :"", :ZZZ, :__bad__, "", "ZZZ", "garbage", 42, %{}, {:USD}]
  @bad_amounts [nil, "", "garbage", :"", %{}, [], "1.2.3.4", "$"]

  @wrong_type_values [
    nil,
    true,
    42,
    -1,
    1.5,
    :bogus,
    "garbage",
    "",
    %{},
    {:x},
    [%{}],
    [1, :a],
    ~D[2026-01-01]
  ]

  @money_input_attributes [
    :form,
    :field,
    :value,
    :locale,
    :default_currency,
    :currency_field,
    :min,
    :max,
    :align,
    :placeholder,
    :symbol_position,
    :symbol_kind,
    :js,
    :class,
    :input_class,
    :symbol_class,
    :currency_picker,
    :allowed_currencies,
    :preferred_currencies
  ]

  @currency_picker_attributes [
    :form,
    :field,
    :name,
    :input_id,
    :current,
    :allowed,
    :preferred,
    :recents_limit,
    :locale,
    :variant,
    :id,
    :class,
    :button_class,
    :overlay_class,
    :row_class
  ]

  describe "money_input/1" do
    test "renders for every adversarial :locale" do
      for locale <- @bad_atoms ++ @bad_strings do
        assert_no_raise(fn -> render(:money_input, locale: locale) end,
          context: "locale=#{inspect(locale)}"
        )
      end
    end

    test "renders for every adversarial :locale with an amount to format" do
      value = Money.new(:USD, Decimal.new("1234.56"))

      for locale <- @bad_atoms ++ @bad_strings do
        assert_no_raise(fn -> render(:money_input, locale: locale, value: value) end,
          context: "locale=#{inspect(locale)}"
        )
      end
    end

    test "renders for every adversarial :default_currency" do
      for currency <- @bad_currencies do
        assert_no_raise(fn -> render(:money_input, default_currency: currency) end,
          context: "default_currency=#{inspect(currency)}"
        )
      end
    end

    test "renders for every adversarial submitted amount" do
      for amount <- @bad_amounts do
        form =
          Phoenix.HTML.FormData.to_form(
            %{"money_input" => %{"amount" => amount, "currency" => "USD"}},
            as: :event
          )

        assert_no_raise(fn -> render(:money_input, form: form) end,
          context: "amount=#{inspect(amount)}"
        )
      end
    end

    test "renders for every adversarial submitted currency" do
      for currency <- @bad_currencies do
        form =
          Phoenix.HTML.FormData.to_form(
            %{"money_input" => %{"amount" => "10.00", "currency" => to_string_safe(currency)}},
            as: :event
          )

        assert_no_raise(fn -> render(:money_input, form: form) end,
          context: "submitted currency=#{inspect(currency)}"
        )
      end
    end

    test "renders for every adversarial :value" do
      for value <- [~D[2026-01-01], {:USD, 1}, [1, 2], :USD, %{amount: %{}, currency: []}] do
        assert_no_raise(fn -> render(:money_input, value: value) end,
          context: "value=#{inspect(value)}"
        )
      end
    end

    test "renders for every adversarial :align" do
      for align <- [nil, :bogus, "left", 42] do
        assert_no_raise(fn -> render(:money_input, align: align) end,
          context: "align=#{inspect(align)}"
        )
      end
    end

    test "renders for every adversarial :allowed_currencies with the picker on" do
      for allowed <- [nil, :USD, 42, [%{}], [nil, 42, "USD"]] do
        assert_no_raise(
          fn -> render(:money_input, currency_picker: true, allowed_currencies: allowed) end,
          context: "allowed_currencies=#{inspect(allowed)}"
        )
      end
    end

    test "renders for every adversarial :min / :max" do
      bounds = [nil, "", "garbage", :"", :bogus, %{}, [], [%{}], {1}, 1, 1.5, Decimal.new(0)]

      for bound <- bounds ++ [Money.new(:USD, 1)] do
        assert_no_raise(fn -> render(:money_input, min: bound) end,
          context: "min=#{inspect(bound)}"
        )

        assert_no_raise(fn -> render(:money_input, max: bound) end,
          context: "max=#{inspect(bound)}"
        )
      end
    end

    test "picker on with empty currency must not 500" do
      # Specific regression — 0.2.0 crashed when the picker
      # was on and the form submitted an empty currency.
      form =
        Phoenix.HTML.FormData.to_form(
          %{"money_input" => %{"amount" => "", "currency" => ""}},
          as: :event
        )

      assert_no_raise(
        fn -> render(:money_input, form: form, currency_picker: true, default_currency: nil) end,
        context: "picker on + empty currency + nil default"
      )
    end
  end

  describe "currency_picker/1" do
    test "renders for every adversarial :locale" do
      for locale <- @bad_atoms ++ @bad_strings do
        assert_no_raise(
          fn ->
            render(:currency_picker, locale: locale, current: :USD)
          end,
          context: "locale=#{inspect(locale)}"
        )
      end
    end

    test "renders for every adversarial :current" do
      for currency <- @bad_currencies do
        assert_no_raise(fn -> render(:currency_picker, current: currency) end,
          context: "current=#{inspect(currency)}"
        )
      end
    end

    test "renders for every adversarial :preferred" do
      for preferred <- [nil, [], [:""], [:ZZZ], [nil], ["garbage"], 42, [%{}], [{:USD}]] do
        assert_no_raise(fn -> render(:currency_picker, preferred: preferred) end,
          context: "preferred=#{inspect(preferred)}"
        )
      end
    end

    test "renders for every adversarial :allowed" do
      for allowed <- [nil, [], :USD, 42, [%{}], [nil, 42, "USD"]] do
        assert_no_raise(fn -> render(:currency_picker, allowed: allowed) end,
          context: "allowed=#{inspect(allowed)}"
        )
      end
    end
  end

  describe "every attribute" do
    # Each attribute in turn takes each value of the wrong type, so a
    # render-path crash on any attribute is caught, not only on the
    # attributes a test was written for.
    test "money_input/1 renders whatever any one attribute holds" do
      assert_every_attribute_renders(:money_input, [], @money_input_attributes)
    end

    test "money_input/1 with the picker on renders whatever any one attribute holds" do
      assert_every_attribute_renders(
        :money_input,
        [currency_picker: true],
        @money_input_attributes
      )
    end

    test "currency_picker/1 renders whatever any one attribute holds" do
      assert_every_attribute_renders(:currency_picker, [], @currency_picker_attributes)
    end

    test "currency_picker/1 named by its form renders whatever :form or :field holds" do
      form = Phoenix.HTML.FormData.to_form(%{"currency" => "USD"}, as: :event)

      assert_every_attribute_renders(
        :currency_picker,
        [name: nil, form: form, field: :currency],
        [:form, :field]
      )
    end
  end

  describe "attributes of the wrong type" do
    test "a class that is not a string or a list of strings is dropped" do
      html = render(:money_input, class: %{bad: true}, input_class: {:x}, symbol_class: [%{}])

      assert html =~ ~r/class="money-input-wrapper money-input-money ?"/
      assert html =~ ~r/class="money-input-field text-right ?"/
      assert html =~ ~r/class="money-input-symbol ?"/

      picker_html = render(:currency_picker, class: %{}, button_class: 42, row_class: {:x})

      assert picker_html =~ ~r/class="currency-picker ?"/
      assert picker_html =~ ~r/class="currency-picker-trigger ?"/
    end

    test "a list of class strings is kept and its other entries are dropped" do
      html = render(:money_input, class: ["one", %{}, "two"])

      assert html =~ ~s(class="money-input-wrapper money-input-money one two")
    end

    test "a :variant outside its values is :auto" do
      for variant <- [%{}, {:x}, [1], "sheet", :bogus, nil] do
        assert render(:currency_picker, variant: variant) =~ ~s(data-variant="auto"),
               "variant=#{inspect(variant)}"
      end
    end

    test "a :recents_limit that is not a non-negative integer is 5" do
      for limit <- [%{}, {:x}, [1], "3", -1, 1.5, nil] do
        assert render(:currency_picker, recents_limit: limit) =~ ~s(data-recents-limit="5"),
               "recents_limit=#{inspect(limit)}"
      end

      assert render(:currency_picker, recents_limit: 0) =~ ~s(data-recents-limit="0")
    end

    test "a :symbol_position outside its values is :auto" do
      html = render(:money_input, symbol_position: %{})

      assert html =~ ~s(data-symbol-position="prefix")
    end

    test "an id, name or placeholder that is not a string is dropped" do
      html = render(:money_input, placeholder: %{})

      refute html =~ "placeholder="

      assert render(:currency_picker, []) =~ ~s(type="hidden")

      picker_html = render(:currency_picker, id: 42, input_id: %{}, name: {:x})

      assert picker_html =~ ~s(id="currency-picker-)
      refute picker_html =~ ~s(type="hidden")
    end

    test ":formatter_options that are not options, or have no valid entry, are dropped" do
      for options <- [
            "decimal_character_alternative",
            :allow_decimal_padding,
            42,
            {:a, 1},
            [1, 2],
            [{"select_on_focus", true}],
            %{"select_on_focus" => true},
            ~D[2026-12-09],
            [decimal_character: ","],
            [decimal_places: 9, minimum_value: "0"],
            [select_on_focus: "yes", allow_decimal_padding: -1],
            %{decimal_character_alternative: "5"}
          ] do
        html = render(:money_input, formatter_options: options)

        assert html =~ ~s(data-money-input="money"), "formatter_options=#{inspect(options)}"
        refute html =~ "data-formatter-options", "formatter_options=#{inspect(options)}"
      end
    end

    test "money_input/1 without a form names its inputs from :field" do
      for form <- [nil, %{}, "form", 42] do
        html = render(:money_input, form: form, field: :price)

        assert html =~ ~s(name="price[amount]"), "form=#{inspect(form)}"
        assert html =~ ~s(id="price_amount"), "form=#{inspect(form)}"
      end
    end

    test "money_input/1 without a form or a field names its inputs \"money\"" do
      html = render(:money_input, form: nil, field: %{})

      assert html =~ ~s(name="money[amount]")
    end

    test "currency_picker/1 with a form that is not a form has no hidden input" do
      form = Phoenix.HTML.FormData.to_form(%{"currency" => "USD"}, as: :event)

      assert render(:currency_picker, name: nil, form: form, field: :currency) =~
               ~s(name="event[currency]")

      picker_html = render(:currency_picker, name: nil, form: %{}, field: :currency)

      refute picker_html =~ ~s(type="hidden")
    end
  end

  describe "Cast.cast/2" do
    test "never raises on adversarial input" do
      for amount <- @bad_amounts,
          currency <- @bad_currencies,
          locale <- [:en, nil, "", :"", "garbage"] do
        value = %{"amount" => to_string_safe(amount), "currency" => to_string_safe(currency)}

        try do
          _ = Cast.cast(value, locale: locale, currency: currency)
        rescue
          exception ->
            flunk("""
            Cast.cast raised for value=#{inspect(value)} locale=#{inspect(locale)} currency=#{inspect(currency)}:
              #{Exception.format(:error, exception, [])}
            """)
        end
      end
    end
  end

  describe "Validator.validate_money/2" do
    test "never raises on adversarial input" do
      bogus = [nil, "garbage", :"", %{}, [], 42, Decimal.new("1.5"), Money.new(:USD, 1)]
      bounds = [nil, "garbage", :"", %{}, [], 0.5, Money.new(:EUR, 1)]

      for value <- bogus, bound <- bounds do
        try do
          _ = Validator.validate_money(value, min: bound, max: bound)
        rescue
          exception ->
            flunk("""
            Validator.validate_money raised for value=#{inspect(value)} bound=#{inspect(bound)}:
              #{Exception.format(:error, exception, [])}
            """)
        end
      end
    end
  end

  # ── Helpers ───────────────────────────────────────────────

  defp render(component, overrides) do
    _ = :__bad__

    base_form =
      Phoenix.HTML.FormData.to_form(
        %{"money_input" => %{"amount" => "", "currency" => "USD"}, "currency" => "USD"},
        as: :event
      )

    base_assigns = %{
      __changed__: nil,
      form: base_form,
      field: :money_input,
      currency_field: :currency,
      value: nil,
      locale: :en,
      default_currency: :USD,
      min: nil,
      max: nil,
      align: :right,
      placeholder: nil,
      symbol_position: :auto,
      symbol_kind: :symbol,
      js: true,
      class: nil,
      input_class: nil,
      symbol_class: nil,
      currency_picker: false,
      allowed_currencies: nil,
      preferred_currencies: [],
      rest: %{}
    }

    picker_assigns = %{
      __changed__: nil,
      form: nil,
      field: nil,
      name: "currency",
      input_id: nil,
      current: :USD,
      locale: :en,
      allowed: nil,
      preferred: [],
      class: nil,
      button_class: nil,
      symbol: nil,
      symbol_class: nil,
      currency_picker: true,
      currency: :USD,
      allowed_currencies: nil,
      preferred_currencies: [],
      currency_name: nil,
      currency_id: nil,
      id: "test-picker",
      variant: :auto,
      recents_limit: 8
    }

    assigns =
      case component do
        :money_input -> Map.merge(base_assigns, Map.new(overrides))
        :currency_picker -> Map.merge(picker_assigns, Map.new(overrides))
      end

    rendered =
      case component do
        :money_input -> Components.money_input(assigns)
        :currency_picker -> Components.currency_picker(assigns)
      end

    rendered
    |> Phoenix.HTML.Safe.to_iodata()
    |> IO.iodata_to_binary()
  end

  defp assert_every_attribute_renders(component, base, attributes) do
    failures =
      for attribute <- attributes,
          value <- @wrong_type_values,
          failure = render_failure(component, base ++ [{attribute, value}]),
          not is_nil(failure) do
        "#{attribute}=#{inspect(value)}: #{failure}"
      end

    if match?([_ | _], failures) do
      flunk(Enum.join(failures, "\n"))
    end
  end

  defp render_failure(component, overrides) do
    render(component, overrides)
    nil
  rescue
    exception -> Exception.format_banner(:error, exception, [])
  end

  defp assert_no_raise(fun, context: context) do
    fun.()
  rescue
    exception ->
      flunk("""
      Component raised an exception under #{context}:

        #{Exception.format(:error, exception, [])}
      """)
  end

  defp to_string_safe(nil) do
    ""
  end

  defp to_string_safe(:"") do
    ""
  end

  defp to_string_safe(value) when is_binary(value) or is_atom(value) or is_number(value) do
    to_string(value)
  end

  defp to_string_safe([]) do
    ""
  end

  defp to_string_safe(value) do
    inspect(value)
  end
end
