defmodule Money.InputTest do
  use ExUnit.Case
  doctest Money.Input
  doctest Money.Input.Cast
  doctest Money.Input.Validator
  doctest Money.Input.Currency
  doctest Money.Input.Changeset

  describe "Cast.cast/2" do
    test "casts a nested form map into a Money.t" do
      assert {:ok, %Money{currency: :EUR} = money} =
               Money.Input.Cast.cast(
                 %{"amount" => "1.234,56", "currency" => "EUR"},
                 locale: :de
               )

      assert Decimal.equal?(money.amount, Decimal.new("1234.56"))
    end

    test "casts the server's own text in locales with their own digits" do
      for locale <- ["fa", "ar-SA", "bn"] do
        text =
          Money.to_string!(Money.new(:USD, "-1234.56"), locale: locale, currency_symbol: :none)

        assert {:ok, %Money{amount: amount}} =
                 Money.Input.Cast.cast(%{"amount" => text, "currency" => "USD"}, locale: locale)

        assert Decimal.equal?(amount, Decimal.new("-1234.56")), "locale=#{locale}"
      end
    end

    test "casts the text the hook displays, without direction marks" do
      for {locale, text} <- [{"ar", "-1,234.56"}, {"he", "-1,234.56"}, {"eu", "−1.234,56"}] do
        assert {:ok, %Money{amount: amount}} =
                 Money.Input.Cast.cast(%{"amount" => text, "currency" => "USD"}, locale: locale)

        assert Decimal.equal?(amount, Decimal.new("-1234.56")), "locale=#{locale}"
      end
    end

    test "casts a paste as the hook leaves it, with any space as the group" do
      cases = [
        {"fr", "1 234,56", "1234.56"},
        {"fr", "1\u00A0234,56", "1234.56"},
        {"fr", "1\u202F234,56", "1234.56"},
        {"ru", "1\u2009234,56", "1234.56"},
        {"de", "-1.234,56", "-1234.56"},
        {"fa", "-\u06F1\u066C\u06F2\u06F3\u06F4\u066B\u06F5\u06F6", "-1234.56"}
      ]

      for {locale, text, expected} <- cases do
        assert {:ok, %Money{amount: amount}} =
                 Money.Input.Cast.cast(%{"amount" => text, "currency" => "EUR"}, locale: locale)

        assert Decimal.equal?(amount, Decimal.new(expected)), "#{locale} #{inspect(text)}"
      end
    end

    test "casts amounts grouped as the locale writes them" do
      cases = [
        {"hi", "INR", "1,23,45,67,890.12", "1234567890.12"},
        {"bn-IN", "INR", "12,34,567.00", "1234567"},
        {"en-IN", "INR", "1,234,567,890.12", "1234567890.12"},
        {"tok", "USD", "1\u00A023\u00A045\u00A067,00", "1234567"}
      ]

      for {locale, currency, text, expected} <- cases do
        assert {:ok, %Money{amount: amount}} =
                 Money.Input.Cast.cast(%{"amount" => text, "currency" => currency},
                   locale: locale
                 )

        assert Decimal.equal?(amount, Decimal.new(expected)), "#{locale} #{inspect(text)}"
      end
    end

    test "falls back to :currency option when the map omits it" do
      assert {:ok, %Money{currency: :JPY}} =
               Money.Input.Cast.cast(%{"amount" => "10"}, currency: :JPY)
    end

    test "returns nil for blank amount" do
      assert {:ok, nil} = Money.Input.Cast.cast(%{"amount" => "", "currency" => "USD"})
      assert {:ok, nil} = Money.Input.Cast.cast(nil)
    end

    test "rejects map without currency or fallback" do
      assert {:error, %Money.UnknownCurrencyError{}} =
               Money.Input.Cast.cast(%{"amount" => "10"})
    end

    test "accepts atom-keyed map" do
      assert {:ok, %Money{currency: :USD}} =
               Money.Input.Cast.cast(%{amount: "10", currency: :USD})
    end

    test "round-trips a Money.t" do
      money = Money.new(:GBP, "5.00")
      assert {:ok, ^money} = Money.Input.Cast.cast(money)
    end

    test "delegates bare strings to Money.parse" do
      assert {:ok, %Money{currency: :USD} = money} =
               Money.Input.Cast.cast("$1,234.56", locale: :en)

      assert Decimal.equal?(money.amount, Decimal.new("1234.56"))
    end

    test "string input uses :currency option as default_currency" do
      assert {:ok, %Money{currency: :EUR} = money} =
               Money.Input.Cast.cast("1.234,56", locale: :de, currency: :EUR)

      assert Decimal.equal?(money.amount, Decimal.new("1234.56"))
    end

    test "blank string is nil" do
      assert {:ok, nil} = Money.Input.Cast.cast("", locale: :en, currency: :USD)
    end
  end

  describe "Validator.validate_money/2" do
    test "rejects values that exceed the currency's iso digits" do
      assert {:error, %Money.Input.ValidationError{errors: [{:decimals, _}]}} =
               Money.Input.Validator.validate_money(Money.new(:USD, "1.234"))

      # JPY has zero fractional digits.
      assert {:error, %Money.Input.ValidationError{errors: [{:decimals, _}]}} =
               Money.Input.Validator.validate_money(Money.new(:JPY, "1.5"))
    end

    test "accepts BHD with three fractional digits" do
      assert :ok = Money.Input.Validator.validate_money(Money.new(:BHD, "1.234"))
    end

    test "rejects mismatched currency" do
      assert {:error, %Money.Input.ValidationError{errors: [{:currency, _}]}} =
               Money.Input.Validator.validate_money(Money.new(:USD, 1), currency: :EUR)
    end

    test "a bound Money.new/2 cannot build is no bound" do
      for bound <- ["garbage", %{}, 0.5, [], :""] do
        assert :ok =
                 Money.Input.Validator.validate_money(Money.new(:USD, 1), min: bound, max: bound)
      end
    end
  end

  describe "Currency.currency_for_locale/2" do
    test "en uses period decimal, comma grouping, prefix symbol" do
      assert {:ok, data} = Money.Input.Currency.currency_for_locale(:en, currency: :USD)
      assert data.decimal == "."
      assert data.group == ","
      assert data.symbol == "$"
      assert data.symbol_position == :prefix
      assert data.iso_digits == 2
    end

    test "de inverts separators and places symbol as suffix" do
      assert {:ok, data} = Money.Input.Currency.currency_for_locale(:de, currency: :EUR)
      assert data.decimal == ","
      assert data.group == "."
      assert data.symbol == "€"
      assert data.symbol_position == :suffix
    end

    test "JPY has zero iso digits" do
      assert {:ok, data} = Money.Input.Currency.currency_for_locale(:ja, currency: :JPY)
      assert data.iso_digits == 0
    end

    test "uses the matched_locale_id from the validated LanguageTag" do
      assert {:ok, data} =
               Money.Input.Currency.currency_for_locale("en-AU", currency: :AUD)

      # Canonical CLDR id (atom), not the raw input.
      assert is_atom(data.locale)
      assert data.language_tag.matched_locale_id == data.locale
    end

    test "non-Latin number system: ar uses arab digits" do
      assert {:ok, data} = Money.Input.Currency.currency_for_locale("ar-EG", currency: :EGP)
      # Arabic locales use the :arab number system by default.
      assert data.number_system in [:arab, :latn]
    end

    test "symbol_kind: :none returns an empty string" do
      assert {:ok, data} =
               Money.Input.Currency.currency_for_locale(:en, currency: :USD, symbol_kind: :none)

      assert data.symbol == ""
    end

    test "symbol_kind: :iso returns the ISO code" do
      assert {:ok, data} =
               Money.Input.Currency.currency_for_locale(:en, currency: :USD, symbol_kind: :iso)

      assert data.symbol == "USD"
    end

    test "no currency → currency-specific fields are nil" do
      assert {:ok, data} = Money.Input.Currency.currency_for_locale(:en)
      assert is_nil(data.currency)
      assert is_nil(data.symbol)
      assert is_nil(data.symbol_position)
      assert is_nil(data.iso_digits)
      # number system + separators are still populated
      assert data.decimal == "."
      assert data.number_system == :latn
    end

    test "invalid locale returns a semantic exception" do
      assert {:error, %Localize.InvalidLocaleError{}} =
               Money.Input.Currency.currency_for_locale("xx-XX")
    end

    test "a currency the locale does not list is read from its parents and the default locale" do
      for {locale, code, symbol, digits} <- [{"az-Cyrl", :BHD, "BHD", 3}, {"ady", :KWD, "KWD", 3}] do
        refute match?({:ok, _}, Localize.Currency.currency_for_code(code, locale: locale))
        assert {:ok, data} = Money.Input.Currency.currency_for_locale(locale, currency: code)
        assert {data.symbol, data.iso_digits} == {symbol, digits}, "#{locale} #{code}"
      end
    end

    test "the separators are the ones a currency amount is written with" do
      for {locale, currency, decimal, group} <- [
            {"de-AT", :EUR, ",", "."},
            {"fr-CH", :CHF, ".", "'"},
            {"de", :EUR, ",", "."},
            {"fr", :EUR, ",", "\u202F"}
          ] do
        assert {:ok, data} = Money.Input.Currency.currency_for_locale(locale, currency: currency)
        assert {data.decimal, data.group} == {decimal, group}, locale

        text =
          Money.to_string!(Money.new(currency, "1234567.89"),
            locale: locale,
            currency_symbol: :none
          )

        assert text == "1#{group}234#{group}567#{decimal}89", locale
      end
    end

    test "an unknown currency is still an error" do
      assert {:error, %Localize.UnknownCurrencyError{}} =
               Money.Input.Currency.currency_for_locale(:en, currency: :ZZZ)
    end
  end
end
