import { t } from './messages.js';
import {
  escapeHTML,
  monthLabel,
  nextMonth,
  money,
  moneyHTML,
  percentBP,
} from './format.js';

// Presentation preferences stay in this tab; chart controls never save data.
const selections = new Map();
const histories = new Map();
// Every chart registers how one of its marks is described: html for the
// tooltip, label for assistive technology.
const descriptions = new Map();
const presets = [
  ['6', 'chartSixMonths'],
  ['12', 'chartYear'],
  ['36', 'chartThreeYears'],
  ['all', 'chartAll'],
  ['custom', 'chartCustom'],
];

function monthIndex(month) {
  const [year, value] = month.split('-').map(Number);
  return year * 12 + value - 1;
}

function axisStep(value) {
  const magnitude = 10 ** Math.floor(Math.log10(value));
  return (
    [1, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10].find(
      (step) => step * magnitude >= value,
    ) * magnitude
  );
}

const amountsHidden = () =>
  document.documentElement.dataset.hideAmounts === 'true';

// Charts are drawn at their real width, so text keeps its size on a phone.
function plotWidth(share = 1) {
  const page = document.querySelector('#pageContent')?.clientWidth || 900;
  const padding = page < 700 ? 34 : 46;
  return Math.max(250, Math.round(page * share) - padding);
}

const axisFormat = new Intl.NumberFormat('en-US', {
  notation: 'compact',
  maximumFractionDigits: 3,
});
function axisMoney(value) {
  return `${value < 0 ? '-' : ''}€${axisFormat.format(Math.abs(value))}`;
}

function gridLines(ticks, yFor, left, right) {
  return ticks
    .map((value) => {
      const y = yFor(value);
      return `<line class="gridline" x1="${left}" x2="${right}" y1="${y}" y2="${y}"/><text class="money-axis" x="${left - 10}" y="${y + 4}" text-anchor="end">${axisMoney(value)}</text>`;
    })
    .join('');
}

// Bars grow from a square baseline and are rounded only at the value end.
function barPath(x, y, width, height, radius = 4) {
  const r = Math.min(radius, width / 2, height);
  return `M${x},${y + height}V${y + r}Q${x},${y} ${x + r},${y}H${x + width - r}Q${x + width},${y} ${x + width},${y + r}V${y + height}Z`;
}

function rangeFor(history, selection) {
  const end =
    history.at(-1)?.month || new Date().toLocaleDateString('sv-SE').slice(0, 7);
  if (selection.period === 'custom')
    return { from: selection.from, to: selection.to };
  const first = history[0]?.month || end;
  if (selection.period === 'all') return { from: first, to: end };
  // Never reserve empty space for months before the first record.
  const from = nextMonth(end, 1 - Number(selection.period));
  return { from: from < first ? first : from, to: end };
}

function pointsWithChange(history) {
  let previous = null;
  return history.map((point, index) => {
    const complete = point.complete && point.total_eur_minor != null;
    const change =
      complete && previous
        ? BigInt(point.total_eur_minor) - BigInt(previous.total_eur_minor)
        : null;
    const result = {
      ...point,
      index,
      complete,
      change,
      previous,
      decreased: change != null && change < 0n,
    };
    if (complete) previous = point;
    return result;
  });
}

function changeHTML(point) {
  if (point.change == null) return '';
  const base = BigInt(point.previous.total_eur_minor);
  const size = base < 0n ? -base : base;
  const magnitude = point.decreased ? -point.change : point.change;
  const percent = size
    ? ((magnitude * 10000n + size / 2n) / size) * (point.decreased ? -1n : 1n)
    : null;
  const arrow = point.decreased ? '↓' : point.change ? '↑' : '→';
  return `<br><span class="tooltip-detail">${arrow} ${moneyHTML(point.change, 'EUR', point.change > 0n ? '+' : '')}${percent == null ? '' : ` (${percent > 0n ? '+' : ''}${percentBP(percent)})`} · ${t('chartSince').replace('{month}', escapeHTML(monthLabel(point.previous.month, true)))}</span>`;
}

