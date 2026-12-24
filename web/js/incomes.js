import { captureView, state } from './state.js';
import { api, request } from './api.js';
import { t } from './messages.js';
import { escapeHTML, monthLabel, moneyHTML, parseRate } from './format.js';
import { $, notify, applyAmountVisibility, helpNote } from './ui.js';
import { chart } from './chart.js';
import { showConfirm } from './dialogs.js';
import {
  addPendingEntry,
  amountCell,
  editAmount,
  editEntry,
  entrySaver,
  focusInvalidRate,
  readNewEntry,
} from './entry-editor.js';
import { guideNextButton } from './guide.js';
import { incomeTotal } from './income-math.js';

let monthRates = new Map();

// One rate per currency; entries that disagree leave the field empty.
function sharedRates(entries) {
  const rates = new Map();
  for (const { currency, rate } of entries)
    rates.set(
      currency,
      rates.has(currency) && rates.get(currency) !== rate ? '' : rate,
    );
  return rates;
}

function syncIncomeRates() {
  const container = $('#incomeRateFields');
  for (const input of container.querySelectorAll('[data-income-rate]')) {
    monthRates.set(input.dataset.incomeRate, input.value);
  }
  const used = new Set(
    [...document.querySelectorAll('[data-income-row]')]
      .map((row) => row.dataset.currency)
      .filter((currency) => currency !== 'EUR'),
  );
  for (const label of container.querySelectorAll('[data-income-rate-label]')) {
    if (!used.has(label.dataset.incomeRateLabel)) label.remove();
  }
  for (const currency of state.currencies.filter((currency) =>
    used.has(currency),
  )) {
    if (container.querySelector(`[data-income-rate="${currency}"]`)) continue;
    container.insertAdjacentHTML(
      'beforeend',
      `<label data-income-rate-label="${currency}" for="income-rate-${currency}"><span>1 EUR = … ${currency}</span><input id="income-rate-${currency}" class="editor-input" data-income-rate="${currency}" inputmode="decimal" value="${escapeHTML(monthRates.get(currency) || '')}"></label>`,
    );
  }
  $('#incomeRates').hidden = used.size === 0;
}
function incomeRow(entry) {
  return `<div class="account-row income-list-row" data-income-row data-name="${escapeHTML(entry.name)}" data-currency="${escapeHTML(entry.currency)}" data-amount-minor="${escapeHTML(entry.amount_minor)}">
    <div class="account-main income-list-main"><strong data-income-name>${escapeHTML(entry.name)}</strong><span class="currency-tag">${escapeHTML(entry.currency)}</span></div>
    ${amountCell(entry, 'income')}
    <div class="entry-actions"><button class="btn btn-icon" type="button" data-action="editIncomeRow" aria-label="${t('editIncome')}" title="${t('editIncome')}">✎</button><button class="btn btn-icon" type="button" data-action="removeIncomeRow" aria-label="${t('removeIncome')}">×</button></div>
  </div>`;
}

