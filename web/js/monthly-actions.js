import { captureView, state } from './state.js';
import { api, request } from './api.js';
import { t } from './messages.js';
import { rateText, parseRate } from './format.js';
import { readAmount } from './amount-input.js';
import { updateMonthDraft } from './monthly.js';
import { $, notify } from './ui.js';
import { render, refresh } from './router.js';

async function loadRates(button) {
  const month = state.month;
  const inputs = [...document.querySelectorAll('[data-rate]')].filter(
    (input) => !input.readOnly,
  );
  if (!inputs.length) return;
  const initial = new Map(inputs.map((input) => [input, input.value]));
  const saveButton = $('[data-action="saveMonth"]');
  button.disabled = true;
  if (saveButton) saveButton.disabled = true;
  const status = $('#rateLoadStatus');
  status.textContent = t('loading');
  try {
    const result = await api(
      '/exchange-rates?month=' + encodeURIComponent(month),
      { cache: 'no-store' },
    );
    if (
      state.page !== 'monthly' ||
      state.month !== month ||
      !button.isConnected
    )
      return;
    let count = 0;
    for (const input of inputs) {
      const rate = result.rates[input.dataset.rate];
      if (input.isConnected && input.value === initial.get(input) && rate) {
        input.value = rateText(rate);
        input.classList.remove('invalid');
        input.removeAttribute('aria-invalid');
        count++;
      }
    }
    if (count) {
      state.dirty = true;
      updateMonthDraft();
    }
    status.textContent = t('ratesLoaded')
      .replace('{date}', result.date)
      .replace('{count}', count);
  } catch (err) {
    if (button.isConnected) status.textContent = t('ratesLoadFailed');
  } finally {
    if (button.isConnected) button.disabled = false;
    if (saveButton?.isConnected) saveButton.disabled = false;
  }
}
// Resolves to true only when the month was stored.
async function saveMonth() {
  const isCurrentView = captureView();
  const inputs = [...document.querySelectorAll('[data-balance],[data-rate]')];
  const balances = [],
    rates = [];
  let bad = null;
  for (const el of inputs) {
    el.classList.remove('invalid');
    try {
      if (el.dataset.balance) {
        const v = readAmount(el.value, el.dataset.currency);
        if (v != null)
          balances.push({
            account_id: Number(el.dataset.balance),
            amount_minor: v,
          });
      }
      if (el.dataset.rate) {
        const v = parseRate(el.value);
        if (v != null) rates.push({ currency: el.dataset.rate, rate: v });
      }
    } catch (e) {
      el.classList.add('invalid');
      el.setAttribute('aria-invalid', 'true');
      if (!bad) notify(e.message, true);
      bad ||= el;
    }
  }
  if (bad) {
    // Take the user to the first problem, even inside a collapsed group.
    bad.closest('.is-collapsed')?.querySelector('.group-toggle').click();
    bad.focus();
    return false;
  }
  const included = new Set(balances.map((b) => b.account_id));
  const requiredCurrencies = new Set(
    [
      ...(state.monthData?.accounts || []),
      ...(state.monthData?.editable_accounts || []).filter((a) =>
        included.has(a.id),
      ),
    ].map((a) => a.currency),
  );
  const requiredRates = rates.filter((r) => requiredCurrencies.has(r.currency));
  const buttons = [
    ...document.querySelectorAll(
      '[data-action="saveMonth"],[data-action="loadRates"]',
    ),
  ];
  buttons.forEach((button) => (button.disabled = true));
  const content = $('#pageContent');
  content.inert = true;
  try {
    await request('/months/' + state.month, 'PUT', {
      balances,
      rates: requiredRates,
    });
    if (!isCurrentView()) return false;
    await refresh();
    if (!isCurrentView()) return false;
    state.dirty = false;
    await render();
    notify(t(state.monthData?.complete ? 'saved' : 'savedIncomplete'));
    return true;
  } catch (e) {
    notify(t('endpointError') + ' ' + e.message, true);
    return false;
  } finally {
    if (isCurrentView()) content.inert = false;
    buttons.forEach((button) => {
      if (button.isConnected) button.disabled = false;
    });
  }
}

export { loadRates, saveMonth };
