import { t } from './messages.js';
import { minorToInput, parseMoney } from './format.js';

// What people paste from a bank, and short sums, on top of the strict parser.
// parseMoney stays the shared definition of a plain amount (see
// tests/fixtures/money-vectors.json); everything here is reduced to it.
const LIMIT = 9000000000000000n;
const symbols = {
  EUR: ['EUR', '€'],
  USD: ['USD', 'US$', '$'],
  RSD: ['RSD', 'дин', 'din'],
  RUB: ['RUB', 'руб', '₽'],
  TRY: ['TRY', 'TL', '₺'],
};
const plainAmount = /^-?[\d ]+(?:[.,]\d{1,2})?$/;

// Only the field's own currency is accepted: "$100" in a EUR account is a slip.
function withoutCurrency(text, currency) {
  let result = text;
  for (const symbol of symbols[currency] || []) {
    const pattern = symbol.replace(/[$]/g, '\\$&');
    result = result.replace(new RegExp(pattern, 'gi'), ' ');
  }
  return result;
}

// A thousands separator is recognised only when it cannot be a decimal one:
// next to the other separator, repeated, or an apostrophe. "1,234" stays
// ambiguous and is rejected by parseMoney.
function withoutGrouping(term) {
  const grouped = (separator, decimal) =>
    new RegExp(`^\\d{1,3}(?:${separator}\\d{3})+(?:${decimal}\\d{1,2})?$`).test(
      term,
    );
  const repeated = (separator) =>
    new RegExp(`^\\d{1,3}(?:${separator}\\d{3}){2,}$`).test(term);
  if (term.includes("'") && grouped("'", '[.,]'))
    return term.replaceAll("'", '');
  if (term.includes(',') && term.includes('.')) {
    if (grouped(',', '\\.')) return term.replaceAll(',', '');
    if (grouped('\\.', ',')) return term.replaceAll('.', '');
  }
  if (repeated(',')) return term.replaceAll(',', '');
  if (repeated('\\.')) return term.replaceAll('.', '');
  return term;
}

// Returns minor units as a string, null for an empty field, or throws.
export function readAmount(raw, currency) {
  const text = withoutCurrency(
    raw
      .replace(/[\u00a0\u2009\u202f]/g, ' ')
      .replace(/[\u2212\u2013]/g, '-')
      .replace(/\u2019/g, "'"),
    currency,
  ).trim();
  if (!text) {
    if (raw.trim()) throw new Error(t('invalidAmount'));
    return null;
  }
  if (!/^-?[^+-]+(?:[+-][^+-]+)*$/.test(text))
    throw new Error(t('invalidAmount'));
  let total = 0n;
  for (const [, sign, term] of text.matchAll(/([+-]?)([^+-]+)/g)) {
    const minor = parseMoney(withoutGrouping(term.trim()));
    if (minor == null) throw new Error(t('invalidAmount'));
    total += sign === '-' ? -BigInt(minor) : BigInt(minor);
  }
  if (total > LIMIT || total < -LIMIT) throw new Error(t('invalidAmount'));
  return String(total);
}

// Replace a sum or a pasted amount with its value once the field is left, so
// the number that will be saved is visible. Plain input is never rewritten.
export function settleAmount(input, currency) {
  if (!input.value.trim() || plainAmount.test(input.value.trim())) return;
  try {
    input.value = minorToInput(readAmount(input.value, currency));
  } catch {
    // Leave the text as typed; saving reports the problem.
  }
}