async function renderIncomes() {
  const isCurrentView = captureView();
  const history = await api('/incomes');
  if (!isCurrentView()) return;
  state.incomeHistory = history;
  const month = state.incomeHistory.find((m) => m.month === state.month);
  monthRates = sharedRates(month?.entries || []);
  const source = copySource();
  $('#pageContent').innerHTML =
    `<section class="card panel"><h2>${t('addIncome')}</h2><form id="addIncomeForm" class="form-row">
 <div class="field"><label for="incomeName">${t('incomeName')}</label><input id="incomeName" name="name" maxlength="100" required placeholder="${t('incomeNamePlaceholder')}"></div>
 <div class="field"><label for="incomeAmount">${t('incomeAmount')}</label><input id="incomeAmount" name="amount" data-income type="text" inputmode="decimal" autocomplete="off" required></div>
 <div class="field"><label for="incomeCurrency">${t('currency')}</label><select id="incomeCurrency" name="currency">${state.currencies.map((c) => `<option ${c === 'EUR' ? 'selected' : ''}>${c}</option>`).join('')}</select></div>
 <button class="btn btn-primary" type="submit">${t('addIncome')}</button></form></section>
 <section class="card panel"><div class="panel-heading"><h2>${t('incomeEditor')}</h2></div>${helpNote(t('incomeHelp'), t('incomeSharedRatesHelp'))}<form id="incomeForm"><div id="incomeListEmpty" class="list-empty" ${month?.entries?.length ? 'hidden' : ''}><p>${t('incomeListEmpty')}</p>${source ? `<button type="button" class="btn btn-small" data-action="copyIncome">${t('copyIncome').replace('{month}', escapeHTML(monthLabel(source.month)))}</button>` : ''}</div><div class="income-fields">${(month?.entries || []).map(incomeRow).join('')}</div><aside id="incomeRates" class="income-rates" hidden><h3>${t('rates')}</h3><div id="incomeRateFields" class="income-rate-fields"></div><button class="btn" type="button" data-action="loadIncomeRates">${t('loadRates')}</button><p id="incomeRateStatus" class="subtle" role="status"></p></aside><div class="save-bar"><div class="income-total"><span>${t('monthlyIncomeTotal')}</span><strong id="incomeTotal">${moneyHTML(month?.total_eur_minor || '0')}</strong></div><div class="save-bar-actions"><button class="btn btn-primary save-only" type="submit">${t('saveIncome')}</button>${guideNextButton()}</div></div><div class="delete-row"><button class="btn btn-small btn-danger" type="button" data-action="deleteIncome" ${month ? '' : 'disabled'}>${t('deleteIncome')}</button></div></form></section><section class="card panel"><div class="panel-heading"><h2>${t('incomeHistory')}</h2></div>${chart(state.incomeHistory, 'income')}</section>`;
  syncIncomeRates();
  updateIncomeTotals();
  applyAmountVisibility();
  state.saver = entrySaver('#incomeForm', saveIncome);
}

function readRow(row) {
  const amount = row.dataset.amountMinor;
  const currency = row.dataset.currency;
  const rate =
    currency === 'EUR'
      ? '1'
      : parseRate($(`[data-income-rate="${currency}"]`).value);
  if (!rate) throw new Error(t('invalidRate'));
  return {
    month: state.month,
    name: row.dataset.name,
    currency,
    amount_minor: amount,
    rate,
  };
}

function updateIncomeTotals() {
  const form = $('#incomeForm');
  if (!form) return;
  const entries = [];
  let complete = true;
  for (const row of form.querySelectorAll('[data-income-row]')) {
    try {
      const entry = readRow(row);
      row.querySelector('[data-income-eur]').innerHTML = moneyHTML(
        incomeTotal([entry]),
      );
      entries.push(entry);
    } catch {
      row.querySelector('[data-income-eur]').textContent = '—';
      complete = false;
    }
  }
  $('#incomeTotal').innerHTML = complete
    ? moneyHTML(incomeTotal(entries))
    : '—';
}

function addIncomeRow(form) {
  const entry = readNewEntry(form, 'income');
  $('#incomeForm .income-fields').insertAdjacentHTML(
    'beforeend',
    incomeRow(entry),
  );
  $('#incomeListEmpty').hidden = true;
  state.dirty = true;
  syncIncomeRates();
  updateIncomeTotals();
  applyAmountVisibility();
  form.reset();
  form.elements.name.focus();
}
function editIncomeRow(button) {
  editEntry(button, 'income', updateIncomeTotals);
}

function editIncomeAmount(button) {
  editAmount(button, 'income', updateIncomeTotals);
}

// The latest earlier month with income, offered while this month is empty.
function copySource() {
  return state.incomeHistory
    .filter((m) => m.month < state.month && m.entries.length)
    .sort((a, b) => (a.month < b.month ? -1 : 1))
    .at(-1);
}

