// Sum exact converted amounts before rounding once to EUR cents, ties away
// from zero for positive and negative totals, like the Go finance package.
export function incomeTotal(entries) {
  let numerator = 0n,
    denominator = 1n;
  const gcd = (a, b) => {
    while (b) [a, b] = [b, a % b];
    return a < 0n ? -a : a;
  };
  for (const entry of entries) {
    const [whole, fraction = ''] = entry.rate.split('.');
    const rate = BigInt(whole) * 100000000n + BigInt(fraction.padEnd(8, '0'));
    if (rate <= 0n) throw new Error('Invalid exchange rate');
    const amount = BigInt(entry.amount_minor) * 100000000n;
    numerator = numerator * rate + amount * denominator;
    denominator *= rate;
    const factor = gcd(numerator, denominator);
    numerator /= factor;
    denominator /= factor;
  }
  const magnitude = numerator < 0n ? -numerator : numerator;
  const rounded = (magnitude * 2n + denominator) / (denominator * 2n);
  return (numerator < 0n ? -rounded : rounded).toString();
}
