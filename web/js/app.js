import { bindChartControls } from './chart.js';
import { bindMobileMenu } from './mobile-menu.js';
import { checkLogin, logout } from './auth.js';
import {
  checkUpdate,
  startUpdate,
  monitorUpdates,
  updatePending,
} from './updates.js';
import { state, currentMonth } from './state.js';
import { api, request } from './api.js';
import { t } from './messages.js';
import { escapeHTML, monthLabel, nextMonth, moneyHTML } from './format.js';
import {
  $,
  amountInputs,
  hasUnsavedChanges,
  maskAmountInput,
  notify,
  themeApply,
  toggleAmountVisibility,
} from './ui.js';
import { settleAmount } from './amount-input.js';
import { showConfirm } from './dialogs.js';
import { navigate, setMonth, render, refresh, mutation } from './router.js';
import {
  balanceChanged,
  balanceKey,
  copyPrevious,
  fillPrevious,
  toggleSign,
  updateMonthDraft,
} from './monthly.js';
import { startGuide, guideNext, exitGuide } from './guide-actions.js';
import {
  exportJSON,
  exportCSV,
  exportExcel,
  importJSON,
  clearAllData,
} from './data-actions.js';
import {
  createBackup,
  previewBackup,
  restoreBackup,
  renderBackupPanel,
  loadBackupPreview,
  backupActionAllowed,
} from './backups.js';
import { loadRates, saveMonth } from './monthly-actions.js';
import {
  saveAssignments,
  orderedAssignments,
  groupAction,
  accountAction,
  submitAccountEdit,
  bindAccountDragAndDrop,
  moveAccountIn,
} from './account-actions.js';

import {
  saveIncome,
  deleteIncome,
  loadIncomeRates,
  addIncomeRow,
  removeIncomeRow,
  editIncomeRow,
  editIncomeAmount,
  copyIncome,
} from './incomes.js';

import {
  saveExpense,
  deleteExpense,
  loadExpenseRates,
  addExpenseRow,
  removeExpenseRow,
  editExpenseRow,
  editExpenseAmount,
} from './expenses.js';
import {
  saveRecurringExpense,
  deleteRecurringExpense,
  loadRecurringExpenseRates,
  addRecurringExpenseRow,
  removeRecurringExpenseRow,
  editRecurringExpenseRow,
  editRecurringExpenseAmount,
} from './recurring-expenses.js';

bindAccountDragAndDrop();

bindChartControls();
bindMobileMenu();

window
  .matchMedia('(prefers-color-scheme: dark)')
  .addEventListener('change', () => {
    if (state.settings.theme === 'system') themeApply();
  });
