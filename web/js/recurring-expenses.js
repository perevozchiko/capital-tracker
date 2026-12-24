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
import { incomeTotal as recurringExpenseTotal } from './income-math.js';
import {
  renderRecurringExpenseGroups,
  recurringExpenseGroupDialog,
  refreshRecurringExpenseGroups,
  readRecurringExpenseGroups,
  bindRecurringExpenseGroups,
} from './recurring-expense-groups.js';

bindRecurringExpenseGroups(updateRecurringExpenseTotals);

let monthRates = new Map();

function syncRecurringExpenseRates() {
  const container = $('#recurringExpenseRateFields');
  for (const input of container.querySelectorAll(
    '[data-recurring-expense-rate]',
  )) {
    monthRates.set(input.dataset.recurringExpenseRate, input.value);
  }
  const used = new Set(
    [...document.querySelectorAll('[data-recurring-expense-row]')]
      .map((row) => row.dataset.currency)
      .filter((currency) => currency !== 'EUR'),
  );
  for (const label of container.querySelectorAll(
    '[data-recurring-expense-rate-label]',
  )) {
    if (!used.has(label.dataset.recurringExpenseRateLabel)) label.remove();
  }
  for (const currency of state.currencies.filter((currency) =>
    used.has(currency),
  )) {
    if (container.querySelector(`[data-recurring-expense-rate="${currency}"]`))
      continue;
    container.insertAdjacentHTML(
      'beforeend',
      `<label data-recurring-expense-rate-label="${currency}" for="recurringExpense-rate-${currency}"><span>1 EUR = … ${currency}</span><input id="recurringExpense-rate-${currency}" class="editor-input" data-recurring-expense-rate="${currency}" inputmode="decimal" value="${escapeHTML(monthRates.get(currency) || '')}"></label>`,
    );
  }
  $('#recurringExpenseRates').hidden = used.size === 0;
}
function recurringExpenseRow(entry) {
  return `<div class="account-row income-list-row" data-recurring-expense-row draggable="true" data-name="${escapeHTML(entry.name)}" data-currency="${escapeHTML(entry.currency)}" data-amount-minor="${escapeHTML(entry.amount_minor)}">
    <div class="account-main income-list-main"><span class="drag-handle" title="${t('recurringExpenseDrag')}" aria-hidden="true">⠿</span><strong data-recurring-expense-name>${escapeHTML(entry.name)}</strong><span class="currency-tag">${escapeHTML(entry.currency)}</span></div>
    ${amountCell(entry, 'recurringExpense')}
    <div class="entry-actions"><button class="btn btn-icon" type="button" data-action="editRecurringExpenseRow" aria-label="${t('editRecurringExpense')}" title="${t('editRecurringExpense')}">✎</button><details class="account-actions-menu" name="recurring-actions"><summary aria-label="${t('recurringExpenseActions')}">⋮</summary><div class="action-menu-content"><label class="menu-move-label">${t('moveToGroup')}<select data-recurring-move aria-label="${t('moveToGroup')}"></select></label><button type="button" data-recurring-action="rowUp">${t('reorderUp')}</button><button type="button" data-recurring-action="rowDown">${t('reorderDown')}</button></div></details><button class="btn btn-icon" type="button" data-action="removeRecurringExpenseRow" aria-label="${t('removeRecurringExpense')}">×</button></div>
  </div>`;
}

