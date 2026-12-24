import { state } from './state.js';
import { closeMobileMenu } from './mobile-menu.js';
import { api } from './api.js';
import { t } from './messages.js';
import { validMonth } from './format.js';
import { $, notify, confirmClean, renderNav, renderHeader } from './ui.js';
import { renderDashboard } from './dashboard.js';
import { renderAccounts } from './accounts.js';
import { renderMonthly } from './monthly.js';
import { saveMonth } from './monthly-actions.js';
import { renderIncomes } from './incomes.js';
import { renderExpenses } from './expenses.js';
import { renderRecurringExpenses } from './recurring-expenses.js';
import { renderFXRates } from './fx-rates.js';
import { renderSettings } from './settings.js';
import { isGuideStep, renderCloseMonth, renderGuide } from './guide.js';
import { applyBackupPreview } from './backups.js';

async function navigate(page) {
  if (!(await confirmClean())) return false;
  if (!isGuideStep(page)) state.guide = false;
  if (state.page !== page) scrollTo(0, 0);
  state.page = page;
  state.selectedAccount = null;
  render().catch((e) => notify(e.message, true));
  closeMobileMenu();
  return true;
}
async function setMonth(month) {
  if (!validMonth(month)) {
    notify(t('monthLimit'), true);
    return false;
  }
  if (!(await confirmClean())) return false;
  state.month = month;
  await render();
  return true;
}
async function render() {
  const renderID = ++state.renderID;
  const content = $('#pageContent');
  content.inert = true;
  state.saver = null;
  try {
    renderNav();
    renderHeader();
    renderGuide();
    if (state.page === 'dashboard') await renderDashboard();
    else if (state.page === 'accounts') await renderAccounts();
    else if (state.page === 'monthly') {
      state.saver = saveMonth;
      await renderMonthly();
    } else if (state.page === 'incomes') await renderIncomes();
    else if (state.page === 'expenses') await renderExpenses();
    else if (state.page === 'recurringExpenses')
      await renderRecurringExpenses();
    else if (state.page === 'fxRates') await renderFXRates();
    else if (state.page === 'closeMonth') await renderCloseMonth();
    else renderSettings();
  } finally {
    if (state.renderID === renderID) {
      applyBackupPreview();
      content.inert = false;
    }
  }
}
async function refresh() {
  const [accounts, months, history, currencies] = await Promise.all([
    api('/accounts'),
    api('/months'),
    api('/capital/history'),
    api('/currencies'),
  ]);
  state.accounts = accounts;
  state.months = months;
  state.history = history.points;
  state.currencies = currencies.currencies;
}
async function mutation(done) {
  try {
    await done();
    await refresh();
    await render();
  } catch (e) {
    notify(e.message || t('error'), true);
  }
}

export { navigate, setMonth, render, refresh, mutation };
