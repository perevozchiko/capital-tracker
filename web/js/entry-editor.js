import { state } from './state.js';
import { t } from './messages.js';
import {
  escapeHTML,
  minorToInput,
  moneyHTML,
  monthLabel,
  parseRate,
} from './format.js';
import { readAmount } from './amount-input.js';
import { $, applyAmountVisibility, notify } from './ui.js';

const attributeOf = (kind) =>
  kind.replace(/[A-Z]/g, (letter) => '-' + letter.toLowerCase());

function readNonnegative(value, currency, kind) {
  const amount = readAmount(value, currency);
  if (amount == null || BigInt(amount) < 0n)
    throw new Error(t(kind + 'Nonnegative'));
  return amount;
}

// Change a draft row; the page's Save button persists the month's snapshot.
function changeRow(row, kind, name, amount, updateTotals) {
  if (name === row.dataset.name && amount === row.dataset.amountMinor) return;
  const attribute = attributeOf(kind);
  row.dataset.name = name;
  row.dataset.amountMinor = amount;
  row.querySelector(`[data-${attribute}-name]`).textContent = name;
  row.querySelector(`[data-${attribute}-amount]`).innerHTML = moneyHTML(
    amount,
    row.dataset.currency,
  );
  state.dirty = true;
  updateTotals();
  applyAmountVisibility();
}

// The amount cell of an income or expense row: click it to edit in place.
export function amountCell(entry, kind) {
  const attribute = attributeOf(kind);
  const action = `edit${kind[0].toUpperCase() + kind.slice(1)}Amount`;
  return `<div class="account-balance entry-amount"><button type="button" class="amount-edit" data-action="${action}" title="${t('editAmount')}"><strong data-${attribute}-amount>${moneyHTML(entry.amount_minor, entry.currency)}</strong></button></div>
    <div class="account-balance entry-eur"><strong data-${attribute}-eur>—</strong></div>`;
}

export function editAmount(button, kind, updateTotals) {
  const row = button.closest('.income-list-row');
  const form = row?.closest('form');
  if (state.snapshotID || !form || form.inert || button.hidden) return;
  const input = document.createElement('input');
  input.type = 'text';
  input.className = 'amount-inline';
  input.inputMode = 'decimal';
  input.autocomplete = 'off';
  input.value = minorToInput(row.dataset.amountMinor);
  input.setAttribute(
    'aria-label',
    `${t(kind + 'Amount')} — ${row.dataset.name}`,
  );
  const draggable = row.draggable;
  let open = true;
  const close = () => {
    open = false;
    row.draggable = draggable;
    button.hidden = false;
    input.remove();
  };
  // Returns false and keeps the field open when the amount cannot be used.
  const commit = () => {
    let amount;
    try {
      amount = readNonnegative(input.value, row.dataset.currency, kind);
    } catch (error) {
      notify(error.message, true);
      return false;
    }
    close();
    changeRow(row, kind, row.dataset.name, amount, updateTotals);
    return true;
  };
  input.addEventListener('keydown', (event) => {
    if (event.isComposing) return;
    if (event.key === 'Enter') {
      // Enter continues down the list instead of submitting the month.
      event.preventDefault();
      if (!commit()) return;
      const amounts = [...form.querySelectorAll('.amount-edit')].filter(
        (item) => item.offsetParent,
      );
      const next = amounts[amounts.indexOf(button) + 1];
      if (next) next.click();
      else button.focus();
    } else if (event.key === 'Escape') {
      event.preventDefault();
      close();
      button.focus();
    }
  });
  input.addEventListener('blur', () => {
    if (open && !commit()) close();
  });
  row.draggable = false;
  button.hidden = true;
  button.after(input);
  input.focus();
  input.select();
}

