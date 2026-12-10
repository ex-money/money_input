// MoneyInput Phoenix LiveView hooks.
//
// Exports two hooks:
//
//   MoneyInput      — locale-aware live formatting with
//                     currency-aware precision
//   CurrencyPicker  — searchable currency picker (recents, sheet,
//                     keyboard nav, flag glyphs)
//
// AutoNumeric (https://autonumeric.org/) is a *peer* dependency.
// Install it in the host app:
//
//   npm install autonumeric
//
// And expose it on window before importing these hooks, or pass it
// in via `MoneyInputHooks.configure({ AutoNumeric })` before
// constructing your LiveSocket. When AutoNumeric isn't available
// the hooks degrade to the Path A baseline: the input still works,
// the server-side parser still accepts whatever the user typed,
// but live formatting and cursor preservation are off.

let AutoNumericCtor =
  (typeof window !== "undefined" && window.AutoNumeric) || null;

/** Inject a specific AutoNumeric constructor (for bundlers that
 *  don't put it on window). Call this before `new LiveSocket`. */
export function configure({ AutoNumeric }) {
  AutoNumericCtor = AutoNumeric || AutoNumericCtor;
}

// ── Number / money hooks ──────────────────────────────────────

function readData(el) {
  const d = el.dataset;
  const num = (v) => (v == null || v === "" ? null : Number(v));
  return {
    locale: d.locale || "en",
    decimal: d.decimal || ".",
    group: d.group || ",",
    grouping: d.grouping || "3,3",
    minus: d.minus || "-",
    numberSystem: d.numberSystem || "latn",
    integer: d.integer === "true",
    decimals: num(d.decimals),
    isoDigits: num(d.isoDigits),
    currency: d.currency || null,
    symbolPosition: d.symbolPosition || "prefix",
    formatterOptions: readFormatterOptions(d.formatterOptions),
  };
}

// The AutoNumeric options a caller may set with the component's
// `:formatter_options` attribute, which the server validates and
// renders as `data-formatter-options`. Everything else AutoNumeric
// is given (separators, grouping, minus sign, decimals, bounds)
// comes from the locale and the currency, so that the server reads
// back the amount the field writes. Any other key is ignored.
const FORMATTER_OPTIONS = new Set([
  "decimalCharacterAlternative",
  "allowDecimalPadding",
  "alwaysAllowDecimalCharacter",
  "caretPositionOnFocus",
  "selectOnFocus",
  "selectNumberOnly",
  "modifyValueOnWheel",
  "wheelStep",
  "modifyValueOnUpDownArrow",
  "upDownStep",
  "emptyInputBehavior",
  "leadingZero",
  "onInvalidPaste",
  "showOnlyNumbersOnFocus",
  "showWarnings",
]);

// The `emptyInputBehavior` values that show one of AutoNumeric's
// bounds.
const BOUND_BEHAVIORS = new Set(["min", "max"]);

