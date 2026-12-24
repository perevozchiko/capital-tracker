import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { readAmount, settleAmount } from '../web/js/amount-input.js';

const vectors = JSON.parse(
  readFileSync(new URL('./fixtures/money-vectors.json', import.meta.url)),
).parse_money;

test('plain amounts are read exactly like the shared money vectors', () => {
  for (const { input, minor, error } of vectors) {
    // The one deliberate addition: unambiguous thousands separators.
    if (input === '1,000.00') continue;
    if (error) assert.throws(() => readAmount(input, 'EUR'), undefined, input);
    else assert.equal(readAmount(input, 'EUR'), minor, input);
  }
});

test('bank formats are accepted only when they have one meaning', () => {
  for (const [input, currency, minor] of [
    ['1,000.00', 'EUR', '100000'],
    ['1.234.567,8', 'EUR', '123456780'],
    ['1,234,567', 'EUR', '123456700'],
    ["1'234.50", 'EUR', '123450'],
    ['\u22121\u00a0234,56\u00a0€', 'EUR', '-123456'],
    ['-$5,600.00', 'USD', '-560000'],
    ['117.200,00 RSD', 'RSD', '11720000'],
  ])
    assert.equal(readAmount(input, currency), minor, input);
  for (const [input, currency] of [
    ['1,234', 'EUR'],
    ['1.234', 'EUR'],
    ['1,23,456.00', 'EUR'],
    ['$100', 'EUR'],
    ['100 €', 'USD'],
    ['12€34', 'EUR'],
    ['€', 'EUR'],
  ])
    assert.throws(() => readAmount(input, currency), undefined, input);
});

test('sums are exact and stay inside the supported range', () => {
  assert.equal(readAmount('1200+350,50', 'EUR'), '155050');
  assert.equal(readAmount('0.1 + 0.2', 'EUR'), '30');
  assert.equal(readAmount('-100 - 1,234.56', 'EUR'), '-133456');
  for (const input of ['5+', '1--2', '1+-2', '2*3', '90000000000000+0.01'])
    assert.throws(() => readAmount(input, 'EUR'), undefined, input);
});

test('leaving a field rewrites only sums and pasted formats', () => {
  const settle = (value) => {
    const input = { value };
    settleAmount(input, 'EUR');
    return input.value;
  };
  for (const value of ['', '10', '100,50', '-1.01', '1 234.56', '1e3', '5+'])
    assert.equal(settle(value), value);
  assert.equal(settle('1200+350'), '1550.00');
  assert.equal(settle('1.234,56 €'), '1234.56');
});