export function editEntry(button, kind, updateTotals) {
  const attribute = attributeOf(kind);
  const row = button.closest(`[data-${attribute}-row]`);
  const form = row?.closest('form');
  if (state.snapshotID || !form || form.inert) return;
  if (document.getElementById('entryEditDialog')) return;
  button.closest('details')?.removeAttribute('open');

  const month = state.month;
  const dialog = document.createElement('dialog');
  dialog.id = 'entryEditDialog';
  dialog.className = 'app-dialog';
  dialog.setAttribute('aria-labelledby', 'entryEditTitle');
  dialog.setAttribute('aria-describedby', 'entryEditHelp');
  dialog.innerHTML = `<form id="entryEditForm">
    <div class="dialog-heading"><h2 id="entryEditTitle">${t('edit' + kind[0].toUpperCase() + kind.slice(1))}</h2></div>
    <div class="dialog-fields">
      <p class="caption" id="entryEditHelp">${t(kind === 'recurringExpense' ? 'editRecurringExpenseHelp' : 'editMonthlyEntryHelp').replace('{month}', escapeHTML(monthLabel(month)))}</p>
      <label for="entryEditName">${t(kind + 'Name')}</label>
      <input id="entryEditName" name="name" maxlength="100" required value="${escapeHTML(row.dataset.name)}">
      <label for="entryEditAmount">${t(kind + 'Amount')} · ${escapeHTML(row.dataset.currency)}</label>
      <input id="entryEditAmount" name="amount" type="text" inputmode="decimal" autocomplete="off" required value="${minorToInput(row.dataset.amountMinor)}">
    </div>
    <div class="dialog-actions"><button class="btn" type="button" data-entry-edit-cancel>${t('cancel')}</button><button class="btn btn-primary" type="submit">${t('confirm')}</button></div>
  </form>`;
  const nameInput = dialog.querySelector('[name="name"]');
  const amountInput = dialog.querySelector('[name="amount"]');
  dialog.addEventListener('input', (event) =>
    event.target.setCustomValidity(''),
  );
  dialog.querySelector('form').addEventListener('submit', (event) => {
    event.preventDefault();
    if (
      state.snapshotID ||
      !row.isConnected ||
      form.inert ||
      state.month !== month
    ) {
      dialog.close();
      return;
    }
    const name = nameInput.value.trim();
    if (!name) {
      nameInput.setCustomValidity(t('field_name'));
      nameInput.reportValidity();
      return;
    }
    let amount;
    try {
      amount = readNonnegative(amountInput.value, row.dataset.currency, kind);
    } catch (error) {
      amountInput.setCustomValidity(error.message);
      amountInput.reportValidity();
      return;
    }
    changeRow(row, kind, name, amount, updateTotals);
    dialog.close();
  });
  dialog
    .querySelector('[data-entry-edit-cancel]')
    .addEventListener('click', () => dialog.close());
  dialog.addEventListener('click', (event) => {
    if (event.target === dialog) dialog.close();
  });
  dialog.addEventListener('close', () => dialog.remove(), { once: true });
  document.body.append(dialog);
  dialog.showModal();
  nameInput.focus();
}

// Read the "Add" form shared by the income and expense screens.
export function readNewEntry(form, kind) {
  const name = form.elements.name.value.trim();
  if (!name) throw new Error(t('field_name'));
  const currency = form.elements.currency.value;
  const amount_minor = readNonnegative(
    form.elements.amount.value,
    currency,
    kind,
  );
  return { name, currency, amount_minor };
}

// Saving a month also takes the entry still waiting in the "Add" form, so
// pressing Save instead of Add never drops what was typed.
export function addPendingEntry(form, addRow) {
  const { name, amount } = form.elements;
  if (!name.value.trim() && !amount.value.trim()) return true;
  try {
    addRow(form);
    return true;
  } catch (error) {
    notify(error.message, true);
    (name.value.trim() ? amount : name).focus();
    return false;
  }
}

// Point at the first exchange rate that prevents saving.
export function focusInvalidRate(container) {
  for (const input of container.querySelectorAll('input')) {
    try {
      if (parseRate(input.value)) continue;
    } catch {}
    input.classList.add('invalid');
    input.setAttribute('aria-invalid', 'true');
    input.focus();
    return;
  }
}

// "Save and continue" for a screen whose save function throws on failure.
export function entrySaver(form, save) {
  return async () => {
    try {
      return (await save($(form))) === true;
    } catch (error) {
      notify(error.message, true);
      return false;
    }
  };
}
