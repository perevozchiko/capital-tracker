import { captureView, state, collapsedGroups } from './state.js';
import { api } from './api.js';
import { t } from './messages.js';
import { differenceMinor } from './numbers.js';
import {
  escapeHTML,
  monthLabel,
  moneyHTML,
  nextMonth,
  minorToInput,
  rateText,
  parseRate,
  pluralAccounts,
} from './format.js';
import { readAmount } from './amount-input.js';
import { incomeTotal } from './income-math.js';
import { $, statusPill, groupVisibilityButtons, helpNote } from './ui.js';
import { guideNextButton } from './guide.js';
const balanceInputs = (root = document) => [
  ...root.querySelectorAll('[data-balance]'),
];
function updateBalanceDifference(input) {
  const node = document.querySelector(
    `[data-balance-change="${input.dataset.balance}"]`,
  );
  if (!node) return;
  let current = null;
  try {
    current = readAmount(input.value, input.dataset.currency);
  } catch {}
  const delta = differenceMinor(current, input.dataset.previousMinor || null);
  const n = delta === null ? null : BigInt(delta);
  node.className =
    'balance-change ' +
    (n === null
      ? 'neutral'
      : n > 0n
        ? 'positive'
        : n < 0n
          ? 'negative'
          : 'neutral');
  node.innerHTML =
    n === null
      ? '—'
      : moneyHTML(delta, input.dataset.currency, n > 0n ? '+' : '');
}
// EUR total of the values on screen, or null while something is missing. The
// saved total always comes from the server; this one only previews the draft.
function draftTotal(inputs) {
  const required = new Set((state.monthData?.accounts || []).map((a) => a.id));
  const entries = [];
  try {
    for (const input of inputs) {
      const { balance, currency } = input.dataset;
      const amount_minor = readAmount(input.value, currency);
      if (amount_minor == null) {
        if (required.has(Number(balance))) return null;
        continue;
      }
      const rate =
        currency === 'EUR'
          ? '1'
          : parseRate($(`[data-rate="${currency}"]`).value);
      if (!rate) return null;
      entries.push({ amount_minor, rate });
    }
  } catch {
    return null;
  }
  return entries.length ? incomeTotal(entries) : null;
}
function updateMonthDraft() {
  const inputs = balanceInputs();
  const required = new Set((state.monthData?.accounts || []).map((a) => a.id));
  const filled = inputs.filter((input) => input.value.trim());
  // Accounts offered only for backfilling count once they are filled in.
  const expected = inputs.filter(
    (input) =>
      input.value.trim() || required.has(Number(input.dataset.balance)),
  ).length;
  const bar = $('#draftProgress');
  $('#draftCount').textContent = `${filled.length} / ${expected}`;
  bar.setAttribute('aria-valuemax', expected);
  bar.setAttribute('aria-valuenow', filled.length);
  bar.firstElementChild.style.width = `${expected ? Math.round((filled.length / expected) * 100) : 100}%`;
  const total = draftTotal(inputs);
  $('#draftTotal').innerHTML = total == null ? '—' : moneyHTML(total);
  $('#draftTotalLabel').textContent = t(
    state.dirty ? 'draftTotalUnsaved' : 'draftTotal',
  );
  $('[data-action="fillPrevious"]').disabled =
    !!state.snapshotID ||
    !inputs.some((input) => !input.value.trim() && input.dataset.previousMinor);
  // Until something changes, group subtotals are the ones the server saved.
  if (!state.dirty) return;
  for (const group of document.querySelectorAll('.monthly-group')) {
    const members = balanceInputs(group);
    if (!members.length) continue;
    const subtotal = draftTotal(members);
    group.querySelector('[data-group-draft]').innerHTML =
      subtotal == null ? '—' : moneyHTML(subtotal);
    group.querySelector('[data-group-note]').textContent =
      subtotal == null ? ' · ' + t('incomplete') : '';
  }
}
// Shared by typing and by every button that changes a balance.
function balanceChanged(input) {
  state.dirty = true;
  input.classList.remove('invalid');
  input.removeAttribute('aria-invalid');
  updateBalanceDifference(input);
}
function copyPrevious(input) {
  if (!input?.dataset.previousMinor) return;
  input.value = minorToInput(input.dataset.previousMinor);
  balanceChanged(input);
  updateMonthDraft();
}
function fillPrevious() {
  const empty = balanceInputs().filter(
    (input) => !input.value.trim() && input.dataset.previousMinor,
  );
  for (const input of empty) {
    input.value = minorToInput(input.dataset.previousMinor);
    balanceChanged(input);
  }
  updateMonthDraft();
  return empty.length;
}
// Phone keypads for decimals have no minus key.
function toggleSign(input) {
  if (!input) return;
  const value = input.value.trim();
  input.value = value.startsWith('-') ? value.slice(1).trim() : '-' + value;
  balanceChanged(input);
  updateMonthDraft();
  input.focus();
}
// Enter and the arrow keys walk the column like a spreadsheet; "=" in an
// empty field repeats last month.
function balanceKey(event) {
  const input = event.target;
  if (event.isComposing || event.altKey || event.ctrlKey || event.metaKey)
    return;
  if (
    event.key === '=' &&
    input.dataset.previousMinor &&
    !input.value.trim() &&
    !input.readOnly
  ) {
    event.preventDefault();
    copyPrevious(input);
    return;
  }
  const back =
    event.key === 'ArrowUp' || (event.key === 'Enter' && event.shiftKey);
  if (!back && event.key !== 'ArrowDown' && event.key !== 'Enter') return;
  event.preventDefault();
  const fields = [
    ...document.querySelectorAll('[data-balance],[data-rate]'),
  ].filter((field) => field.offsetParent && !field.readOnly && !field.disabled);
  const target = fields[fields.indexOf(input) + (back ? -1 : 1)];
  if (target) {
    target.focus();
    target.select();
  } else if (event.key === 'Enter' && !back) {
    [...document.querySelectorAll('.save-bar .btn-primary')]
      .find((button) => button.offsetParent)
      ?.focus();
  }
}
async function renderMonthly() {
  const isCurrentView = captureView();
  const previousMonth = nextMonth(state.month, -1);
  const [d, previous, groupData] = await Promise.all([
    api('/months/' + state.month),
    previousMonth >= '1900-01'
      ? api('/months/' + previousMonth)
      : Promise.resolve(null),
    api('/groups?month=' + encodeURIComponent(state.month) + '&view=monthly'),
  ]);
  if (!isCurrentView()) return;
  state.monthData = d;
  const accounts = d.editable_accounts || d.accounts;
  const balances = new Map(
    d.balances.map((b) => [b.account_id, b.amount_minor]),
  );
  const previousBalances = new Map(
    (previous?.balances || []).map((b) => [b.account_id, b.amount_minor]),
  );
  const rates = new Map(d.rates.map((r) => [r.currency, r.rate]));
  const currencies = [...new Set(accounts.map((a) => a.currency))]
    .filter((c) => c !== 'EUR')
    .sort();
  const membersByGroup = new Map();
  for (const account of accounts) {
    const id = account.group_id ?? null;
    const members = membersByGroup.get(id) || [];
    members.push(account);
    membersByGroup.set(id, members);
  }
  const balanceRow = (a) => {
    const last = previousBalances.get(a.id);
    return `<div class='editor-row balance-row'>
   <label for='b-${a.id}'>${escapeHTML(a.name)}<small>${a.currency}</small></label>
   <button type='button' class='balance-cell balance-previous' data-action='copyPrevious' data-id='${a.id}' tabindex='-1' title='${escapeHTML(t('usePrevious') + ' — ' + a.name)}' ${last == null ? 'disabled' : ''}><span class='balance-field-label'>${t('previousBalance')}</span><strong>${last == null ? '—' : moneyHTML(last, a.currency)}</strong></button>
   <div class='balance-cell balance-current'><button type='button' class='balance-sign' data-action='toggleSign' data-id='${a.id}' tabindex='-1' aria-label='${escapeHTML(t('toggleSign') + ' — ' + a.name)}'>±</button><input type='${document.documentElement.dataset.hideAmounts === 'true' ? 'password' : 'text'}' class='editor-input' id='b-${a.id}' data-balance='${a.id}' data-currency='${a.currency}' data-previous-minor='${last ?? ''}' inputmode='decimal' autocomplete='off' placeholder='${t('enterBalance')}' value='${escapeHTML(minorToInput(balances.get(a.id)))}'></div>
   <div class='balance-cell balance-difference'><span class='balance-field-label'>${t('balanceDifference')}</span><strong class='balance-change neutral' data-balance-change='${a.id}'>—</strong></div>
  </div>`;
  };
  // Organization and order are shared with Accounts. No drag, edit or action menu here.
  const groupSection = (group, id) => {
    const members = membersByGroup.get(id) || [];
    const key = id === null ? 'ungrouped' : 'g-' + id;
    const closed = collapsedGroups.has(key);
    const total =
      group.total_eur_minor == null ? '—' : moneyHTML(group.total_eur_minor);
    const totalNote =
      members.length && group.total_eur_minor == null
        ? ' · ' + t('incomplete')
        : '';
    return `<section class='account-group monthly-group ${closed ? 'is-collapsed' : ''}'>
   <div class='account-group-head'>
    <button type='button' class='group-toggle' data-action='toggleGroup' data-group-key='${key}' aria-expanded='${!closed}' aria-label='${t('toggleGroup')}'>${closed ? '▸' : '▾'}</button>
    <div class='group-caption'><strong>${escapeHTML(id === null ? t('ungrouped') : group.name)}</strong><small>${pluralAccounts(members.length)}</small></div>
    <div class='group-total'><strong data-group-draft>${total}</strong><small>${t('groupTotalEUR')}<span data-group-note>${totalNote}</span></small></div>
   </div>
   <div class='account-group-body'>${members.length ? members.map(balanceRow).join('') : `<p class='group-empty'>${t('noActiveAccounts')}</p>`}</div>
  </section>`;
  };
  const rows =
    groupData.groups.map((g) => groupSection(g, g.id)).join('') +
    groupSection(groupData.ungrouped, null);
  const exchangeRows = currencies
    .map(
      (c) =>
        `<div class='editor-row'><label for='r-${c}'>EUR → ${c}<small>${t('rateMeaning')} ${c}</small></label><input class='editor-input' id='r-${c}' data-rate='${c}' ${rates.has(c) ? 'readonly' : ''} inputmode='decimal' autocomplete='off' placeholder='${t('enterRate')}' value='${escapeHTML(rateText(rates.get(c) || ''))}'></div>`,
    )
    .join('');
  const missing = d.complete
    ? t('complete')
    : [
        d.missing_balances.length
          ? t('missingBalances') + ': ' + d.missing_balances.length
          : '',
        d.missing_rates.length
          ? t('missingRates') + ': ' + d.missing_rates.join(', ')
          : '',
      ]
        .filter(Boolean)
        .join(' · ') || t('totalProvisional');
  $('#pageContent').innerHTML =
    `<div class='status-block family-month-status'><div class='family-month-status-label'><span class='overline'>${t('status')}</span>${statusPill(d)}</div>${d.complete ? `<div class='metric-value metric-secondary'>${moneyHTML(d.total_eur_minor)}</div>` : `<p class='inline-status'>${missing}</p>`}</div>
  <div class='editor-grid'><section class='card panel'><div class='panel-heading balance-heading'><h2>${t('balance')}</h2><div class='overview-actions'><button type='button' class='btn btn-small' data-action='fillPrevious' disabled>${t('fillPrevious')}</button>${groupVisibilityButtons()}</div></div>${helpNote(t('balancesNote'), t('balancesKeyboardHelp'), t('exactTotal'))}<div class='balance-columns' aria-hidden='true'><span>${t('account')}</span><span>${escapeHTML(monthLabel(previousMonth, true))}</span><span>${escapeHTML(monthLabel(state.month, true))}</span><span>${t('balanceDifference')}</span></div>${rows}</section>
  <section class='card panel'><div class='panel-heading'><h2>${t('rates')}</h2><span class='subtle'>EUR = 1</span></div>${currencies.length ? `<button type='button' class='btn btn-small' data-action='loadRates' ${currencies.every((c) => rates.has(c)) ? 'disabled' : ''}>${t('loadRates')}</button><p class='caption' id='rateLoadStatus' aria-live='polite'></p>` : ''}<div class='editor-list'>${exchangeRows || `<p class='muted'>${t('ratesNotNeeded')}</p>`}</div>${currencies.length ? helpNote(t('ratesNote'), t('rateFormatHelp')) : ''}</section></div>
  <div class='save-bar'><div id='draftProgress' class='family-progress-bar' role='progressbar' aria-label='${t('familyAccountsProgress')}' aria-valuemin='0'><span></span></div><div class='save-bar-summary'><div class='family-month-progress-count'><span>${t('familyAccountsProgress')}</span><strong id='draftCount'></strong></div><div class='save-bar-total'><span id='draftTotalLabel'></span><strong id='draftTotal'></strong></div></div><div class='save-bar-actions'><button class='btn btn-primary save-only' data-action='saveMonth' ${accounts.length ? '' : 'disabled'}>${t('saveMonth')}</button>${guideNextButton()}</div></div>
  <div class='delete-row'><button class='btn btn-small btn-danger' data-action='deleteMonth' ${d.exists ? '' : 'disabled'}>${t('deleteMonth')}</button></div>`;
  document.querySelectorAll('[data-balance]').forEach(updateBalanceDifference);
  state.dirty = false;
  updateMonthDraft();
}

export {
  renderMonthly,
  updateMonthDraft,
  balanceChanged,
  balanceKey,
  copyPrevious,
  fillPrevious,
  toggleSign,
};
