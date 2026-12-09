defmodule Money.Input.FormatterOptionsError do
  @moduledoc """
  Returned by `Money.Input.FormatterOptions.validate/1` when a
  formatter option is unknown or has a value it does not accept.

  `:option` is the option name as the caller gave it, `:value` the
  value given for it, and `:reason` is `:unknown_option`,
  `:invalid_value` or `:not_options` (the options were not a map or
  a keyword list).

  """

  defexception [:option, :value, :reason, :expected]

  @type t :: %__MODULE__{
          option: term(),
          value: term(),
          reason: :unknown_option | :invalid_value | :not_options,
          expected: String.t() | nil
        }

  @impl true
  def exception(bindings) when is_list(bindings) do
    struct!(__MODULE__, bindings)
  end

  @impl true
  def message(%__MODULE__{reason: :not_options, value: value}) do
    "Formatter options must be a map or a keyword list, got: #{inspect(value)}"
  end

  def message(%__MODULE__{reason: :unknown_option, option: option}) do
    "Unknown formatter option #{inspect(option)}"
  end

  def message(%__MODULE__{option: option, value: value, expected: expected}) do
    "Invalid value #{inspect(value)} for formatter option #{inspect(option)}; expected #{expected}"
  end
end
