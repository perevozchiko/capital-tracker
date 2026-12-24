import { captureView, state } from './state.js';
import { api } from './api.js';
import { t } from './messages.js';
import { escapeHTML, moneyHTML, monthLabel } from './format.js';
import { $ } from './ui.js';

// The month-end walk-through reuses the ordinary editing screens in order.
// It adds a progress line and "Save and continue"; it never stores anything
// of its own and never locks a month.
const steps = [
  ['monthly', 'guideBalances'],
  ['incomes', 'navIncomes'],
  ['expenses', 'navExpenses'],
  ['recurringExpenses', 'navRecurringExpenses'],
  ['closeMonth', 'guideReview'],
];

const isGuideStep = (page) => steps.some(([step]) => step === page);
const nextGuideStep = (page) =>
  steps[steps.findIndex(([step]) => step === page) + 1]?.[0];

function guideNextButton() {
  return state.guide
    ? `<button type="button" class="btn btn-primary" data-action="guideNext">${t('saveAndContinue')}</button>`
    : '';
}

function renderGuide() {
  const guide = $('#monthGuide');
  guide.hidden = !state.guide;
  document.body.classList.toggle('guiding', state.guide);
  const current = steps.findIndex(([page]) => page === state.page);
  guide.innerHTML = state.guide
    ? `<ol>${steps
        .map(
          ([page, label], index) =>
            `<li class="${index < current ? 'is-past' : ''}"><button type="button" data-page="${page}" ${index === current ? 'aria-current="step"' : ''}><span class="guide-number">${index + 1}</span><span class="guide-label">${t(label)}</span></button></li>`,
        )
        .join(
          '',
        )}</ol><button type="button" class="btn btn-small" data-action="guideExit">${t('guideExit')}</button>`
    : '';
}

async function renderCloseMonth() {
  const isCurrentView = captureView();
  const [dashboard, ...flows] = await Promise.all([
    api('/dashboard?month=' + encodeURIComponent(state.month) + '&columns=1'),
    api('/incomes'),
    api('/expenses'),
    api('/recurring-expenses'),
  ]);
  if (!isCurrentView()) return;
  const month = dashboard.month;
  const missing = [
    month.missing_balances.length
      ? t('missingBalances') + ': ' + month.missing_balances.length
      : '',
    month.missing_rates.length
      ? t('missingRates') + ': ' + month.missing_rates.join(', ')
      : '',
  ]
    .filter(Boolean)
    .join(' · ');
  const sections = [
    {
      page: 'monthly',
      label: 'guideBalances',
      saved: month.complete,
      total: month.complete ? month.total_eur_minor : null,
      note: missing,
    },
    ...flows.map((history, index) => {
      const saved = history.find((m) => m.month === state.month);
      return {
        page: steps[index + 1][0],
        label: steps[index + 1][1],
        saved: !!saved,
        total: saved?.total_eur_minor,
        note: '',
      };
    }),
  ];
  const complete = sections.every((section) => section.saved);
  const delta = dashboard.change_minor;
  const direction =
    delta == null || BigInt(delta) === 0n
      ? 'neutral'
      : BigInt(delta) > 0n
        ? 'positive'
        : 'negative';
  $('#pageContent').innerHTML =
    `<section class="card metric family-total guide-summary"><p class="overline">${t('totalNetWorth')} · ${escapeHTML(monthLabel(state.month))}</p><div class="metric-value">${month.complete ? moneyHTML(month.total_eur_minor) : '—'}</div><p class="${direction}">${delta == null ? t('noPrevious') : `${moneyHTML(delta, 'EUR', BigInt(delta) > 0n ? '+' : '')} ${t('comparedLastMonth')}`}</p></section>
    <section class="card panel"><div class="panel-heading"><h2>${t(complete ? 'guideComplete' : 'guideIncomplete')}</h2></div><ul class="guide-review">${sections
      .map(
        (section) =>
          `<li><span class="review-indicator ${section.saved ? 'positive' : 'neutral'}" aria-hidden="true"></span><div class="guide-review-name"><strong>${t(section.label)}</strong><span class="pill ${section.saved ? 'good' : 'bad'}">${t(section.saved ? 'reviewSaved' : 'reviewNeeded')}</span>${section.note ? `<small>${escapeHTML(section.note)}</small>` : ''}</div><strong class="guide-review-total">${section.total == null ? '—' : moneyHTML(section.total)}</strong><button type="button" class="btn btn-small" data-page="${section.page}" aria-label="${t('guideEdit')} — ${t(section.label)}">${t('guideEdit')}</button></li>`,
      )
      .join(
        '',
      )}</ul><p class="caption">${t(complete ? 'monthReviewedHelp' : 'monthReviewHelp')}</p></section>
    <div class="save-bar"><p class="subtle">${t('guideNotLocked')}</p><div class="save-bar-actions"><button type="button" class="btn btn-primary" data-action="guideExit">${t('guideFinish')}</button></div></div>`;
}

export {
  guideNextButton,
  isGuideStep,
  nextGuideStep,
  renderCloseMonth,
  renderGuide,
};