function describePoint(point) {
  return {
    html: () =>
      `${escapeHTML(monthLabel(point.month))} · <strong>${moneyHTML(point.total_eur_minor)}</strong>${changeHTML(point)}${point.decreased ? `<br><span class="tooltip-detail">${t('chartDecrease')}</span>` : ''}`,
    label: () =>
      monthLabel(point.month) +
      (amountsHidden() ? '' : ': ' + money(point.total_eur_minor)) +
      (point.decreased ? ' · ' + t('chartDecrease') : ''),
  };
}

function chartSVG(history, source, range) {
  const points = pointsWithChange(history);
  descriptions.set(source, (index) => describePoint(points[index]));
  const valid = points.filter(
    (point) =>
      point.complete && point.month >= range.from && point.month <= range.to,
  );
  if (!valid.length)
    return `<div class="empty chart-empty" role="status">${t('chartRangeEmpty')}</div>`;

  // A balance is a level and reads as a line; monthly flows are separate
  // amounts and read as columns that start at zero.
  const columns = source !== 'capital';
  const W = plotWidth(),
    narrow = W < 520,
    H = narrow ? 220 : 280,
    pad = {
      left: narrow ? 56 : 68,
      right: narrow ? 10 : 18,
      top: 16,
      bottom: 34,
    },
    innerW = W - pad.left - pad.right,
    innerH = H - pad.top - pad.bottom;
  const first = monthIndex(range.from),
    span = monthIndex(range.to) - first;
  const values = valid.map((p) => Number(p.total_eur_minor) / 100);
  let min = Math.min(...values),
    max = Math.max(...values);
  if (columns) {
    min = 0;
    max = Math.max(1, max * 1.05);
  } else {
    const spread = Math.max(
      1,
      max - min,
      Math.max(Math.abs(min), Math.abs(max)) * 0.01,
    );
    min -= spread * 0.16;
    max += spread * 0.16;
  }
  let step = axisStep((max - min) / 4);
  while (Math.floor(min / step) * step + step * 4 < max)
    step = axisStep(step * 1.01);
  min = Math.floor(min / step) * step;
  max = min + step * 4;
  const band = innerW / (span + 1);
  const xFor = (month) =>
    columns
      ? pad.left + (monthIndex(month) - first + 0.5) * band
      : pad.left + (span ? (monthIndex(month) - first) / span : 0.5) * innerW;
  const yFor = (value) => pad.top + ((max - value) / (max - min)) * innerH;
  const baseline = H - pad.bottom;
  const grid = gridLines(
    Array.from({ length: 5 }, (_, i) => max - step * i),
    yFor,
    pad.left,
    W - pad.right,
  );
  const attributes = (p) =>
    `tabindex="0" role="img" aria-label="${escapeHTML(describePoint(p).label())}" data-chart-source="${source}" data-chart-index="${p.index}"`;

  let marks;
  if (columns) {
    const width = Math.max(1, Math.min(24, band * 0.62));
    marks = valid
      .map((p, i) => {
        const height = Math.max(1.5, baseline - yFor(values[i]));
        return `<path class="chart-bar" d="${barPath(xFor(p.month) - width / 2, baseline - height, width, height)}" ${attributes(p)}/>`;
      })
      .join('');
  } else {
    // Connect recorded values across missing or incomplete calendar months.
    const line = valid
      .map((p, i) => `${i ? 'L' : 'M'}${xFor(p.month)},${yFor(values[i])}`)
      .join(' ');
    const gradientID = `chart-fill-${source}`;
    const paths =
      valid.length > 1
        ? `<path class="chart-area" fill="url(#${gradientID})" d="${line} L${xFor(valid.at(-1).month)},${baseline} L${xFor(valid[0].month)},${baseline} Z"/><path class="curve" d="${line}"/>`
        : '';
    // Only the latest value is marked; the others appear under the pointer or
    // keyboard focus.
    marks = `<defs><linearGradient id="${gradientID}" x1="0" y1="0" x2="0" y2="1"><stop class="chart-gradient-top" offset="0%"/><stop class="chart-gradient-bottom" offset="100%"/></linearGradient></defs>${paths}<line class="chart-crosshair" x1="0" x2="0" y1="${pad.top}" y2="${baseline}"/>${valid
      .map(
        (p, i) =>
          `<circle class="chart-dot${p.decreased ? ' chart-dot-decreased' : ''}${i === valid.length - 1 ? ' chart-dot-latest' : ''}" cx="${xFor(p.month)}" cy="${yFor(values[i])}" r="5" ${attributes(p)}/>`,
      )
      .join('')}`;
  }
  // Evenly spaced calendar labels remain legible for long and sparse histories.
  const labelCount = Math.min(narrow ? 3 : 6, span + 1);
  const labels = Array.from({ length: labelCount }, (_, i) => {
    const offset =
      labelCount === 1 ? 0 : Math.round((span * i) / (labelCount - 1));
    const month = nextMonth(range.from, offset);
    const anchor =
      labelCount === 1 || (columns && band > 60)
        ? 'middle'
        : i === 0
          ? 'start'
          : i === labelCount - 1
            ? 'end'
            : 'middle';
    const x =
      columns && anchor !== 'middle'
        ? xFor(month) + (anchor === 'start' ? -band / 2 : band / 2)
        : xFor(month);
    return `<text class="chart-month-label" x="${x}" y="${H - 10}" text-anchor="${anchor}">${escapeHTML(monthLabel(month, true))}</text>`;
  }).join('');
  const title = t(
    source === 'recurringExpense'
      ? 'recurringExpenseHistory'
      : source === 'expense'
        ? 'expenseHistory'
        : source === 'income'
          ? 'incomeHistory'
          : 'history',
  );
  const gaps = !columns && valid.length < span + 1;
  return `<div class="chart-wrap"><svg class="history-svg chart-plot chart-${source}" viewBox="0 0 ${W} ${H}" role="group" aria-label="${title}">${grid}${marks}${labels}</svg></div>${gaps ? `<p class="footer-note">${t('chartNote')}</p>` : ''}`;
}

