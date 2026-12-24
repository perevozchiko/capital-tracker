import { state } from './state.js';
import { t } from './messages.js';
import { escapeHTML, monthLabel } from './format.js';
import { refreshChartLabels } from './chart.js';
import { showConfirm } from './dialogs.js';

const $ = (selector) => document.querySelector(selector);
// One pictogram per screen, shared by the sidebar, tab bar and dashboard.
const icons = {
  dashboard:
    '<path d="M4 11 12 4l8 7v8a1 1 0 0 1-1 1h-4v-6h-6v6H5a1 1 0 0 1-1-1Z"/>',
  monthly:
    '<rect x="3.5" y="5" width="17" height="15" rx="2.5"/><path d="M3.5 10h17M8 3v4M16 3v4"/>',
  incomes:
    '<circle cx="12" cy="12" r="8.5"/><path d="M12 8v8m-3.5-3.5L12 16l3.5-3.5"/>',
  expenses:
    '<circle cx="12" cy="12" r="8.5"/><path d="M12 16V8m-3.5 3.5L12 8l3.5 3.5"/>',
  accounts:
    '<rect x="3" y="6" width="18" height="13" rx="2.5"/><path d="M3 10.5h18M7 15h3"/>',
  recurringExpenses:
    '<path d="M19.5 12a7.5 7.5 0 0 1-13 5.1M4.5 12a7.5 7.5 0 0 1 13-5.1"/><path d="M17.8 3.2v3.9h-3.9M6.2 20.8v-3.9h3.9"/>',
  fxRates:
    '<path d="M4 8.5h15m-3.5-3.5L19 8.5 15.5 12M20 15.5H5m3.5-3.5L5 15.5 8.5 19"/>',
  settings:
    '<path d="M4 7h9M17.5 7H20M4 17h2.5M11 17h9"/><circle cx="15.2" cy="7" r="2.2"/><circle cx="8.8" cy="17" r="2.2"/>',
  more: '<circle cx="5.5" cy="12" r="1.3"/><circle cx="12" cy="12" r="1.3"/><circle cx="18.5" cy="12" r="1.3"/>',
};
const icon = (name) =>
  `<svg class="icon" viewBox="0 0 24 24" aria-hidden="true">${icons[name]}</svg>`;
// The screens used every month sit in the phone tab bar; the rest stay in the drawer.
// A third entry is a fuller accessible name for a shortened visible label.
const mobileTabs = [
  ['dashboard', 'familyHome'],
  ['monthly', 'familyMonthly'],
  ['incomes', 'navIncomes'],
  ['expenses', 'familyExpenses', 'navExpenses'],
];
// Every field that holds a money amount and follows the privacy toggle.
const amountInputs =
  '[data-balance],[data-income],[data-expense],[data-recurring-expense]';
// Safari on macOS and Firefox show a month field as plain "2026-09" text.
const nativeMonthPicker = (() => {
  const input = document.createElement('input');
  input.type = 'month';
  return input.type === 'month';
})();
function notify(message, failed = false) {
  const element = $('#toast');
  element.textContent = message;
  element.classList.add('visible');
  element.classList.toggle('toast-error', failed);
  clearTimeout(notify.timer);
  notify.timer = setTimeout(() => element.classList.remove('visible'), 3500);
}
function themeApply() {
  const choice = state.settings.theme;
  const dark = window.matchMedia('(prefers-color-scheme: dark)').matches;
  document.documentElement.dataset.theme =
    choice === 'system' ? (dark ? 'dark' : 'light') : choice;
  try {
    localStorage.setItem('capital-appearance', choice);
  } catch {}
}
// A name or amount typed into an "Add" form that was never added to the list.
const pendingEntryForms = () =>
  [
    ...document.querySelectorAll(
      '#addIncomeForm,#addExpenseForm,#addRecurringExpenseForm',
    ),
  ].filter(
    (form) =>
      form.elements.name.value.trim() || form.elements.amount.value.trim(),
  );
