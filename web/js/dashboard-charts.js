import { t } from './messages.js';
import {
  escapeHTML,
  monthLabel,
  nextMonth,
  money,
  moneyHTML,
} from './format.js';
import {
  amountsHidden,
  axisStep,
  barPath,
  descriptions,
  gridLines,
  plotWidth,
} from './chart.js';

const FLOW_MONTHS = 12;
const lastMonths = (end, count) =>
  Array.from({ length: count }, (_, i) => nextMonth(end, i + 1 - count)).filter(
    (month) => month >= '1900-01',
  );
const byMonth = (history) => new Map(history.map((p) => [p.month, p]));
const signed = (value) => moneyHTML(value, 'EUR', value > 0n ? '+' : '');

// Twelve small columns ending with the selected month. Decorative: the card
// already states the amount and its change.
function sparkline(history, end, series) {
  const saved = byMonth(history);
  const months = lastMonths(end, FLOW_MONTHS);
  const values = months.map((month) =>
    saved.has(month) ? Number(saved.get(month).total_eur_minor) : null,
  );
  if (values.filter((value) => value != null).length < 2) return '';
  const max = Math.max(...values, 1);
  const bars = values
    .map((value, i) => {
      if (value == null) return '';
      const height = Math.max(1.5, (value / max) * 36);
      return `<path class="${months[i] === end ? 'spark-current' : ''}" d="${barPath(i * 10, 36 - height, 7, height, 2)}"/>`;
    })
    .join('');
  return `<svg class="spark ${series}" viewBox="0 0 117 36" aria-hidden="true">${bars}</svg>`;
}