async function renderRecurringExpenses() {
  const isCurrentView = captureView();
  const history = await api('/recurring-expenses');
  if (!isCurrentView()) return;
  const month = await api('/recurring-expenses/' + state.month);
  if (!isCurrentView()) return;
  state.recurringExpenseHistory = history;
  monthRates = new Map();
  for (const entry of month?.entries || []) {
    const previous = monthRates.get(entry.currency);
    monthRates.set(
      entry.currency,
      previous == null || previous === entry.rate ? entry.rate : '',
    );
  }
  $('#pageContent').innerHTML =
    `<section class="card panel"><h2>${t('addRecurringExpense')}</h2><form id="addRecurringExpenseForm" class="form-row">
 <div class="field"><label for="recurringExpenseName">${t('recurringExpenseName')}</label><input id="recurringExpenseName" name="name" maxlength="100" required placeholder="${t('recurringExpenseNamePlaceholder')}"></div>
 <div class="field"><label for="recurringExpenseAmount">${t('recurringExpenseAmount')}</label><input id="recurringExpenseAmount" name="amount" data-recurring-expense type="text" inputmode="decimal" autocomplete="off" required></div>
 <div class="field"><label for="recurringExpenseCurrency">${t('currency')}</label><select id="recurringExpenseCurrency" name="currency">${state.currencies.map((c) => `<option ${c === 'EUR' ? 'selected' : ''}>${c}</option>`).join('')}</select></div>
 <div class="field"><label for="recurringExpenseGroup">${t('group')}</label><select id="recurringExpenseGroup" name="group"></select></div>
 <button class="btn btn-primary" type="submit">${t('addRecurringExpense')}</button></form></section>
 <section class="card panel"><div class="panel-heading"><h2>${t('recurringExpenseEditor')}</h2><button type="button" class="btn btn-small btn-primary" data-recurring-action="create">+ ${t('createGroup')}</button></div>${helpNote(t('recurringExpenseHelp'), t('recurringExpenseGroupsHelp'), t('recurringExpenseSharedRatesHelp'))}${month.inherited_from ? `<p class="caption">${t('recurringExpenseInherited').replace('{month}', escapeHTML(monthLabel(month.inherited_from)))}</p>` : ''}<form id="recurringExpenseForm"><p id="recurringExpenseListEmpty" class="caption" ${month?.entries?.length ? 'hidden' : ''}>${t('recurringExpenseListEmpty')}</p><div class="income-fields">${renderRecurringExpenseGroups(month.entries || [], month.groups || [], recurringExpenseRow)}</div><aside id="recurringExpenseRates" class="income-rates" hidden><h3>${t('rates')}</h3><div id="recurringExpenseRateFields" class="income-rate-fields"></div><button class="btn" type="button" data-action="loadRecurringExpenseRates">${t('loadRates')}</button><p id="recurringExpenseRateStatus" class="subtle" role="status"></p></aside><div class="save-bar"><div class="income-total"><span>${t('monthlyRecurringExpenseTotal')}</span><strong id="recurringExpenseTotal">${moneyHTML(month?.total_eur_minor || '0')}</strong></div><div class="save-bar-actions"><button class="btn btn-primary save-only" type="submit">${t('saveRecurringExpense')}</button>${guideNextButton()}</div></div><div class="delete-row"><button class="btn btn-small btn-danger" type="button" data-action="deleteRecurringExpense" ${month.entries.length ? '' : 'disabled'}>${t('deleteRecurringExpense')}</button></div></form></section><section class="card panel"><div class="panel-heading"><h2>${t('recurringExpenseHistory')}</h2></div>${chart(state.recurringExpenseHistory, 'recurringExpense')}</section>${recurringExpenseGroupDialog()}`;
  refreshRecurringExpenseGroups();
  syncRecurringExpenseRates();
  updateRecurringExpenseTotals();
  applyAmountVisibility();
  state.saver = entrySaver('#recurringExpenseForm', saveRecurringExpense);
}

function readRow(row) {
  const amount = row.dataset.amountMinor;
  const currency = row.dataset.currency;
  const rate =
    currency === 'EUR'
      ? '1'
      : parseRate($(`[data-recurring-expense-rate="${currency}"]`).value);
  if (!rate) throw new Error(t('invalidRate'));
  return {
    month: state.month,
    name: row.dataset.name,
    currency,
    amount_minor: amount,
    rate,
  };
}

function updateRecurringExpenseTotals() {
  const form = $('#recurringExpenseForm');
  if (!form) return;
  const entries = [];
  let complete = true;
  for (const row of form.querySelectorAll('[data-recurring-expense-row]')) {
    try {
      const entry = readRow(row);
      row.querySelector('[data-recurring-expense-eur]').innerHTML = moneyHTML(
        recurringExpenseTotal([entry]),
      );
      entries.push(entry);
    } catch {
      row.querySelector('[data-recurring-expense-eur]').textContent = '—';
      complete = false;
    }
  }
  $('#recurringExpenseTotal').innerHTML = complete
    ? moneyHTML(recurringExpenseTotal(entries))
    : '—';
  for (const group of form.querySelectorAll('[data-recurring-group]')) {
    try {
      const members = [
        ...group.querySelectorAll('[data-recurring-expense-row]'),
      ].map(readRow);
      group.querySelector('[data-recurring-group-total]').innerHTML = moneyHTML(
        recurringExpenseTotal(members),
      );
    } catch {
      group.querySelector('[data-recurring-group-total]').textContent = '—';
    }
  }
}