const hasUnsavedChanges = () => state.dirty || pendingEntryForms().length > 0;
async function confirmClean() {
  if (!hasUnsavedChanges()) return true;
  const choice = await showConfirm({
    title: t('unsavedTitle'),
    message: t('unsaved'),
    confirmLabel: t('discard'),
    cancelLabel: t('keepEditing'),
    saveLabel: state.saver ? t('saveAndContinue') : '',
    danger: true,
  });
  if (choice === 'save') return state.saver();
  if (!choice) return false;
  pendingEntryForms().forEach((form) => form.reset());
  state.dirty = false;
  return true;
}
function monthControls() {
  const picker = `<input id="monthPicker" class="btn month-picker" type="month" value="${state.month}" min="1900-01" max="2200-12" aria-label="${t('goToMonth')}">`;
  // Where the browser draws a real month field, it already shows the month.
  const label = `<label for="monthPicker"${nativeMonthPicker ? ' class="visually-hidden"' : ''}>${escapeHTML(monthLabel(state.month))}</label>`;
  return `<div class="toolbar"><div class="month-switch"><button class="btn btn-icon" type="button" data-action="monthPrev" aria-label="${t('earlier')}">‹</button>${label}${nativeMonthPicker ? picker : ''}<button class="btn btn-icon" type="button" data-action="monthNext" aria-label="${t('later')}">›</button></div><button class="btn" type="button" data-action="monthCurrent">${t('currentMonth')}</button>${nativeMonthPicker ? '' : picker}</div>`;
}
function statusPill(d) {
  return `<span class="pill ${d.complete ? 'good' : 'bad'}">${d.complete ? t('complete') : t('incomplete')}</span>`;
}
function renderNav() {
  const routes = [
    ['dashboard', 'navDashboard'],
    ['accounts', 'navAccounts'],
    ['monthly', 'navMonthly'],
    ['incomes', 'navIncomes'],
    ['expenses', 'navExpenses'],
    ['recurringExpenses', 'navRecurringExpenses'],
    ['fxRates', 'navFXRates'],
    ['settings', 'navSettings'],
  ];
  $('#navigation').innerHTML = routes
    .map(
      ([key, label]) =>
        `<button class="nav-item ${state.page === key ? 'active' : ''}" data-page="${key}" ${state.page === key ? 'aria-current="page"' : ''}>${icon(key)}<span>${t(label)}</span></button>`,
    )
    .join('');
  const onTab = mobileTabs.some(([key]) => key === state.page);
  $('#mobileBottomNav').innerHTML =
    mobileTabs
      .map(
        ([key, label, name]) =>
          `<button type="button" class="mobile-bottom-item ${state.page === key ? 'active' : ''}" data-page="${key}" ${state.page === key ? 'aria-current="page"' : ''} ${name ? `aria-label="${t(name)}" title="${t(name)}"` : ''}><svg viewBox="0 0 24 24" aria-hidden="true">${icons[key]}</svg><span>${t(label)}</span></button>`,
      )
      .join('') +
    `<button type="button" class="mobile-bottom-item ${onTab ? '' : 'active'}" data-action="mobileMore" aria-label="${t('familyMore')}"><svg viewBox="0 0 24 24" aria-hidden="true">${icons.more}</svg><span>${t('familyMore')}</span></button>`;
  document.querySelectorAll('[data-i18n]').forEach((el) => {
    el.textContent = t(
      el.dataset.i18n === 'localOnly' && state.authEnabled
        ? 'privateServer'
        : el.dataset.i18n,
    );
  });
}
// While amounts are hidden, only the field being edited shows its digits.
function maskAmountInput(input) {
  const hidden = document.documentElement.dataset.hideAmounts === 'true';
  const type = hidden && input !== document.activeElement ? 'password' : 'text';
  if (input.type !== type) input.type = type;
}
function applyAmountVisibility() {
  const hidden = document.documentElement.dataset.hideAmounts === 'true';
  const button = $('#amountVisibility');
  button.setAttribute('aria-pressed', String(hidden));
  button.setAttribute('aria-label', t(hidden ? 'showAmounts' : 'hideAmounts'));
  button.title = t(hidden ? 'showAmounts' : 'hideAmounts');
  document.querySelectorAll(amountInputs).forEach(maskAmountInput);
  refreshChartLabels();
}
function toggleAmountVisibility() {
  const hidden = document.documentElement.dataset.hideAmounts !== 'true';
  document.documentElement.dataset.hideAmounts = String(hidden);
  applyAmountVisibility();
}
function renderHeader() {
  applyAmountVisibility();
  const names = {
    dashboard: 'navDashboard',
    accounts: 'navAccounts',
    monthly: 'navMonthly',
    incomes: 'navIncomes',
    expenses: 'navExpenses',
    recurringExpenses: 'navRecurringExpenses',
    fxRates: 'navFXRates',
    settings: 'navSettings',
    closeMonth: 'guideTitle',
  };
  $('#pageHeading').textContent = t(names[state.page]);
  $('#sectionEyebrow').textContent = t('appName');
  $('#headerActions').innerHTML = [
    'dashboard',
    'monthly',
    'incomes',
    'expenses',
    'recurringExpenses',
    'fxRates',
    'closeMonth',
  ].includes(state.page)
    ? monthControls()
    : state.page === 'accounts'
      ? `${monthControls()}<button class="btn btn-primary" data-action="focusAdd">+ ${t('addAccount')}</button>`
      : '';
  document.documentElement.lang = 'en';
  document.title = `${state.instanceLabel ? `[${state.instanceLabel}] ` : ''}${t(names[state.page])} · Capital Tracker`;
}
// Explanations stay available without pushing the fields down the page.
function helpNote(...paragraphs) {
  return `<details class="help-note"><summary>${t('howItWorks')}</summary>${paragraphs.map((text) => `<p>${text}</p>`).join('')}</details>`;
}
function groupVisibilityButtons() {
  return `<button type="button" class="btn btn-small" data-action="groupCollapseAll">${t('collapseAllGroups')}</button><button type="button" class="btn btn-small" data-action="groupExpandAll">${t('expandAllGroups')}</button>`;
}
function emptyStart() {
  return `<div class="card empty"><h2>${t('welcome')}</h2><p>${t('welcomeBody')}</p><button type="button" class="btn btn-primary" data-page="accounts">+ ${t('addAccount')}</button></div>`;
}

export {
  $,
  icon,
  notify,
  themeApply,
  toggleAmountVisibility,
  applyAmountVisibility,
  maskAmountInput,
  amountInputs,
  hasUnsavedChanges,
  confirmClean,
  helpNote,
  statusPill,
  renderNav,
  renderHeader,
  emptyStart,
  groupVisibilityButtons,
};