function chart(history, source = 'capital') {
  histories.set(source, history);
  // Rendering every historical SVG point is needlessly expensive on a phone.
  // The full history remains available through the explicit “All” control.
  const selection = selections.get(source) || {
    period: window.matchMedia('(max-width: 540px)').matches ? '36' : 'all',
  };
  const range = rangeFor(history, selection);
  const from = selection.from || range.from;
  const to = selection.to || range.to;
  const controls = presets
    .map(
      ([period, label]) =>
        `<button class="chart-period" type="button" data-chart-period="${period}" aria-pressed="${selection.period === period}">${t(label)}</button>`,
    )
    .join('');
  return `<div class="history-chart" data-history-chart="${source}"><div class="chart-toolbar"><div class="chart-periods" role="group" aria-label="${t('chartPeriod')}">${controls}</div><span class="chart-range subtle">${escapeHTML(monthLabel(range.from, true))} – ${escapeHTML(monthLabel(range.to, true))}</span></div><form class="chart-custom-range" ${selection.period === 'custom' ? '' : 'hidden'}><div class="field"><label for="chart-${source}-from">${t('chartFrom')}</label><input id="chart-${source}-from" name="from" type="month" min="1900-01" max="2200-12" value="${from}" required></div><div class="field"><label for="chart-${source}-to">${t('chartTo')}</label><input id="chart-${source}-to" name="to" type="month" min="1900-01" max="2200-12" value="${to}" required></div><button type="submit" class="btn btn-small">${t('chartApply')}</button></form>${chartSVG(history, source, range)}</div>`;
}

function redraw(container, selection, focusPeriod) {
  const source = container.dataset.historyChart;
  selections.set(source, selection);
  hideTooltip();
  container.outerHTML = chart(histories.get(source), source);
  if (focusPeriod)
    document
      .querySelector(
        `[data-history-chart="${source}"] [data-chart-period="${focusPeriod}"]`,
      )
      ?.focus({ preventScroll: true });
}

/* ---------- Tooltip: nearest month under the pointer, or the focused mark ---------- */
let activeMark = null;

function placeTooltip() {
  const tooltip = document.querySelector('#chartTooltip');
  const mark = activeMark.getBoundingClientRect();
  const box = tooltip.getBoundingClientRect();
  const left = mark.left + mark.width / 2 - box.width / 2;
  const above = mark.top - box.height - 12;
  tooltip.style.left = `${Math.max(8, Math.min(window.innerWidth - box.width - 8, left))}px`;
  tooltip.style.top = `${above < 8 ? mark.bottom + 12 : above}px`;
}

