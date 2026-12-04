import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import {
  money,
  parseMoney,
  percentBP,
  minorToInput,
} from '../web/js/format.js';
import { parseRateDecimal } from '../web/js/numbers.js';
import { incomeTotal } from '../web/js/income-math.js';

// The same vectors are checked by the Go finance package and the iOS client.
const vectors = JSON.parse(
  readFileSync(new URL('./fixtures/money-vectors.json', import.meta.url)),
);

test('shared vectors: money input parsing', () => {
  for (const v of vectors.parse_money) {
    if (v.error) assert.throws(() => parseMoney(v.input), v.input);
    else assert.equal(parseMoney(v.input), v.minor, v.input);
  }
});

test('shared vectors: exchange rate parsing', () => {
  for (const v of vectors.parse_rate) {
    if (v.error) assert.throws(() => parseRateDecimal(v.input), v.input);
    else assert.equal(parseRateDecimal(v.input), v.rate, v.input);
  }
});

test('shared vectors: money, input and percent display', () => {
  for (const v of vectors.format_money)
    assert.equal(money(v.minor, v.currency), v.text);
  for (const v of vectors.minor_to_input)
    assert.equal(minorToInput(v.minor), v.text);
  for (const v of vectors.format_percent_bp)
    assert.equal(percentBP(v.bp), v.text);
});

test('shared vectors: exact EUR totals for non-negative entries', () => {
  const nonNegative = vectors.total_eur_minor.filter((v) =>
    v.entries.every((e) => !e.amount_minor.startsWith('-')),
  );
  assert.ok(nonNegative.length > 5);
  for (const v of nonNegative)
    assert.equal(incomeTotal(v.entries), v.total_minor);
});
