defmodule Money.Input.FormatterOptions do
  @moduledoc """
  Validates the `:formatter_options` that `Money.Input.Components.money_input/1`
  passes to the AutoNumeric formatter in the JS hook.

  The hook builds AutoNumeric's settings from the locale and the
  currency. A caller can change how the field behaves while the
  user types — which key types a decimal separator, whether the
  decimals are padded, what focus selects — but not what the field
  writes: the decimal and group separators, the digit grouping, the
  minus sign, the number of decimals and the bounds always come
  from the locale, the currency and the `:min` / `:max`
  attributes, so the server reads the submitted amount back with
  the same locale it wrote it in. Those settings are not formatter
  options, and naming one is an unknown option.

  ### Options

  Each option is the snake_case form of an
  [AutoNumeric option](https://github.com/autoNumeric/autoNumeric#options)
  of the same name.

  * `:decimal_character_alternative` — a key that types the locale's
    decimal separator, as one punctuation mark or symbol, or `nil`
    or `false` for none. Dashes, parentheses and the `+` and `−`
    signs are not accepted, nor are letters, digits, spaces and
    invisible characters. The default is `","` where the decimal
    separator is `"."`, and `"."` everywhere else, unless that
    character is the locale's group separator: in `en` and `de`
    there is none, so a typed `1,000` or `1.000` is a thousand. An
    alternative equal to the group separator is ignored. In pasted
    text the alternative is the decimal separator too, unless the
    text also has the decimal separator, where it is grouping.

  * `:allow_decimal_padding` — `true` pads the decimals to the
    currency's digits (`1` is shown as `1.00`), `false` does not,
    `:floats` pads only an amount that has decimals, and a positive
    integer up to 18 pads to that many decimals. The default is `false`.

  * `:always_allow_decimal_character` — `true` lets the user type a
    decimal separator in a currency with no decimals. The default
    is `false`.

  * `:caret_position_on_focus` — `:start`, `:end`, `:decimal_left`
    or `:decimal_right`, or `nil` to leave the caret where the
    user clicked. It applies only when `:select_on_focus` is
    `false`. The default is `nil`.

  * `:select_on_focus` — `true` selects the amount on focus. The
    default is `false`.

  * `:select_number_only` — `true` selects only the digits when the
    whole field is selected. The default is AutoNumeric's.

  * `:modify_value_on_wheel` — `true` lets the mouse wheel change
    the amount. The default is `false`.

  * `:wheel_step` — how much the wheel changes the amount: a
    positive number or `:progressive`. The default is AutoNumeric's.

  * `:modify_value_on_up_down_arrow` — `true` lets the up and down
    arrow keys change the amount. The default is AutoNumeric's.

  * `:up_down_step` — how much an arrow key changes the amount: a
    positive number or `:progressive`. The default is AutoNumeric's.

  * `:empty_input_behavior` — what an empty field shows: `:focus`,
    `:press`, `:always`, `:zero`, `:min`, `:max` or `:null`.
    AutoNumeric rejects `:zero` when `:min` is above zero or `:max`
    below it. The default is AutoNumeric's.

  * `:leading_zero` — `:allow`, `:deny` or `:keep`. The default is
    AutoNumeric's.

  * `:on_invalid_paste` — what a paste AutoNumeric cannot read does:
    `:error`, `:ignore`, `:clamp`, `:truncate` or `:replace`. The
    default is `:clamp`.

  * `:show_only_numbers_on_focus` — `true` removes the group
    separators while the field has focus. The default is
    AutoNumeric's.

  * `:show_warnings` — `false` turns off the warnings AutoNumeric
    writes to the browser console about its settings. AutoNumeric
    4.10 writes one each time a field starts while decimal padding
    is off, the hook's default ("Setting 'allowDecimalPadding' to
    [false] will override the current 'decimalPlaces*' settings"),
    so `show_warnings: false` keeps the console quiet in
    production. The hook's own warnings, such as a locale
    AutoNumeric cannot format, are still written. The default is
    `true`, as in AutoNumeric.

  If AutoNumeric still refuses a combination of options, the hook
  logs a console warning and the field works as a plain input, as
  it does for a locale AutoNumeric cannot format.

  """

  alias Money.Input.FormatterOptionsError

  # The most decimals `:allow_decimal_padding` may name. AutoNumeric
  # pads no further than the field's decimals, so a larger number
  # changes nothing, but its cost grows with the number: 10^8 takes
  # seconds and 10^9 throws. 18 is more than any currency's digits,
  # ISO or crypto.
  @max_padding 18

  # The most digits a step is written with, below the 6178 digits
  # Decimal 3.2 will write before it raises.
  @max_step_digits 6_144
  @max_step_coefficient Integer.pow(10, @max_step_digits)

  @caret_positions %{
    nil => nil,
    start: "start",
    end: "end",
    decimal_left: "decimalLeft",
    decimal_right: "decimalRight"
  }

  @empty_input_behaviors %{
    focus: "focus",
    press: "press",
    always: "always",
    zero: "zero",
    min: "min",
    max: "max",
    null: "null"
  }

  @leading_zeros %{allow: "allow", deny: "deny", keep: "keep"}

  @invalid_paste_behaviors %{
    error: "error",
    ignore: "ignore",
    clamp: "clamp",
    truncate: "truncate",
    replace: "replace"
  }

  # Each option: its AutoNumeric name, the kind of value it takes,
  # and how that kind is described in an error.
  @options %{
    decimal_character_alternative:
      {"decimalCharacterAlternative", :character,
       "a punctuation mark or symbol that is not a dash, a sign or a parenthesis, nil or false"},
    allow_decimal_padding:
      {"allowDecimalPadding", :padding,
       "true, false, :floats or a positive integer no greater than #{@max_padding}"},
    always_allow_decimal_character: {"alwaysAllowDecimalCharacter", :boolean, "a boolean"},
    caret_position_on_focus:
      {"caretPositionOnFocus", {:enum, @caret_positions},
       "nil, :start, :end, :decimal_left or :decimal_right"},
    select_on_focus: {"selectOnFocus", :boolean, "a boolean"},
    select_number_only: {"selectNumberOnly", :boolean, "a boolean"},
    modify_value_on_wheel: {"modifyValueOnWheel", :boolean, "a boolean"},
    wheel_step: {"wheelStep", :step, "a positive number or :progressive"},
    modify_value_on_up_down_arrow: {"modifyValueOnUpDownArrow", :boolean, "a boolean"},
    up_down_step: {"upDownStep", :step, "a positive number or :progressive"},
    empty_input_behavior:
      {"emptyInputBehavior", {:enum, @empty_input_behaviors},
       ":focus, :press, :always, :zero, :min, :max or :null"},
    leading_zero: {"leadingZero", {:enum, @leading_zeros}, ":allow, :deny or :keep"},
    on_invalid_paste:
      {"onInvalidPaste", {:enum, @invalid_paste_behaviors},
       ":error, :ignore, :clamp, :truncate or :replace"},
    show_only_numbers_on_focus: {"showOnlyNumbersOnFocus", :boolean, "a boolean"},
    show_warnings: {"showWarnings", :boolean, "a boolean"}
  }

  @typedoc "Formatter options as a caller gives them."
  @type options :: %{optional(atom()) => term()} | Keyword.t() | nil

  @typedoc "A validated option value, as AutoNumeric takes it."
  @type autonumeric_value :: boolean() | String.t() | pos_integer() | nil

  @typedoc "Validated options, keyed by AutoNumeric's option names."
  @type autonumeric_options :: %{String.t() => autonumeric_value()}

  @doc """
  Validates formatter options and returns them as AutoNumeric takes
  them.

  ### Arguments

  * `options` is a map or keyword list of the options listed in the
    module documentation, or `nil` for none.

  ### Returns

  * `{:ok, autonumeric_options}` — a map from AutoNumeric's option
    names to their values, or

  * `{:error, Money.Input.FormatterOptionsError.t()}` for the first
    option that is unknown or has a value it does not accept, or
    when `options` is not a map or a keyword list.

  ### Examples

      iex> Money.Input.FormatterOptions.validate(
      ...>   decimal_character_alternative: nil,
      ...>   allow_decimal_padding: true
      ...> )
      {:ok, %{"allowDecimalPadding" => true, "decimalCharacterAlternative" => nil}}

      iex> {:error, error} = Money.Input.FormatterOptions.validate(decimal_character: ",")
      iex> Exception.message(error)
      "Unknown formatter option :decimal_character"

  """
  @spec validate(term()) :: {:ok, autonumeric_options()} | {:error, FormatterOptionsError.t()}
  def validate(options) do
    case entries(options) do
      {:ok, entries} -> Enum.reduce_while(entries, {:ok, %{}}, &accumulate_entry/2)
      :error -> {:error, FormatterOptionsError.exception(reason: :not_options, value: options)}
    end
  end

  @doc """
  Returns the valid formatter options as the JSON object the JS hook
  reads from the `data-formatter-options` attribute.

  This is what `Money.Input.Components.money_input/1` renders. It
  is render-path code, so it never raises: an unknown option or an
  invalid value is left out, as is the whole of `options` when it is
  not a map or a keyword list. Use `validate/1` to find out why an
  option was left out.

  ### Arguments

  * `options` is a map or keyword list of the options listed in the
    module documentation, or `nil` for none.

  ### Returns

  * A JSON object as a string, or

  * `nil` when no option is valid, so that the attribute is not
    rendered.

  ### Examples

      iex> Money.Input.FormatterOptions.encode(allow_decimal_padding: true, select_on_focus: "yes")
      ~s({"allowDecimalPadding":true})

      iex> Money.Input.FormatterOptions.encode(%{decimal_character_alternative: false})
      ~s({"decimalCharacterAlternative":null})

      iex> Money.Input.FormatterOptions.encode("decimal_character_alternative")
      nil

  """
  @spec encode(term()) :: String.t() | nil
  def encode(options) do
    case entries(options) do
      {:ok, entries} ->
        entries
        |> Enum.flat_map(&valid_entry/1)
        |> encode_entries()

      :error ->
        nil
    end
  end

  defp entries(nil) do
    {:ok, []}
  end

  defp entries(%_struct{}) do
    :error
  end

  defp entries(%{} = options) do
    {:ok, Map.to_list(options)}
  end

  defp entries(options) when is_list(options) do
    if Keyword.keyword?(options) do
      {:ok, options}
    else
      :error
    end
  end

  defp entries(_options) do
    :error
  end

  defp accumulate_entry({option, value}, {:ok, validated}) do
    case validate_entry(option, value) do
      {:ok, name, encoded} -> {:cont, {:ok, Map.put(validated, name, encoded)}}
      {:error, _error} = error -> {:halt, error}
    end
  end

  defp valid_entry({option, value}) do
    case validate_entry(option, value) do
      {:ok, name, encoded} -> [{name, encoded}]
      {:error, _error} -> []
    end
  end

  defp validate_entry(option, value) do
    case Map.fetch(@options, option) do
      {:ok, {name, kind, expected}} -> validate_value(option, name, kind, expected, value)
      :error -> {:error, FormatterOptionsError.exception(reason: :unknown_option, option: option)}
    end
  end

  defp validate_value(option, name, kind, expected, value) do
    case autonumeric_value(kind, value) do
      {:ok, encoded} ->
        {:ok, name, encoded}

      :error ->
        exception =
          FormatterOptionsError.exception(
            reason: :invalid_value,
            option: option,
            value: value,
            expected: expected
          )

        {:error, exception}
    end
  end

  defp autonumeric_value(:boolean, value) when is_boolean(value) do
    {:ok, value}
  end

  defp autonumeric_value(:character, value) when value in [nil, false] do
    {:ok, nil}
  end

  defp autonumeric_value(:character, value) when is_binary(value) do
    if character?(value) do
      {:ok, value}
    else
      :error
    end
  end

  defp autonumeric_value(:padding, value) when is_boolean(value) do
    {:ok, value}
  end

  defp autonumeric_value(:padding, :floats) do
    {:ok, "floats"}
  end

  defp autonumeric_value(:padding, value)
       when is_integer(value) and value > 0 and value <= @max_padding do
    {:ok, value}
  end

  defp autonumeric_value(:step, :progressive) do
    {:ok, "progressive"}
  end

  defp autonumeric_value(:step, value) when is_integer(value) and value > 0 do
    autonumeric_value(:step, Decimal.new(value))
  end

  defp autonumeric_value(:step, value) when is_float(value) and value > 0 do
    autonumeric_value(:step, Decimal.from_float(value))
  end

  # A finite, positive decimal, written without an exponent as
  # AutoNumeric requires. The exponent and coefficient are bounded
  # first, so a step such as `1E+1000000000` costs nothing and one
  # Decimal cannot write is refused rather than raising.
  defp autonumeric_value(:step, %Decimal{sign: 1, coef: coef, exp: exp} = value)
       when is_integer(coef) and coef > 0 and coef < @max_step_coefficient and
              abs(exp) <= @max_step_digits do
    digits = byte_size(Integer.to_string(coef))

    if digits + abs(exp) <= @max_step_digits do
      {:ok, Decimal.to_string(value, :normal)}
    else
      :error
    end
  end

  defp autonumeric_value({:enum, values}, value) do
    Map.fetch(values, value)
  end

  defp autonumeric_value(_kind, _value) do
    :error
  end

  # One punctuation mark or symbol. AutoNumeric also splits pasted
  # text on the alternative, so a letter ("e" turns "1e5" into 15),
  # a digit, a space, a mark or an invisible character would change
  # the amount, and a dash, a sign or a parenthesis would be read
  # as a minus sign by the hook's paste handling. The patterns are
  # written inline: a compiled regex cannot be stored in a module
  # attribute on OTP 28 and later.
  defp character?(value) do
    String.valid?(value) and match?([_], String.codepoints(value)) and
      Regex.match?(~r/^[\p{P}\p{S}]$/u, value) and
      not Regex.match?(~r/^[\p{Pd}+\x{2212}()]$/u, value)
  end

  defp encode_entries([]) do
    nil
  end

  # `:json` writes `nil` as the string "nil", so AutoNumeric's
  # `null` is written as the atom `:null`.
  defp encode_entries([_ | _] = entries) do
    entries
    |> Map.new(&json_null/1)
    |> :json.encode()
    |> IO.iodata_to_binary()
  end

  defp json_null({name, nil}) do
    {name, :null}
  end

  defp json_null(entry) do
    entry
  end
end