// Fills the draft only: nothing is stored until Save income is pressed.
function copyIncome() {
  const source = copySource();
  if (!source || $('#incomeForm [data-income-row]')) return;
  monthRates = sharedRates(source.entries);
  $('#incomeForm .income-fields').innerHTML = source.entries
    .map(incomeRow)
    .join('');
  $('#incomeListEmpty').hidden = true;
  state.dirty = true;
  syncIncomeRates();
  updateIncomeTotals();
  applyAmountVisibility();
  notify(t('incomeCopied').replace('{month}', monthLabel(source.month)));
}

function removeIncomeRow(button) {
  button.closest('[data-income-row]').remove();
  $('#incomeListEmpty').hidden = !!$('#incomeForm [data-income-row]');
  syncIncomeRates();
  state.dirty = true;
  updateIncomeTotals();
}

document.addEventListener('input', (event) => {
  if (event.target.closest('#incomeForm')) updateIncomeTotals();
});

async function saveIncome(form) {
  if (!addPendingEntry($('#addIncomeForm'), addIncomeRow)) return false;
  const isCurrentView = captureView();
  const entries = [];
  for (const row of form.querySelectorAll('[data-income-row]')) {
    try {
      const entry = readRow(row);
      if (!entry.name) throw new Error(t('field_name'));
      entries.push(entry);
    } catch (error) {
      notify(error.message, true);
      focusInvalidRate($('#incomeRateFields'));
      return false;
    }
  }
  const buttons = [
    ...form.querySelectorAll('button'),
    ...document.querySelectorAll('#addIncomeForm button'),
  ];
  const disabled = buttons.map((button) => button.disabled);
  buttons.forEach((button) => (button.disabled = true));
  const addForm = $('#addIncomeForm');
  form.inert = true;
  addForm.inert = true;
  try {
    await request('/incomes/' + state.month, 'PUT', { entries });
    if (!isCurrentView()) return false;
    state.dirty = false;
    await renderIncomes();
    notify(t('incomeSaved'));
    return true;
  } finally {
    form.inert = false;
    addForm.inert = false;
    buttons.forEach((button, i) => {
      if (button.isConnected) button.disabled = disabled[i];
    });
  }
}

async function deleteIncome() {
  if (
    !(await showConfirm({
      title: t('deleteIncome'),
      message: t('confirmDeleteIncome'),
      confirmLabel: t('delete'),
      cancelLabel: t('cancel'),
      danger: true,
    }))
  )
    return;
  await request('/incomes/' + state.month, 'DELETE');
  state.dirty = false;
  await renderIncomes();
  notify(t('incomeDeleted'));
}

async function loadIncomeRates(button) {
  const month = state.month;
  const inputs = [...document.querySelectorAll('[data-income-rate]')];
  if (!inputs.length) return;
  const initial = new Map(inputs.map((input) => [input, input.value]));
  button.disabled = true;
  const saveButton = $('#incomeForm [type="submit"]');
  saveButton.disabled = true;
  const status = $('#incomeRateStatus');
  status.textContent = t('loading');
  try {
    const result = await api(
      '/exchange-rates?month=' + encodeURIComponent(month),
      { cache: 'no-store' },
    );
    if (!button.isConnected || state.month !== month) return;
    let count = 0;
    for (const input of inputs) {
      const rate = result.rates[input.dataset.incomeRate];
      if (input.isConnected && rate && input.value === initial.get(input)) {
        input.value = rate;
        count++;
      }
    }
    if (count) state.dirty = true;
    updateIncomeTotals();
    status.textContent = t('ratesLoaded')
      .replace('{date}', result.date)
      .replace('{count}', count);
  } catch {
    if (status.isConnected) status.textContent = t('ratesLoadFailed');
  } finally {
    if (button.isConnected) button.disabled = false;
    if (saveButton.isConnected) saveButton.disabled = false;
  }
}

export {
  renderIncomes,
  saveIncome,
  deleteIncome,
  loadIncomeRates,
  addIncomeRow,
  removeIncomeRow,
  editIncomeRow,
  editIncomeAmount,
  copyIncome,
};