// Income beside expenses for the year that ends with the selected month.
// An unsaved section is unknown, not zero, so it is named and left out.
function flowComparison({ incomes, expenses, recurring }, end) {
  if (![incomes, expenses, recurring].some((history) => history.length))
    return '';
  const maps = {
    income: byMonth(incomes),
    recurring: byMonth(recurring),
    major: byMonth(expenses),
  };
  const amount = (key, month) => {
    const point = maps[key].get(month);
    return point ? BigInt(point.total_eur_minor) : null;
  };
  const rows = lastMonths(end, FLOW_MONTHS).map((month) => {
    const row = {
      month,
      income: amount('income', month),
      recurring: amount('recurring', month),
      major: amount('major', month),
    };
    const parts = [row.income, row.recurring, row.major];
    row.saved = parts.filter((value) => value != null).length;
    row.spent = (row.recurring ?? 0n) + (row.major ?? 0n);
    row.difference = (row.income ?? 0n) - row.spent;
    return row;
  });
  const series = [
    ['income', 'navIncomes', 'series-income'],
    ['recurring', 'navRecurringExpenses', 'series-recurring'],
    ['major', 'navExpenses', 'series-major'],
  ];
  const heading = `<div class="panel-heading"><h2>${t('flowsByMonth')}</h2><span class="subtle">${escapeHTML(monthLabel(rows[0].month, true))} – ${escapeHTML(monthLabel(end, true))}</span></div>`;
  const recorded = rows.filter((row) => row.saved);
  if (!recorded.length)
    return `<section class="card panel flow-comparison">${heading}<div class="empty chart-empty" role="status">${t('flowsEmpty')}</div></section>`;

  const total = (key) => rows.reduce((sum, row) => sum + (row[key] ?? 0n), 0n);
  const difference = total('difference');
  const legend = `<dl class="flow-totals">${series
    .map(
      ([key, label, className]) =>
        `<div><dt><span class="swatch ${className}" aria-hidden="true"></span>${t(label)}</dt><dd>${moneyHTML(total(key))}</dd></div>`,
    )
    .join(
      '',
    )}<div><dt>${t('flowsDifference')}</dt><dd class="${difference < 0n ? 'negative' : 'positive'}">${signed(difference)}</dd></div></dl>`;

  descriptions.set('flows', (index) => {
    const row = rows[index];
    const parts = series.map(([key, label, className]) => ({
      name: t(label),
      className,
      value: row[key],
    }));
    return {
      html: () =>
        `<strong>${escapeHTML(monthLabel(row.month))}</strong><span class="tooltip-rows">${parts
          .map(
            (part) =>
              `<span><span class="swatch ${part.className}"></span>${part.name}</span><strong>${part.value == null ? t('flowsUnsaved') : moneyHTML(part.value)}</strong>`,
          )
          .join(
            '',
          )}<span>${t('flowsDifference')}</span><strong>${signed(row.difference)}</strong></span>`,
      label: () =>
        `${monthLabel(row.month)}: ${parts
          .map(
            (part) =>
              part.name +
              (part.value == null
                ? ` ${t('flowsUnsaved').toLowerCase()}`
                : amountsHidden()
                  ? ''
                  : ` ${money(part.value)}`),
          )
          .join(', ')}`,
    };
  });

  const W = plotWidth(),
    narrow = W < 520,
    H = narrow ? 210 : 250,
    pad = {
      left: narrow ? 50 : 68,
      right: narrow ? 4 : 18,
      top: 14,
      bottom: 30,
    };
  const largest = Math.max(
    1,
    ...recorded.map(
      (row) => Number(row.income > row.spent ? row.income : row.spent) / 100,
    ),
  );
  const step = axisStep((largest * 1.02) / 4);
  const baseline = H - pad.bottom;
  const yFor = (value) =>
    baseline - (value / (step * 4)) * (baseline - pad.top);
  const band = (W - pad.left - pad.right) / rows.length;
  const bar = Math.min(22, band * 0.34);
  const heightOf = (value) => baseline - yFor(Number(value) / 100);
  const column = (value, x, className) =>
    value == null
      ? ''
      : `<path class="${className}" d="${barPath(x, baseline - Math.max(1.5, heightOf(value)), bar, Math.max(1.5, heightOf(value)))}"/>`;
  const groups = rows
    .map((row, index) => {
      if (!row.saved) return '';
      const center = pad.left + (index + 0.5) * band;
      const left = center - bar - 1,
        right = center + 1;
      const base = heightOf(row.recurring ?? 0n);
      const top = heightOf(row.major ?? 0n);
      // The 2px space between stacked parts separates them without outlines.
      const spent =
        row.recurring && row.major
          ? `<rect class="series-recurring" x="${right}" y="${baseline - base}" width="${bar}" height="${base}"/><path class="series-major" d="${barPath(right, baseline - base - top, bar, Math.max(1, top - 2))}"/>`
          : column(
              row.recurring || (row.major ?? row.recurring),
              right,
              row.recurring ? 'series-recurring' : 'series-major',
            );
      return `<g class="flow-month${row.month === end ? ' is-selected' : ''}" tabindex="0" role="img" data-chart-source="flows" data-chart-index="${index}" aria-label="${escapeHTML(descriptions.get('flows')(index).label())}"><rect class="flow-hit" x="${center - band / 2}" y="${pad.top}" width="${band}" height="${baseline - pad.top}"/>${column(row.income, left, 'series-income')}${spent}</g>`;
    })
    .join('');
  const labels = rows
    .map((row, index) => {
      const [month] = monthLabel(row.month, true).split(' ');
      return `<text class="chart-month-label" x="${pad.left + (index + 0.5) * band}" y="${H - 9}" text-anchor="middle">${narrow && band < 26 ? month[0] : month}</text>`;
    })
    .join('');
  const grid = gridLines(
    Array.from({ length: 5 }, (_, i) => step * i),
    yFor,
    pad.left,
    W - pad.right,
  );
  const complete = rows.filter((row) => row.saved === 3).length;
  const table = `<details class="help-note chart-table"><summary>${t('chartAsTable')}</summary><div class="table-scroll"><table><thead><tr><th scope="col">${t('chartMonth')}</th>${series.map(([, label]) => `<th scope="col">${t(label)}</th>`).join('')}<th scope="col">${t('flowsDifference')}</th></tr></thead><tbody>${rows
    .map(
      (row) =>
        `<tr><td>${escapeHTML(monthLabel(row.month, true))}</td>${series.map(([key]) => `<td>${moneyHTML(row[key])}</td>`).join('')}<td>${row.saved ? signed(row.difference) : '—'}</td></tr>`,
    )
    .join('')}</tbody></table></div></details>`;
  return `<section class="card panel flow-comparison">${heading}${legend}<div class="chart-wrap"><svg class="chart-plot flow-plot" viewBox="0 0 ${W} ${H}" role="group" aria-label="${t('flowsByMonth')}">${grid}${groups}${labels}</svg></div>${complete < rows.length ? `<p class="footer-note">${t('flowsPartial').replace('{count}', complete).replace('{months}', rows.length)}</p>` : ''}${table}</section>`;
}