function showMark(mark) {
  if (mark === activeMark) return;
  hideTooltip();
  const description = descriptions.get(mark.dataset.chartSource)?.(
    Number(mark.dataset.chartIndex),
  );
  if (!description) return;
  activeMark = mark;
  mark.classList.add('is-active');
  const plot = mark.closest('.chart-plot');
  plot?.classList.add('is-active');
  const crosshair = plot?.querySelector('.chart-crosshair');
  if (crosshair)
    for (const name of ['x1', 'x2'])
      crosshair.setAttribute(name, mark.getAttribute('cx'));
  const tooltip = document.querySelector('#chartTooltip');
  tooltip.innerHTML = description.html();
  tooltip.hidden = false;
  placeTooltip();
}

function hideTooltip() {
  document.querySelector('#chartTooltip').hidden = true;
  activeMark?.classList.remove('is-active');
  activeMark?.closest('.chart-plot')?.classList.remove('is-active');
  activeMark = null;
}

// Readers aim at a month, not at a thin line or a short bar.
function nearestMark(plot, clientX) {
  let nearest = null,
    distance = Infinity;
  for (const mark of plot.querySelectorAll('[data-chart-index]')) {
    const box = mark.getBoundingClientRect();
    const gap = Math.abs(box.left + box.width / 2 - clientX);
    if (gap < distance) [nearest, distance] = [mark, gap];
  }
  return nearest;
}

function bindTooltip() {
  for (const type of ['pointerdown', 'pointermove'])
    document.addEventListener(type, (event) => {
      const plot = event.target.closest?.('.chart-plot');
      const mark = plot
        ? nearestMark(plot, event.clientX)
        : event.target.closest?.('[data-chart-index]');
      if (mark) showMark(mark);
      // A tap elsewhere closes the tooltip that a finger left open.
      else if (activeMark && type === 'pointerdown') hideTooltip();
    });
  document.addEventListener('pointerout', (event) => {
    if (!activeMark || event.pointerType === 'touch') return;
    const area = activeMark.closest('.chart-plot') || activeMark;
    if (area.contains(event.target) && !area.contains(event.relatedTarget))
      hideTooltip();
  });
  document.addEventListener('focusin', (event) => {
    if (event.target.matches('[data-chart-index]')) showMark(event.target);
  });
  document.addEventListener('focusout', (event) => {
    if (event.target.matches('[data-chart-index]')) hideTooltip();
  });
  document.addEventListener(
    'scroll',
    () => {
      if (activeMark?.isConnected) placeTooltip();
      else if (activeMark) hideTooltip();
    },
    { capture: true, passive: true },
  );
}

// Accessible names follow the privacy toggle like the visible amounts.
function refreshChartLabels() {
  hideTooltip();
  document.querySelectorAll('[data-chart-index]').forEach((mark) => {
    const description = descriptions.get(mark.dataset.chartSource)?.(
      Number(mark.dataset.chartIndex),
    );
    if (description) mark.setAttribute('aria-label', description.label());
  });
}

function bindChartControls() {
  bindTooltip();
  document.addEventListener('click', (event) => {
    const button = event.target.closest('[data-chart-period]');
    if (!button) return;
    const container = button.closest('[data-history-chart]');
    const source = container.dataset.historyChart;
    const old = selections.get(source) || { period: 'all' };
    const range = rangeFor(histories.get(source), old);
    redraw(
      container,
      button.dataset.chartPeriod === 'custom'
        ? {
            ...old,
            period: 'custom',
            from: old.from || range.from,
            to: old.to || range.to,
          }
        : { ...old, period: button.dataset.chartPeriod },
      button.dataset.chartPeriod,
    );
  });
  document.addEventListener('input', (event) => {
    if (event.target.closest('.chart-custom-range'))
      event.target.form.elements.to.setCustomValidity('');
  });
  document.addEventListener('submit', (event) => {
    const form = event.target;
    if (!form.matches('.chart-custom-range')) return;
    event.preventDefault();
    const from = form.elements.from.value,
      to = form.elements.to.value;
    form.elements.to.setCustomValidity(from > to ? t('chartInvalidRange') : '');
    if (!form.reportValidity()) return;
    redraw(
      form.closest('[data-history-chart]'),
      { period: 'custom', from, to },
      'custom',
    );
  });
}

export {
  chart,
  bindChartControls,
  refreshChartLabels,
  descriptions,
  amountsHidden,
  plotWidth,
  axisStep,
  gridLines,
  barPath,
};
