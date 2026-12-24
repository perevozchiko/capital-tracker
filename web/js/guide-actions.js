import { state } from './state.js';
import { hasUnsavedChanges } from './ui.js';
import { navigate } from './router.js';
import { nextGuideStep } from './guide.js';

async function startGuide() {
  state.guide = true;
  if (!(await navigate('monthly'))) state.guide = false;
}

// Income and expense sections count as reviewed once saved, even when empty.
// Balances are only written when something was entered.
function sectionNeedsSaving() {
  if (hasUnsavedChanges()) return true;
  const history = {
    incomes: state.incomeHistory,
    expenses: state.expenseHistory,
    recurringExpenses: state.recurringExpenseHistory,
  }[state.page];
  return !!history && !history.some((month) => month.month === state.month);
}

async function guideNext(button) {
  const next = nextGuideStep(state.page);
  if (!next) return;
  button.disabled = true;
  try {
    if (sectionNeedsSaving() && !(await state.saver())) return;
    await navigate(next);
  } finally {
    if (button.isConnected) button.disabled = false;
  }
}

async function exitGuide() {
  await navigate('dashboard');
}

export { startGuide, guideNext, exitGuide };