// A whole split into parts. Assets and debts share one scale, so their
// lengths can be compared; a group keeps its colour in both.
function capitalStructure(groups) {
  const items = groups.map((group, index) => ({
    ...group,
    className: index < 8 ? `series-${index + 1}` : 'series-other',
    value: group.total_eur_minor == null ? null : BigInt(group.total_eur_minor),
  }));
  const known = items.every((item) => item.value != null);
  const sum = (list) =>
    list.reduce((all, { value }) => all + (value < 0n ? -value : value), 0n);
  const sides = known
    ? [
        ['structureAssets', items.filter((item) => item.value > 0n)],
        ['structureDebts', items.filter((item) => item.value < 0n)],
      ].map(([label, list]) => ({ label, list, total: sum(list) }))
    : [];
  const largest = sides.reduce(
    (max, side) => (side.total > max ? side.total : max),
    0n,
  );
  const percent = (value, of) => Number((value * 10000n) / of) / 100;
  const share = new Map();
  const bars = sides
    .filter((side) => side.total)
    .map((side) => {
      let x = 0;
      const parts = side.list
        .map((item) => {
          const size = item.value < 0n ? -item.value : item.value;
          const part = percent(size, side.total);
          share.set(
            item,
            `${part < 1 ? '<1' : Math.round(part)}% ${t(side.label === 'structureAssets' ? 'structureOfAssets' : 'structureOfDebts')}`,
          );
          const width = percent(size, side.total);
          const rect = `<rect class="${item.className}" x="${x}%" y="0" width="${width}%" height="28"/>`;
          x += width;
          return rect;
        })
        .join('');
      return `<div class="structure-side"><div class="structure-heading"><span>${t(side.label)}</span><strong>${moneyHTML(side.label === 'structureDebts' ? -side.total : side.total)}</strong></div><svg class="structure-bar" width="${Math.max(1, percent(side.total, largest))}%" height="28" aria-hidden="true">${parts}</svg></div>`;
    })
    .join('');
  const cards = items
    .map(
      (item) =>
        `<button type="button" class="family-group-card" data-page="accounts"><span class="family-group-title"><span class="swatch ${item.className}" aria-hidden="true"></span><span>${escapeHTML(item.name)}</span></span><span class="family-group-amount"><strong class="family-group-value">${item.value == null ? '—' : moneyHTML(item.value)}</strong>${share.has(item) ? `<small>${share.get(item)}</small>` : ''}</span></button>`,
    )
    .join('');
  return `<section class="card panel family-group-section"><div class="panel-heading"><div><h2>${t('moneyByGroup')}</h2><span class="subtle">${t('groupTotalEUR')}</span></div><button class="btn btn-small" type="button" data-page="accounts">${t('navAccounts')} →</button></div>${bars}<div class="family-group-grid">${cards}</div></section>`;
}

export { sparkline, flowComparison, capitalStructure };