function readFormatterOptions(json) {
  if (!json) return {};
  let parsed;
  try {
    parsed = JSON.parse(json);
  } catch (_) {
    return {};
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return {};
  const options = {};
  for (const [name, value] of Object.entries(parsed)) {
    if (FORMATTER_OPTIONS.has(name)) options[name] = value;
  }
  // AutoNumeric's bounds are not the field's (see
  // `buildAutoNumericOptions`), so an empty field may not show them.
  if (BOUND_BEHAVIORS.has(options.emptyInputBehavior)) delete options.emptyInputBehavior;
  return options;
}

// AutoNumeric takes a minus sign of exactly one character. CLDR
// wraps the minus in direction marks in many locales (ar, he, fa,
// ckb, sd: "‎-", "؜-", "‎−"), which AutoNumeric
// rejects by throwing. Drop the marks, and use "-" if anything
// other than one character is left.
const DIRECTION_MARKS = /[‎‏؜]/g;

// Every minus sign a user may paste: hyphen-minus, minus, en and em
// dashes, and the small and fullwidth hyphen-minus of East Asian text.
const MINUS_SIGNS = /[-\u2212\u2013\u2014\ufe63\uff0d]/g;

// The most fraction digits a field is widened to for a paste. A
// paste with more is left to the server as text.
const MAX_PASTED_DECIMALS = 6144;

function autoNumericMinus(minus) {
  const bare = (minus || "-").replace(DIRECTION_MARKS, "");
  return [...bare].length === 1 ? bare : "-";
}

// AutoNumeric only writes Latin digits. Locales with digits of
// their own (ar-BH, fa, bn, mr…) render the amount in those
// digits, and the server cannot read Latin digits back with
// Arabic separators, so those fields stay plain inputs.
function latinDigits(data) {
  return data.numberSystem === "latn";
}

// AutoNumeric's group spacing for the grouping the server writes
// the amount with, from `data-grouping` ("first,rest"). "2t" is
// the Indian system (12,34,567); `tok` groups in twos. Anything
// else groups in threes.
const GROUP_SPACING = { "3,3": "3", "3,2": "2t", "2,2": "2", "4,4": "4" };

function autoNumericGroupSpacing(grouping) {
  return GROUP_SPACING[grouping] || "3";
}

// Fraction digits in a plain amount, without trailing zeros:
// "1.2345" has 4, "1234.50" has 1.
function amountDecimals(amount) {
  const fraction = (amount || "").split(".")[1] || "";
  return fraction.replace(/0+$/, "").length;
}

// The other of "." and "," types the decimal separator, unless it is
// the locale's group separator: in en and de it is, and a typed
// `1,000` or `1.000` would be read as 1.
function decimalAlternative(data) {
  const alternative = data.decimal === "." ? "," : ".";
  return alternative === data.group ? null : alternative;
}

// The currency's digits, or more when the server's amount has
// more: AutoNumeric rounds to `decimalPlaces` when it is handed
// the amount, and the rounded value would be saved. The server
// shows such an amount whole for the validator to report.
function buildAutoNumericOptions(data, kind, amount) {
  const configured =
    kind === "money"
      ? data.isoDigits ?? 2
      : data.decimals ?? (data.integer ? 0 : 6);
  const decimals = Math.max(configured, amountDecimals(amount));

  const opts = {
    decimalCharacter: data.decimal,
    digitGroupSeparator: data.group,
    decimalCharacterAlternative: decimalAlternative(data),
    negativeSignCharacter: autoNumericMinus(data.minus),
    decimalPlaces: decimals,
    decimalPlacesShownOnFocus: decimals,
    decimalPlacesShownOnBlur: decimals,
    allowDecimalPadding: false,
    currencySymbol: "",
    selectOnFocus: false,
    modifyValueOnWheel: false,
    // The bounds are the server's to check, as in a plain input:
    // AutoNumeric refused a keystroke whose amount on the way was out
    // of range (typing 25 with `min` 18 left the field empty), cut
    // 150 to 15 under `max` 100 and an amount to 13 digits under its
    // default bound, and dropped a typed minus sign whenever the
    // minimum was not negative. It is given bounds it ignores, the
    // minimum negative.
    minimumValue: "-10000000000000",
    maximumValue: "10000000000000",
    overrideMinMaxLimits: "ignore",
    onInvalidPaste: "clamp",
    digitalGroupSpacing: autoNumericGroupSpacing(data.grouping),
  };
  const options = { ...formatterDefaults(), ...opts, ...data.formatterOptions };
  // A caller's alternative may not be the group separator either.
  if (options.decimalCharacterAlternative === options.digitGroupSeparator) {
    options.decimalCharacterAlternative = null;
  }
  return options;
}

// AutoNumeric's `update()` merges what it is given into the
// current settings, so a formatter option a patch takes away
// would keep its old value. Every allow-listed option therefore
// starts from AutoNumeric's own default.
function formatterDefaults() {
  const defaults =
    (AutoNumericCtor &&
      typeof AutoNumericCtor.getDefaultConfig === "function" &&
      AutoNumericCtor.getDefaultConfig()) ||
    {};
  const options = {};
  for (const name of FORMATTER_OPTIONS) {
    if (name in defaults) options[name] = defaults[name];
  }
  return options;
}

function cssEscape(value) {
  if (window.CSS && CSS.escape) return CSS.escape(value);
  return value.replace(/[^a-zA-Z0-9_-]/g, "\\$&");
}

// Deliberately *no* submit-time canonicalisation. The form value
// is the user's locale-formatted string as they see it on screen.
// The server-side cast uses the locale option to parse it. This
// keeps the wire format identical whether or not AutoNumeric is
// loaded — no canonical-vs-locale-formatted ambiguity for the
// server to puzzle out.
function mountInput(hook, kind) {
  hook.input = hook.el.querySelector("input.money-input-field");
  if (!hook.input) return;

  hook.kind = kind;
  hook.data = readData(hook.el);
  if (kind === "money") watchCurrencyChange(hook);

  if (AutoNumericCtor && latinDigits(hook.data)) {
    startAutoNumeric(hook);
  } else {
    usePlainInput(hook);
  }
}

// Start AutoNumeric on the field: when the hook mounts, and again
// when a patch brings back a locale AutoNumeric can format after
// the field was a plain input.
function startAutoNumeric(hook) {
  stopPlainInput(hook);
  hook.options = buildAutoNumericOptions(hook.data, hook.kind, hook.input.dataset.amount);

  // Start from the plain amount the server renders in
  // `data-amount` ("1234.56"), not from the formatted text,
  // which can carry direction marks, and in which a grouped
  // integer such as "1.234" reads as 1.234. Passing the amount
  // to the constructor does not help either: it is parsed with
  // the locale's separators, so "1234.56" becomes 123456 in de.
  // Start AutoNumeric on an empty field and hand it the amount
  // with `set()`, which reads a plain decimal. With no
  // `data-amount`, AutoNumeric reads the element's own value as
  // before.
  const amount = hook.input.dataset.amount;
  const valueAttribute = hook.input.getAttribute("value");
  const serverValue = hook.input.value;
  if (amount !== undefined) hook.input.value = "";

  // `input.form` is null by the time LiveView calls `destroyed()`,
  // so keep the form for the removal.
  hook.anForm = hook.input.form;
  markFormForStart(hook.anForm);

  try {
    hook.an = new AutoNumericCtor(hook.input, hook.options);
    rememberFormHandler(hook.anForm);
    if (amount !== undefined) hook.an.set(amount);
  } catch (error) {
    // AutoNumeric throws on separators it cannot display, such
    // as the nqo, gez and ff-Adlm group separators. Keep the
    // server's text and fall back to the plain input: a blank
    // field would submit no amount.
    if (hook.an) removeAutoNumeric(hook.an, hook.anForm);
    hook.input.value = serverValue;
    restoreValueAttribute(hook.input, valueAttribute);
    disableAutoNumeric(hook, error);
    return;
  }

  watchAutoNumericPaste(hook);

  if (amount !== undefined) {
    // AutoNumeric copied the emptied value into the `value`
    // attribute. Put the server's text back: a form reset
    // restores from it, and LiveView sends the reset value to
    // the server.
    restoreValueAttribute(hook.input, valueAttribute);

    // On reset AutoNumeric re-reads that text with `set()`, which
    // cannot parse the direction marks it carries in ar and he,
    // and blanks the field. Hand it the server's plain amount
    // once AutoNumeric has finished its own reset.
    if (hook.input.form && !hook.onReset) {
      hook.form = hook.input.form;
      hook.onReset = () => setTimeout(() => resetInput(hook), 0);
      hook.form.addEventListener("reset", hook.onReset);
    }
  }
}

// Listen for currency changes from a sibling picker so the input's
// precision can adapt mid-input.
function watchCurrencyChange(hook) {
  hook.onCurrencyChange = (event) => {
    const newCurrency = event.detail && event.detail.currency;
    const newDigits = event.detail && event.detail.isoDigits;
    if (newCurrency) hook.el.dataset.currency = newCurrency;
    if (typeof newDigits === "number" && hook.an) {
      // Never fewer than the amount the field holds, which
      // AutoNumeric would round to them at once.
      const digits = Math.max(newDigits, amountDecimals(hook.an.getNumericString()));
      hook.an.update({
        decimalPlaces: digits,
        decimalPlacesShownOnFocus: digits,
        decimalPlacesShownOnBlur: digits,
      });
    }
  };
  hook.el.addEventListener("money-input:currency-change", hook.onCurrencyChange);
}

// LiveView rewrites the value of an unfocused input on every
// patch without telling AutoNumeric, which keeps its own copy of
// the number. AutoNumeric rewrites the field from that copy on
// mouseleave, focus and blur, so a stale copy blanks the field
// or brings back an old amount. Re-read the locale data and the
// server's amount after each patch and hand them to AutoNumeric.
function syncInput(hook) {
  if (!hook.input) return;

  hook.data = readData(hook.el);
  if (!AutoNumericCtor) return;

  // The patch switched to a locale with its own digits.
  if (!latinDigits(hook.data)) {
    if (hook.an) {
      removeAutoNumeric(hook.an, hook.anForm);
      hook.an = null;
      usePlainInput(hook);
    }
    return;
  }

  // A plain input in a locale AutoNumeric can format: the patch
  // switched back from a locale with digits of its own, or brought
  // options or an amount other than those AutoNumeric last
  // rejected. Start it once the user has left the field, so their
  // typing is not replaced.
  if (!hook.an) {
    const focused = document.activeElement === hook.input;
    if (!focused && startKey(hook) !== hook.failedKey) startAutoNumeric(hook);
    return;
  }

  // The decimals are never narrowed below those of the amount the
  // field holds, since AutoNumeric rounds it to them at once: a
  // pasted 1.239 in a USD field became 1.24 at the next patch while
  // the user was still in the field.
  const amount = hook.input.dataset.amount;
  const held = hook.an.getNumericString();
  const widest = amountDecimals(held) > amountDecimals(amount) ? held : amount;
  const options = buildAutoNumericOptions(hook.data, hook.kind, widest);
  if (JSON.stringify(options) !== JSON.stringify(hook.options)) {
    hook.options = options;
    try {
      hook.an.update(options);
    } catch (error) {
      // The patch switched to a locale whose separators
      // AutoNumeric cannot display. Leave LiveView's value.
      failInput(hook, error);
      return;
    }
  }

  // LiveView leaves a focused input's value alone, so the user's
  // typing stays authoritative until they leave the field.
  if (document.activeElement === hook.input) return;

  // No `data-amount` and a non-empty value means the server
  // predates `data-amount`; keep the previous behaviour.
  if (amount === undefined && hook.input.value !== "") return;

  const target = amount === undefined ? "" : amount;
  const inSync =
    hook.an.getNumericString() === target &&
    hook.input.value === hook.an.getFormatted();
  if (inSync) return;

  try {
    hook.an.set(target);
  } catch (error) {
    // AutoNumeric refused the server's amount. Leave LiveView's
    // value.
    failInput(hook, error);
  }
}

// Put back the `value` attribute AutoNumeric overwrote when it
// started on the emptied field.
function restoreValueAttribute(input, valueAttribute) {
  if (valueAttribute === null) {
    input.removeAttribute("value");
  } else {
    input.setAttribute("value", valueAttribute);
  }
}

// AutoNumeric threw after it started. Remove it, keeping the text
// in the field, and fall back to the plain input.
function failInput(hook, error) {
  const value = hook.input.value;
  removeAutoNumeric(hook.an, hook.anForm);
  hook.input.value = value;
  disableAutoNumeric(hook, error);
}

// ── AutoNumeric's form marks ──────────────────────────────────
//
// AutoNumeric counts its fields on the parent <form> in
// `data-an-count` and names the form's submit and reset handlers in
// `data-an-form-handler`. The server renders neither, so a LiveView
// patch of the form removes both. AutoNumeric's `remove()` then
// throws ("The AutoNumeric object count on the form is incoherent")
// and leaves the field half torn down, and the next field to start
// attaches a second pair of form handlers. The hook therefore keeps
// one pair of handlers per form for the form's lifetime: it puts the
// marks back before each start, so AutoNumeric counts the field
// instead of attaching new handlers, and before each removal, with
// a count that keeps the handlers in place.
const formHandlerNames = new WeakMap();

function rememberFormHandler(form) {
  if (form && form.dataset.anFormHandler) {
    formHandlerNames.set(form, form.dataset.anFormHandler);
  }
}

function knownFormHandler(form) {
  const name = formHandlerNames.get(form);
  const handlers = window.aNFormHandlerMap;
  if (name === undefined || !handlers || !handlers.has(name)) return null;
  return name;
}

function markFormForStart(form) {
  if (!form) return;
  const name = knownFormHandler(form);
  if (name === null) {
    form.removeAttribute("data-an-count");
    form.removeAttribute("data-an-form-handler");
    return;
  }
  const count = Number(form.dataset.anCount) || 0;
  form.dataset.anFormHandler = name;
  form.dataset.anCount = String(Math.max(1, count));
}

function removeAutoNumeric(an, form) {
  const name = form ? knownFormHandler(form) : null;
  if (name !== null) {
    const count = Number(form.dataset.anCount) || 0;
    form.dataset.anFormHandler = name;
    form.dataset.anCount = String(Math.max(2, count));
  }
  try {
    an.remove();
  } catch (error) {
    console.warn("MoneyInput: AutoNumeric did not detach cleanly.", error);
  }
}

// Without AutoNumeric the form still submits and the server-side
// parser still accepts the locale-typed string. Only the live
// formatting and cursor preservation are lost.
function usePlainInput(hook) {
  if (hook.onPaste) return;
  hook.onPaste = (event) => paste_sanitize(event, hook.data);
  hook.input.addEventListener("paste", hook.onPaste);
}

function stopPlainInput(hook) {
  if (!hook.onPaste) return;
  hook.input.removeEventListener("paste", hook.onPaste);
  hook.onPaste = null;
}

// What AutoNumeric would be started with: its options and the
// server's amount. A field AutoNumeric rejected is not started
// again until a patch changes one of them.
function startKey(hook) {
  const amount = hook.input.dataset.amount;
  return JSON.stringify([buildAutoNumericOptions(hook.data, hook.kind, amount), amount ?? null]);
}

function disableAutoNumeric(hook, error) {
  hook.an = null;
  hook.failedKey = startKey(hook);
  console.warn(
    "MoneyInput: AutoNumeric rejected the options or amount for locale " +
      `${hook.data.locale}; live formatting is off for this field.`,
    error,
  );
  usePlainInput(hook);
}

function resetInput(hook) {
  const amount = hook.input.dataset.amount;
  if (!hook.an || amount === undefined) return;

  try {
    hook.an.set(amount);
  } catch (error) {
    failInput(hook, error);
  }
}

function destroyInput(hook) {
  if (hook.an) removeAutoNumeric(hook.an, hook.anForm);
  if (hook.onAutoNumericPaste)
    hook.input.removeEventListener("paste", hook.onAutoNumericPaste, true);
  if (hook.onUnhandledPaste)
    hook.input.removeEventListener("beforeinput", hook.onUnhandledPaste, true);
  if (hook.onPaste) hook.input.removeEventListener("paste", hook.onPaste);
  if (hook.onReset) hook.form.removeEventListener("reset", hook.onReset);
  if (hook.onCurrencyChange)
    hook.el.removeEventListener(
      "money-input:currency-change",
      hook.onCurrencyChange,
    );
}

// AutoNumeric drops a minus sign it does not use, reads an amount in
// parentheses as positive and ignores a minus after the amount, so
// "\u221245", "\u201345", "\uff0d45", "(45)" and "45-" would paste as
// 45 or not at all. Text for AutoNumeric has every minus sign a user
// may paste, and the parentheses, written as the field's own minus
// in front of the amount. Direction marks, which AutoNumeric drops
// anyway, go first so that a trailing minus is found. Rewriting text
// this function wrote changes nothing.
function forAutoNumeric(text, minus) {
  const signed = text
    .replace(DIRECTION_MARKS, "")
    .trim()
    .replace(MINUS_SIGNS, minus)
    .replace(/^\(\s*(.*?)\s*\)$/, minus + "$1");
  if (signed.startsWith(minus) || !signed.endsWith(minus)) return signed;
  return minus + signed.slice(0, -minus.length).trim();
}

// AutoNumeric drops its decimal alternative from a paste, though it
// reads it as the decimal separator when it is typed, so "12.5"
// pasted into a field that writes "12,5" became 125. Text with one
// alternative and no decimal separator has it as the decimal
// separator; in any other text it is grouping, and is dropped.
function withDecimalAlternative(text, decimal, alternative) {
  if (!alternative || alternative === decimal) return text;
  const parts = text.split(alternative);
  if (parts.length === 1) return text;
  if (parts.length === 2 && !text.includes(decimal)) return parts.join(decimal);
  return parts.join("");
}

// The pasted text as AutoNumeric is given it. Cleaning text this
// function wrote changes nothing.
function pastedForAutoNumeric(hook, text) {
  const settings = hook.an.getSettings();
  return withDecimalAlternative(
    forAutoNumeric(text, autoNumericMinus(hook.data.minus)),
    settings.decimalCharacter,
    settings.decimalCharacterAlternative,
  );
}

// A capture listener runs before AutoNumeric's own, and hands the
// cleaned text to AutoNumeric as a new paste event, which it reads
// as it reads any paste (and which passes through here unchanged).
// Once AutoNumeric is gone the field is a plain input, and
// `paste_sanitize` cleans the paste instead.
function watchAutoNumericPaste(hook) {
  if (hook.onAutoNumericPaste) return;
  hook.onAutoNumericPaste = (event) => {
    if (!hook.an || typeof DataTransfer !== "function") return;
    const text = (event.clipboardData || window.clipboardData)?.getData("text");
    if (!text) return;
    const cleaned = pastedForAutoNumeric(hook, text);
    if (!fitPastedDecimals(hook, cleaned)) {
      event.preventDefault();
      event.stopImmediatePropagation();
      insertPaste(hook.input, forPlainInput(text));
      return;
    }
    if (cleaned === text) return;
    event.preventDefault();
    event.stopImmediatePropagation();
    const data = new DataTransfer();
    data.setData("text/plain", cleaned);
    hook.input.dispatchEvent(
      new ClipboardEvent("paste", { clipboardData: data, bubbles: true, cancelable: true }),
    );
  };
  hook.input.addEventListener("paste", hook.onAutoNumericPaste, true);
  hook.onUnhandledPaste = (event) => pasteAutoNumericMissed(hook, event);
  hook.input.addEventListener("beforeinput", hook.onUnhandledPaste, true);
}

// Some browser extensions (StopTheMadness, for one) stop every
// `paste` event before the page sees it. AutoNumeric then misses
// the paste, the browser inserts the text itself, and AutoNumeric
// puts its own amount back when the user leaves the field. The
// browser's `beforeinput` for that insertion still arrives, and
// only when the paste was not cancelled, which AutoNumeric always
// does with a paste it reads. Cancel the insertion and hand the
// text to AutoNumeric as a paste; when that paste is stopped too
// (AutoNumeric did not cancel it), set the amount the text gives.
function pasteAutoNumericMissed(hook, event) {
  if (!hook.an || event.inputType !== "insertFromPaste") return;
  const text = event.dataTransfer?.getData("text/plain") || event.data || "";
  if (!text) return;
  event.preventDefault();
  const cleaned = pastedForAutoNumeric(hook, text);
  if (typeof DataTransfer === "function") {
    const data = new DataTransfer();
    data.setData("text/plain", cleaned);
    const paste = new ClipboardEvent("paste", {
      clipboardData: data,
      bubbles: true,
      cancelable: true,
    });
    if (!hook.input.dispatchEvent(paste) || !hook.an) return;
  }
  if (!fitPastedDecimals(hook, cleaned)) {
    insertPaste(hook.input, forPlainInput(text));
    return;
  }
  setPastedAmount(hook, cleaned);
}

// The field's text once `text` replaces its selection.
function withPasteInPlace(input, text) {
  const start = input.selectionStart ?? input.value.length;
  const end = input.selectionEnd ?? start;
  return input.value.slice(0, start) + text + input.value.slice(end);
}

// The digits after the one decimal separator in `text`; none when
// it has no decimal separator, or more than one.
function fractionDigits(text, decimal) {
  const parts = text.split(decimal);
  if (parts.length !== 2) return 0;
  return (parts[1].match(/[0-9]/g) || []).length;
}

// AutoNumeric rounds a paste to the field's decimals: "1.239"
// pasted into a USD field became 1.24 and "12.5" into a JPY field
// 13, and so did digits pasted after those already in the field.
// The field is widened to the paste, so the amount pasted is the
// amount shown and submitted, and the server's validator reports an
// amount with more digits than its currency. A paste wider than the
// field can be widened to leaves the field a plain input, for the
// server to read. Returns whether AutoNumeric still formats the
// field.
function fitPastedDecimals(hook, text) {
  const settings = hook.an.getSettings();
  const decimal = settings.decimalCharacter;
  const needed = Math.max(
    fractionDigits(text, decimal),
    fractionDigits(withPasteInPlace(hook.input, text), decimal),
  );
  if (needed <= Number(settings.decimalPlaces)) return true;
  if (needed <= MAX_PASTED_DECIMALS) {
    const widened = {
      decimalPlaces: needed,
      decimalPlacesShownOnFocus: needed,
      decimalPlacesShownOnBlur: needed,
    };
    try {
      hook.an.update(widened);
      hook.options = { ...hook.options, ...widened };
      return true;
    } catch (error) {
      failInput(hook, error);
      return false;
    }
  }
  const value = hook.input.value;
  removeAutoNumeric(hook.an, hook.anForm);
  hook.input.value = value;
  hook.an = null;
  hook.failedKey = startKey(hook);
  usePlainInput(hook);
  return false;
}

// The amount the field would hold with the pasted text in place of
// the selection. Like AutoNumeric's own paste, it keeps the digits,
// the decimal and group separators and the minus sign, dropping a
// currency symbol or code, and reads the rest in the field's
// settings. Text that leaves no amount leaves the field as it was, as AutoNumeric leaves a paste
// it refuses. (`unformat` returns NaN for some text it cannot
// read, and passes other text, such as "4-5", through unchanged.)
function setPastedAmount(hook, text) {
  const input = hook.input;
  const settings = hook.an.getSettings();
  const kept = Array.from(withPasteInPlace(input, text))
    .filter(
      (character) =>
        (character >= "0" && character <= "9") ||
        character === settings.decimalCharacter ||
        character === settings.digitGroupSeparator ||
        character === settings.negativeSignCharacter,
    )
    .join("");
  if (!/[0-9]/.test(kept)) return;
  const amount = AutoNumericCtor.unformat(kept, settings);
  if (typeof amount !== "string" || !/^-?\d+(\.\d+)?$/.test(amount)) return;
  try {
    hook.an.set(amount);
  } catch (_error) {
    return;
  }
  input.dispatchEvent(new Event("input", { bubbles: true }));
}

// Clean a paste into the plain input (no AutoNumeric, a locale
// with digits of its own, or one AutoNumeric rejected): dashes and
// accounting parentheses become a minus sign, and the ends are
// trimmed. ex_money reads en and em dashes as a minus sign in only
// some locales. Space characters are left alone, since it reads any
// of them as the group separator in a locale that groups with a
// space. Cancelling the paste also cancels the browser's `input`
// event, so fire one for `phx-change`.
function paste_sanitize(event, data) {
  const text = (event.clipboardData || window.clipboardData).getData("text");
  if (!text) return;
  event.preventDefault();
  insertPaste(event.target, forPlainInput(text));
}

function forPlainInput(text) {
  return text
    .trim()
    .replace(/[\u2212\u2013\u2014]/g, "-")
    .replace(/^\(\s*(.*?)\s*\)$/, "-$1");
}

// Write pasted text in place of the selection, as the browser
// would, with the `input` event `phx-change` listens for.
function insertPaste(input, text) {
  const start = input.selectionStart || 0;
  const end = input.selectionEnd || 0;
  input.value = input.value.slice(0, start) + text + input.value.slice(end);
  const cursor = start + text.length;
  input.setSelectionRange(cursor, cursor);
  input.dispatchEvent(new Event("input", { bubbles: true }));
}

export const MoneyInput = {
  mounted() {
    mountInput(this, "money");
  },
  updated() {
    syncInput(this);
  },
  destroyed() {
    destroyInput(this);
  },
};

// ── Currency picker ───────────────────────────────────────────

const RECENTS_KEY = "money_input:recents";
const SHEET_BREAKPOINT_PX = 640;

function loadRecents() {
  try {
    return JSON.parse(localStorage.getItem(RECENTS_KEY) || "[]");
  } catch (_) {
    return [];
  }
}

function saveRecents(list) {
  try {
    localStorage.setItem(RECENTS_KEY, JSON.stringify(list));
  } catch (_) {
    /* private mode etc — silently ignore */
  }
}

function pushRecent(code, limit) {
  const list = loadRecents().filter((c) => c !== code);
  list.unshift(code);
  saveRecents(list.slice(0, limit));
  return list;
}

export const CurrencyPicker = {
  mounted() {
    this.trigger = this.el.querySelector("[data-currency-picker-trigger]");
    this.overlay = this.el.querySelector("[data-currency-picker-overlay]");
    this.search = this.el.querySelector("[data-currency-picker-search]");
    this.list = this.el.querySelector("[data-currency-picker-list]");
    this.closeBtn = this.el.querySelector("[data-currency-picker-close]");
    this.valueInput = this.el.querySelector("[data-currency-picker-value]");
    this.empty = this.el.querySelector("[data-currency-picker-empty]");

    this.recentsLimit = parseInt(this.el.dataset.recentsLimit || "5", 10);
    this.variant = this.el.dataset.variant || "auto";

    this.onTriggerClick = (e) => {
      e.preventDefault();
      this.open();
    };
    this.onCloseClick = () => this.close();
    this.onSearchInput = () => this.filter();
    this.onListClick = (e) => {
      const row = e.target.closest("[data-currency-picker-row]");
      if (!row) return;
      // Prevent the click from bubbling to the document-level
      // outside-click handler attached in `open()`. If that
      // handler still runs, it calls `close()` with the default
      // `refocus: true`, which yanks focus back to the trigger
      // immediately after `selectCode` placed it on the paired
      // input. Browsers disagree on whether a listener removed
      // mid-dispatch fires for the same event, so be defensive.
      e.stopPropagation();
      e.preventDefault();
      this.selectCode(row.dataset.code);
    };
    this.onKeydown = (e) => this.handleKeydown(e);
    this.onDocClick = (e) => {
      if (!this.el.contains(e.target)) this.close();
    };

    this.trigger.addEventListener("click", this.onTriggerClick);
    this.closeBtn.addEventListener("click", this.onCloseClick);
    this.search.addEventListener("input", this.onSearchInput);
    this.list.addEventListener("click", this.onListClick);
    this.el.addEventListener("keydown", this.onKeydown);

    this.applyRecents();
    this.applySheetVariant();
  },

  destroyed() {
    this.trigger.removeEventListener("click", this.onTriggerClick);
    this.closeBtn.removeEventListener("click", this.onCloseClick);
    this.search.removeEventListener("input", this.onSearchInput);
    this.list.removeEventListener("click", this.onListClick);
    this.el.removeEventListener("keydown", this.onKeydown);
    document.removeEventListener("click", this.onDocClick);
  },

  applyRecents() {
    const recents = loadRecents().slice(0, this.recentsLimit);
    if (recents.length === 0) return;

    // Build (or refresh) a "Recents" section at the top of the
    // list. Implemented in JS so the server never sees user
    // localStorage state.
    let section = this.list.querySelector(".currency-picker-section-recents");
    if (!section) {
      section = document.createElement("li");
      section.className =
        "currency-picker-section currency-picker-section-recents";
      section.setAttribute("role", "presentation");
      section.textContent = "Recents";
      this.list.insertBefore(section, this.list.firstChild);
    }

    // Remove previous recent rows and reinsert clones in order.
    this.list
      .querySelectorAll("[data-currency-picker-row].is-recent")
      .forEach((node) => node.remove());

    let anchor = section.nextSibling;
    recents.forEach((code) => {
      const source = this.list.querySelector(
        `[data-currency-picker-row][data-code="${cssEscape(code)}"]`,
      );
      if (!source) return;
      const clone = source.cloneNode(true);
      clone.classList.add("is-recent");
      this.list.insertBefore(clone, anchor);
    });
  },

  applySheetVariant() {
    const useSheet =
      this.variant === "sheet" ||
      (this.variant === "auto" &&
        window.matchMedia(`(max-width: ${SHEET_BREAKPOINT_PX}px)`).matches);
    this.el.classList.toggle("is-sheet", useSheet);
  },

  open() {
    this.overlay.hidden = false;
    this.trigger.setAttribute("aria-expanded", "true");
    this.applySheetVariant();

    // The picker is rendered inside the money-input-wrapper,
    // which has `overflow: hidden` for its rounded corners. Float
    // the overlay with `position: fixed` so it escapes the clip
    // region. The sheet variant already uses position:fixed via
    // CSS and covers the whole viewport.
    if (!this.el.classList.contains("is-sheet")) {
      this.positionOverlay();
      this.repositionHandler = () => this.positionOverlay();
      window.addEventListener("resize", this.repositionHandler);
      window.addEventListener("scroll", this.repositionHandler, true);
    }

    setTimeout(() => {
      this.search.value = "";
      this.filter();
      this.search.focus();
      document.addEventListener("click", this.onDocClick);
    }, 0);
  },

  close({ refocus = true } = {}) {
    this.overlay.hidden = true;
    this.trigger.setAttribute("aria-expanded", "false");
    document.removeEventListener("click", this.onDocClick);
    if (this.repositionHandler) {
      window.removeEventListener("resize", this.repositionHandler);
      window.removeEventListener("scroll", this.repositionHandler, true);
      this.repositionHandler = null;
    }
    this.overlay.style.position = "";
    this.overlay.style.top = "";
    this.overlay.style.left = "";
    this.overlay.style.width = "";
    if (refocus) this.trigger.focus();
  },

  positionOverlay() {
    const rect = this.trigger.getBoundingClientRect();
    const overlayWidth = Math.max(rect.width, 320);
    const maxLeft = Math.max(8, window.innerWidth - overlayWidth - 8);
    this.overlay.style.position = "fixed";
    this.overlay.style.top = `${rect.bottom + 4}px`;
    this.overlay.style.left = `${Math.min(rect.left, maxLeft)}px`;
    this.overlay.style.width = `${overlayWidth}px`;
  },

  filter() {
    const term = this.search.value.trim().toLowerCase();
    const rows = this.list.querySelectorAll("[data-currency-picker-row]");
    let visible = 0;
    rows.forEach((row) => {
      const hay = `${row.dataset.code} ${row.dataset.name} ${row.dataset.country} ${row.dataset.symbol}`.toLowerCase();
      const match = !term || hay.includes(term);
      row.hidden = !match;
      if (match) visible++;
    });
    if (this.empty) this.empty.hidden = visible > 0;
  },

  selectCode(code) {
    if (!code) return;
    this.el.dataset.current = code;
    const codeNode = this.trigger.querySelector(".currency-picker-code");
    if (codeNode) codeNode.textContent = code;
    const flagNode = this.trigger.querySelector(".currency-picker-flag");
    const row = this.list.querySelector(
      `[data-currency-picker-row][data-code="${cssEscape(code)}"]`,
    );
    if (row && flagNode) {
      const newFlag = row.querySelector(".currency-picker-flag");
      if (newFlag) flagNode.textContent = newFlag.textContent;
    }
    if (this.valueInput) {
      this.valueInput.value = code;
      this.valueInput.dispatchEvent(new Event("change", { bubbles: true }));
    }

    // Walk up to the surrounding money-input wrapper (if any) and
    // notify it so the precision adapts immediately. The server
    // is also notified via the hidden input's change event so
    // `on_currency_change` events fire as expected.
    const wrapper = this.el.closest("[data-money-input]");
    if (wrapper) {
      const isoDigits = row && parseInt(row.dataset.isoDigits || "2", 10);
      wrapper.dispatchEvent(
        new CustomEvent("money-input:currency-change", {
          detail: { currency: code, isoDigits },
          bubbles: true,
        }),
      );
    }

    pushRecent(code, this.recentsLimit);

    // Hand focus back to the paired money input rather than the
    // trigger — picking a currency is almost always followed by
    // typing an amount, so dropping the user back into the
    // amount field is the right next action. Falls back to the
    // trigger when no paired input is found (the picker is being
    // used standalone, e.g. as a "show prices in" widget).
    const pairedInput = wrapper && wrapper.querySelector("input.money-input-field");
    if (pairedInput) {
      this.close({ refocus: false });
      pairedInput.focus();
      // Place the caret at the end so the next keystroke appends
      // rather than overwriting a partial number.
      const length = pairedInput.value.length;
      try {
        pairedInput.setSelectionRange(length, length);
      } catch (_) {
        // Not all input types support setSelectionRange; ignore.
      }
    } else {
      this.close();
    }
  },

  handleKeydown(e) {
    if (e.key === "Escape") {
      e.preventDefault();
      this.close();
      return;
    }
    if (this.overlay.hidden) return;
    if (e.key === "ArrowDown" || e.key === "ArrowUp") {
      e.preventDefault();
      const rows = Array.from(
        this.list.querySelectorAll("[data-currency-picker-row]"),
      ).filter((row) => !row.hidden);
      if (rows.length === 0) return;
      const focused = document.activeElement;
      let idx = rows.indexOf(focused);
      idx = (idx + (e.key === "ArrowDown" ? 1 : -1) + rows.length) % rows.length;
      rows[idx].focus();
    } else if (e.key === "Enter") {
      const focused = document.activeElement;
      if (focused && focused.dataset && focused.dataset.code) {
        e.preventDefault();
        this.selectCode(focused.dataset.code);
      }
    }
  },
};

export default { MoneyInput, CurrencyPicker, configure };