function addRecurringExpenseRow(form) {
  const entry = readNewEntry(form, 'recurringExpense');
  const group = [...document.querySelectorAll('[data-recurring-group]')].find(
    (group) => group.dataset.recurringGroup === form.elements.group.value,
  );
  group
    .querySelector('[data-recurring-group-empty]')
    .insertAdjacentHTML('beforebegin', recurringExpenseRow(entry));
  $('#recurringExpenseListEmpty').hidden = true;
  state.dirty = true;
  refreshRecurringExpenseGroups();
  syncRecurringExpenseRates();
  updateRecurringExpenseTotals();
  applyAmountVisibility();
  const selectedGroup = form.elements.group.value;
  form.reset();
  form.elements.group.value = selectedGroup;
  form.elements.name.focus();
}
function editRecurringExpenseRow(button) {
  editEntry(button, 'recurringExpense', updateRecurringExpenseTotals);
}

function editRecurringExpenseAmount(button) {
  editAmount(button, 'recurringExpense', updateRecurringExpenseTotals);
}

function removeRecurringExpenseRow(button) {
  button.closest('[data-recurring-expense-row]').remove();
  refreshRecurringExpenseGroups();
  $('#recurringExpenseListEmpty').hidden = !!$(
    '#recurringExpenseForm [data-recurring-expense-row]',
  );
  syncRecurringExpenseRates();
  state.dirty = true;
  updateRecurringExpenseTotals();
}

document.addEventListener('input', (event) => {
  if (event.target.closest('#recurringExpenseForm'))
    updateRecurringExpenseTotals();
});

async function saveRecurringExpense(form) {
  if (!addPendingEntry($('#addRecurringExpenseForm'), addRecurringExpenseRow))
    return false;
  const isCurrentView = captureView();
  const entries = [];
  for (const row of form.querySelectorAll('[data-recurring-expense-row]')) {
    try {
      const entry = readRow(row);
      if (!entry.name) throw new Error(t('field_name'));
      entries.push(entry);
    } catch (error) {
      notify(error.message, true);
      focusInvalidRate($('#recurringExpenseRateFields'));
      return false;
    }
  }
  const buttons = [
    ...form.querySelectorAll('button'),
    ...document.querySelectorAll('#addRecurringExpenseForm button'),
  ];
  const disabled = buttons.map((button) => button.disabled);
  buttons.forEach((button) => (button.disabled = true));
  const addForm = $('#addRecurringExpenseForm');
  form.inert = true;
  addForm.inert = true;
  try {
    await request('/recurring-expenses/' + state.month, 'PUT', {
      entries,
      groups: readRecurringExpenseGroups(),
    });
    if (!isCurrentView()) return false;
    state.dirty = false;
    await renderRecurringExpenses();
    notify(t('recurringExpenseSaved'));
    return true;
  } finally {
    form.inert = false;
    addForm.inert = false;
    buttons.forEach((button, i) => {
      if (button.isConnected) button.disabled = disabled[i];
    });
  }
}

async function deleteRecurringExpense() {
  if (
    !(await showConfirm({
      title: t('deleteRecurringExpense'),
      message: t('confirmDeleteRecurringExpense'),
      confirmLabel: t('delete'),
      cancelLabel: t('cancel'),
      danger: true,
    }))
  )
    return;
  await request('/recurring-expenses/' + state.month, 'PUT', { entries: [] });
  state.dirty = false;
  await renderRecurringExpenses();
  notify(t('recurringExpenseDeleted'));
}

async function loadRecurringExpenseRates(button) {
  const month = state.month;
  const inputs = [
    ...document.querySelectorAll('[data-recurring-expense-rate]'),
  ];
  if (!inputs.length) return;
  const initial = new Map(inputs.map((input) => [input, input.value]));
  button.disabled = true;
  const saveButton = $('#recurringExpenseForm [type="submit"]');
  saveButton.disabled = true;
  const status = $('#recurringExpenseRateStatus');
  status.textContent = t('loading');
  try {
    const result = await api(
      '/exchange-rates?month=' + encodeURIComponent(month),
      { cache: 'no-store' },
    );
    if (!button.isConnected || state.month !== month) return;
    let count = 0;
    for (const input of inputs) {
      const rate = result.rates[input.dataset.recurringExpenseRate];
      if (input.isConnected && rate && input.value === initial.get(input)) {
        input.value = rate;
        count++;
      }
    }
    if (count) state.dirty = true;
    updateRecurringExpenseTotals();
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
  renderRecurringExpenses,
  saveRecurringExpense,
  deleteRecurringExpense,
  loadRecurringExpenseRates,
  addRecurringExpenseRow,
  removeRecurringExpenseRow,
  editRecurringExpenseRow,
  editRecurringExpenseAmount,
};