window.addEventListener('beforeunload', (e) => {
  if (hasUnsavedChanges()) {
    e.preventDefault();
    e.returnValue = '';
  }
});
document.addEventListener('click', async (e) => {
  const node = e.target.closest('[data-page],[data-action]');
  if (!node) return;
  const page = node.dataset.page;
  if (page) {
    await navigate(page);
    return;
  }
  const action = node.dataset.action,
    id = Number(node.dataset.id);
  try {
    if (action === 'mobileMore') {
      $('#mobileMenu').click();
      return;
    }
    if (state.snapshotID && !backupActionAllowed(action)) return;
    if (action === 'exitBackup') location.assign('/');
    else if (action === 'createBackup') await createBackup(node);
    else if (action === 'previewBackup')
      await previewBackup(node.dataset.backupId);
    else if (action === 'restoreBackup')
      await restoreBackup(node.dataset.backupId, node);
    else if (action === 'reloadBackups') await renderBackupPanel();
    else if (action === 'logout') await logout();
    else if (action === 'checkUpdate') await checkUpdate();
    else if (action === 'startUpdate') await startUpdate();
    else if (action === 'toggleAmounts') toggleAmountVisibility();
    else if (action === 'monthPrev') await setMonth(nextMonth(state.month, -1));
    else if (action === 'monthNext') await setMonth(nextMonth(state.month, 1));
    else if (action === 'monthCurrent') {
      const month = currentMonth();
      if (month !== state.month) await setMonth(month);
    } else if (action === 'focusAdd') {
      $('#accountName')?.focus();
    } else if (action === 'toggleGroup' || action?.startsWith('group'))
      await groupAction(
        action,
        Number(node.dataset.groupId),
        node.dataset.groupKey,
      );
    else if (action === 'exportJSON') await exportJSON();
    else if (action === 'exportCSV') await exportCSV();
    else if (action === 'exportExcel') await exportExcel();
    else if (action === 'importJSON') $('#jsonFileInput')?.click();
    else if (action === 'clearAllData') await clearAllData();
    else if (action === 'copyPrevious') {
      copyPrevious(document.querySelector(`[data-balance="${id}"]`));
    } else if (action === 'fillPrevious') {
      const count = fillPrevious();
      notify(
        t('previousFilled')
          .replace('{count}', count)
          .replace('{month}', monthLabel(nextMonth(state.month, -1))),
      );
    } else if (action === 'toggleSign')
      toggleSign(document.querySelector(`[data-balance="${id}"]`));
    else if (action === 'startGuide') await startGuide();
    else if (action === 'guideNext') await guideNext(node);
    else if (action === 'guideExit') await exitGuide();
    else if (action === 'copyIncome') copyIncome();
    else if (action === 'editIncomeAmount') editIncomeAmount(node);
    else if (action === 'editExpenseAmount') editExpenseAmount(node);
    else if (action === 'editRecurringExpenseAmount')
      editRecurringExpenseAmount(node);
    else if (action === 'loadRates') await loadRates(node);
    else if (action === 'editIncomeRow') editIncomeRow(node);
    else if (action === 'editExpenseRow') editExpenseRow(node);
    else if (action === 'editRecurringExpenseRow')
      editRecurringExpenseRow(node);
    else if (action === 'removeExpenseRow') removeExpenseRow(node);
    else if (action === 'deleteExpense') await deleteExpense();
    else if (action === 'loadExpenseRates') await loadExpenseRates(node);
    else if (action === 'removeRecurringExpenseRow')
      removeRecurringExpenseRow(node);
    else if (action === 'deleteRecurringExpense')
      await deleteRecurringExpense();
    else if (action === 'loadRecurringExpenseRates')
      await loadRecurringExpenseRates(node);
    else if (action === 'removeIncomeRow') removeIncomeRow(node);
    else if (action === 'deleteIncome') await deleteIncome();
    else if (action === 'loadIncomeRates') await loadIncomeRates(node);
    else if (action === 'saveMonth') await saveMonth();
    else if (action === 'deleteMonth') {
      if (
        !state.monthData?.exists ||
        !(await showConfirm({
          title: t('deleteMonth'),
          message: t('confirmDeleteMonth'),
          confirmLabel: t('delete'),
          cancelLabel: t('cancel'),
          danger: true,
        }))
      )
        return;
      await request('/months/' + state.month, 'DELETE', { confirm: true });
      await refresh();
      state.month = state.months.at(-1)?.month || state.month;
      await render();
      notify(t('monthDeleted'));
    } else if (id) await accountAction(action, id);
  } catch (err) {
    notify(err.message || t('error'), true);
  }
});
document.addEventListener('submit', async (e) => {
  if (state.snapshotID && !e.target.matches('.chart-custom-range')) {
    e.preventDefault();
    return;
  }
  if (e.target.id === 'addExpenseForm') {
    e.preventDefault();
    try {
      addExpenseRow(e.target);
    } catch (error) {
      notify(error.message, true);
    }
    return;
  }
  if (e.target.id === 'expenseForm') {
    e.preventDefault();
    try {
      await saveExpense(e.target);
    } catch (error) {
      notify(error.message, true);
    }
    return;
  }
  if (e.target.id === 'addRecurringExpenseForm') {
    e.preventDefault();
    try {
      addRecurringExpenseRow(e.target);
    } catch (error) {
      notify(error.message, true);
    }
    return;
  }
  if (e.target.id === 'recurringExpenseForm') {
    e.preventDefault();
    try {
      await saveRecurringExpense(e.target);
    } catch (error) {
      notify(error.message, true);
    }
    return;
  }
  if (e.target.id === 'addIncomeForm') {
    e.preventDefault();
    try {
      addIncomeRow(e.target);
    } catch (error) {
      notify(error.message, true);
    }
    return;
  }
  if (e.target.id === 'incomeForm') {
    e.preventDefault();
    try {
      await saveIncome(e.target);
    } catch (error) {
      notify(error.message, true);
    }
    return;
  }
  if (e.target.id === 'editAccountForm') {
    e.preventDefault();
    await submitAccountEdit(e.target);
    return;
  }
  if (e.target.id !== 'addAccountForm') return;
  e.preventDefault();
  const form = e.target;
  await mutation(async () => {
    await request('/accounts', 'POST', {
      name: form.elements.name.value,
      currency: form.elements.currency.value,
      start_month: form.elements.start.value,
      group_id: form.elements.group.value
        ? Number(form.elements.group.value)
        : null,
    });
    notify(t('accountCreated'));
  });
});
document.addEventListener('input', (e) => {
  if (e.target.matches('.editor-input')) {
    state.dirty = true;
    e.target.classList.remove('invalid');
    e.target.removeAttribute('aria-invalid');
    if (e.target.matches('[data-balance]')) balanceChanged(e.target);
    if (e.target.matches('[data-balance],[data-rate]')) updateMonthDraft();
  }
});
document.addEventListener('keydown', (e) => {
  if (e.target.matches('[data-balance],[data-rate]')) balanceKey(e);
});
// Hidden amounts: show digits only in the field being edited.
for (const type of ['focusin', 'focusout'])
  document.addEventListener(type, (e) => {
    if (!e.target.matches?.(amountInputs)) return;
    if (type === 'focusin') e.target.type = 'text';
    // While focusout runs, the field may still count as the active element.
    else queueMicrotask(() => maskAmountInput(e.target));
  });
// Keep the phone keyboard open while a balance changes sign.
document.addEventListener('mousedown', (e) => {
  if (e.target.closest('.balance-sign')) e.preventDefault();
});
document.addEventListener('change', async (e) => {
  if (e.target.matches(amountInputs)) {
    settleAmount(
      e.target,
      e.target.dataset.currency || e.target.form?.elements.currency.value,
    );
    return;
  }
  if (e.target.id === 'jsonFileInput') {
    const file = e.target.files?.[0];
    e.target.value = '';
    await importJSON(file);
    return;
  }
  if (e.target.matches('[data-move-account]')) {
    const id = Number(e.target.dataset.moveAccount),
      group = e.target.value ? Number(e.target.value) : null;
    try {
      const items = moveAccountIn(orderedAssignments(), id, group);
      if (items) await saveAssignments(items);
    } catch (err) {
      notify(err.message || t('error'), true);
      await render();
    }
    return;
  }
  if (e.target.classList.contains('month-picker')) {
    const changed = await setMonth(e.target.value);
    if (!changed && e.target.isConnected) e.target.value = state.month;
    return;
  }
  if (e.target.id === 'themeSelect') {
    const language = 'en';
    const theme = e.target.value;
    try {
      state.settings = await request('/settings', 'PATCH', { language, theme });
      themeApply();
      await render();
    } catch (err) {
      notify(err.message, true);
      await render();
    }
  }
});
document.addEventListener('keydown', (e) => {
  if (e.key !== 'Escape') return;
  const opened = document.querySelector('.account-actions-menu[open]');
  if (opened) {
    e.preventDefault();
    opened.open = false;
    opened.querySelector('summary')?.focus();
  }
});
document.addEventListener('click', (e) => {
  if (!e.target.closest('.account-actions-menu'))
    document
      .querySelectorAll('.account-actions-menu[open]')
      .forEach((m) => (m.open = false));
  else if (e.target.closest('.action-menu-content button'))
    e.target.closest('.account-actions-menu').open = false;
});
$('#cancelEdit').addEventListener('click', () => $('#accountDialog').close());
$('#accountDialog').addEventListener('click', (e) => {
  if (e.target === e.currentTarget && !$('#editAccountForm').inert)
    e.currentTarget.close();
});
$('#accountDialog').addEventListener('cancel', (event) => {
  if ($('#editAccountForm').inert) event.preventDefault();
});
function pointTooltip(node, event) {
  const p = (
    node.dataset.chartSource === 'income'
      ? state.incomeHistory
      : node.dataset.chartSource === 'expense'
        ? state.expenseHistory
        : node.dataset.chartSource === 'recurringExpense'
          ? state.recurringExpenseHistory
          : state.history
  )[Number(node.dataset.chartIndex)];
  if (!p) return;
  const tooltip = $('#chartTooltip');
  tooltip.innerHTML = `${escapeHTML(monthLabel(p.month))} · ${moneyHTML(p.total_eur_minor)}${node.dataset.chartDecreased === 'true' ? `<br>${t('chartDecrease')}` : ''}`;
  tooltip.hidden = false;
  const rect = node.getBoundingClientRect();
  const clientX = event?.clientX || rect.left + rect.width / 2;
  const clientY = event?.clientY || rect.top;
  tooltip.style.left = `${Math.max(8, Math.min(window.innerWidth - 200, clientX - 80))}px`;
  tooltip.style.top = `${Math.max(8, clientY - 45)}px`;
}
document.addEventListener('pointerover', (e) => {
  const n = e.target.closest('[data-chart-index]');
  if (n) pointTooltip(n, e);
});
document.addEventListener('pointermove', (e) => {
  const n = e.target.closest('[data-chart-index]');
  if (n) pointTooltip(n, e);
});
document.addEventListener('pointerout', (e) => {
  if (e.target.closest('[data-chart-index]')) $('#chartTooltip').hidden = true;
});
document.addEventListener('focusin', (e) => {
  if (e.target.matches('[data-chart-index]')) pointTooltip(e.target);
});
document.addEventListener('focusout', (e) => {
  if (e.target.matches('[data-chart-index]')) $('#chartTooltip').hidden = true;
});
async function boot() {
  try {
    if (!(await checkLogin())) return;
    await loadBackupPreview();
    const [settings, metadata] = await Promise.all([
      api('/settings'),
      api('/meta'),
    ]);
    state.settings = settings;
    state.buildCommit = metadata.commit || 'unknown';
    if (metadata.label) {
      $('#instanceLabel').textContent = metadata.label;
      $('#instanceLabel').hidden = false;
      state.instanceLabel = metadata.label;
    }
    themeApply();
    await refresh();
    // state.month stays on the current calendar month: every opening starts
    // there on every screen, whatever was saved last.
    await render();
    if (new URLSearchParams(location.search).has('restored')) {
      notify(t('backupRestored'));
      history.replaceState(null, '', '/');
    }
    if (!state.snapshotID) void monitorUpdates();
    if ('serviceWorker' in navigator)
      navigator.serviceWorker.register('/sw.js').catch(() => {});
  } catch (e) {
    $('#pageContent').innerHTML =
      `<div class="card empty"><h2>${t('error')}</h2><p>${escapeHTML(e.message)}</p><button class="btn" id="retryBtn">${t('retry')}</button>${state.snapshotID ? `<button class="btn btn-primary" data-action="exitBackup">${t('returnToCurrent')}</button>` : ''}</div>`;
    $('#retryBtn')?.addEventListener('click', boot);
    if (updatePending()) setTimeout(boot, 2000);
  }
}
boot();

window.addEventListener('pageshow', (event) => {
  if (event.persisted) location.reload();
});
