const {
  test,
  expect,
  open,
  nav,
  createAccount,
  saveBalances,
  setMonth,
} = require('./helpers.cjs');

const showAmounts = (page) =>
  page.getByRole('button', { name: 'Show amounts', exact: true }).click();
const month = async (page, app, name) =>
  (await page.request.get(`${app}/api/months/${name}`)).json();

async function twoAccounts(page, app) {
  await open(page, app);
  await nav(page, 'Accounts');
  await createAccount(page, 'Main bank');
  await createAccount(page, 'Broker', 'USD');
  await nav(page, 'Monthly balances');
  await saveBalances(page, '2025-01', { 1: '1000', 2: '110' }, { USD: '1.1' });
  await setMonth(page, '2025-02');
}

test('keyboard entry moves down the column, repeats last month and totals live', async ({
  page,
  app,
}) => {
  await twoAccounts(page, app);
  const first = page.locator('[data-balance="1"]');
  const second = page.locator('[data-balance="2"]');
  const rate = page.locator('[data-rate="USD"]');
  // While amounts are hidden, only the field in use shows its digits.
  await expect(first).toHaveAttribute('type', 'password');
  await first.focus();
  await expect(first).toHaveAttribute('type', 'text');
  await expect(second).toHaveAttribute('type', 'password');
  await page.keyboard.type('1200+350');
  await page.keyboard.press('Enter');
  await expect(second).toBeFocused();
  await expect(first).toHaveValue('1550.00');
  await expect(first).toHaveAttribute('type', 'password');
  await expect(page.locator('#draftCount')).toHaveText('1 / 2');
  await page.keyboard.press('=');
  await expect(second).toHaveValue('110.00');
  await page.keyboard.press('ArrowUp');
  await expect(first).toBeFocused();
  await page.keyboard.press('ArrowDown');
  await page.keyboard.press('Enter');
  await expect(rate).toBeFocused();
  await expect(page.locator('#draftTotal')).toHaveText('—');
  await rate.fill('1.1');
  await expect(page.locator('#draftTotal')).toHaveText('€1 650.00');
  await expect(page.locator('#draftTotalLabel')).toContainText('not saved');
  // The draft never reaches the status block or the server by itself.
  await expect(page.locator('.status-block')).toContainText('Incomplete');
  expect((await month(page, app, '2025-02')).balances).toEqual([]);
  await page.keyboard.press('Enter');
  await expect(page.locator('[data-action="saveMonth"]')).toBeFocused();
  await page.keyboard.press('Enter');
  await expect(page.locator('.status-block')).toContainText('€1 650.00');
});

test('filling from last month touches only empty fields and is not saved', async ({
  page,
  app,
}) => {
  await twoAccounts(page, app);
  await page.locator('[data-balance="1"]').fill('5');
  const fill = page.locator('[data-action="fillPrevious"]');
  await fill.click();
  await expect(page.locator('[data-balance="1"]')).toHaveValue('5');
  await expect(page.locator('[data-balance="2"]')).toHaveValue('110.00');
  await expect(fill).toBeDisabled();
  expect((await month(page, app, '2025-02')).balances).toEqual([]);
});

test('saving stops at the first invalid balance, even in a collapsed group', async ({
  page,
  app,
}) => {
  await twoAccounts(page, app);
  await page.locator('[data-balance="1"]').fill('oops');
  await page.getByRole('button', { name: 'Collapse all', exact: true }).click();
  await page.locator('[data-action="saveMonth"]').click();
  await expect(page.locator('[data-balance="1"]')).toBeFocused();
  await expect(page.locator('#toast')).toContainText('1200+350');
});

test('leaving can save first, and stays when saving is impossible', async ({
  page,
  app,
}) => {
  await twoAccounts(page, app);
  await page.locator('[data-balance="1"]').fill('oops');
  await nav(page, 'Income');
  await page.locator('#confirmSave').click();
  await expect(page.locator('[data-balance="1"]')).toBeFocused();
  await expect(page.locator('[data-balance="1"]')).toHaveValue('oops');
  await page.locator('[data-balance="1"]').fill('42');
  await nav(page, 'Income');
  await page.locator('#confirmSave').click();
  await expect(page.locator('#incomeForm')).toBeVisible();
  expect((await month(page, app, '2025-02')).balances).toEqual([
    { account_id: 1, amount_minor: '4200' },
  ]);
});

for (const [screen, form, id, endpoint, save] of [
  ['Income', 'addIncomeForm', 'income', 'incomes', 'Save income'],
  ['Major expenses', 'addExpenseForm', 'expense', 'expenses', 'Save expense'],
  [
    'Recurring expenses',
    'addRecurringExpenseForm',
    'recurringExpense',
    'recurring-expenses',
    'Save recurring expense',
  ],
]) {
  test(`${screen}: an entry that was typed but not added is never lost`, async ({
    page,
    app,
  }) => {
    await open(page, app);
    await nav(page, screen);
    await setMonth(page, '2025-02');
    const name = page.locator(`#${form} [name="name"]`);
    const amount = page.locator(`#${form} [name="amount"]`);
    await name.fill('Typed only');
    await nav(page, 'Accounts');
    await page.locator('#confirmCancel').click();
    await expect(name).toHaveValue('Typed only');
    // Half an entry cannot be saved; the missing field is focused.
    const button = page.getByRole('button', { name: save, exact: true });
    await button.click();
    await expect(amount).toBeFocused();
    await amount.fill('100+20');
    await button.click();
    await expect(page.locator(`#${id}Form .income-list-row`)).toContainText(
      'Typed only',
    );
    await expect(name).toHaveValue('');
    const history = await (
      await page.request.get(`${app}/api/${endpoint}`)
    ).json();
    expect(
      history.find((item) => item.month === '2025-02').entries[0].amount_minor,
    ).toBe('12000');
  });
}

test('income is copied as a draft and amounts are edited in place', async ({
  page,
  app,
}) => {
  await open(page, app);
  await showAmounts(page);
  await nav(page, 'Income');
  await setMonth(page, '2025-01');
  for (const [name, amount] of [
    ['Salary', '1000'],
    ['Bonus', '50'],
  ]) {
    await page.locator('#incomeName').fill(name);
    await page.locator('#incomeAmount').fill(amount);
    await page.getByRole('button', { name: 'Add income', exact: true }).click();
  }
  await page.getByRole('button', { name: 'Save income', exact: true }).click();
  await expect(page.locator('#toast')).toContainText('Income saved.');
  await setMonth(page, '2025-02');
  await page.locator('[data-action="copyIncome"]').click();
  await expect(page.locator('#incomeTotal')).toHaveText('€1 050.00');
  const amounts = page.locator('[data-action="editIncomeAmount"]');
  const input = page.locator('.amount-inline');
  await amounts.first().click();
  await input.fill('1100');
  await page.keyboard.press('Enter');
  // Enter goes on to the next row instead of submitting the month.
  await expect(input).toHaveValue('50.00');
  await expect(page.locator('#incomeTotal')).toHaveText('€1 150.00');
  await input.fill('999');
  await page.keyboard.press('Escape');
  await expect(amounts.nth(1)).toHaveText('€50.00');
  await amounts.nth(1).click();
  await input.fill('-5');
  await input.blur();
  await expect(amounts.nth(1)).toHaveText('€50.00');
  const before = await (await page.request.get(app + '/api/incomes')).json();
  expect(before.map((item) => item.month)).toEqual(['2025-01']);
  await page.getByRole('button', { name: 'Save income', exact: true }).click();
  await expect(page.locator('#toast')).toContainText('Income saved.');
  const after = await (await page.request.get(app + '/api/incomes')).json();
  expect(
    after.find((item) => item.month === '2025-02').entries[0].amount_minor,
  ).toBe('110000');
});

for (const width of [320, 1280]) {
  test(`closing a month walks through every section at ${width}px`, async ({
    page,
    app,
  }) => {
    await page.setViewportSize({ width, height: 800 });
    await twoAccounts(page, app);
    await showAmounts(page);
    await nav(page, 'Dashboard');
    await page.locator('[data-action="startGuide"]').click();
    const guide = page.locator('#monthGuide');
    const current = guide.locator('[aria-current="step"]');
    const next = page.locator('[data-action="guideNext"]');
    await expect(current).toContainText('Balances and rates');
    await page.locator('[data-action="fillPrevious"]').click();
    await page.locator('[data-rate="USD"]').fill('1.1');
    // The page never scrolls sideways and Save stays within reach.
    expect(
      await page.evaluate(
        () => document.documentElement.scrollWidth <= innerWidth,
      ),
    ).toBe(true);
    await expect(next).toBeInViewport();
    await next.click();
    await expect(current).toContainText('Income');
    await page.locator('#incomeName').fill('Salary');
    await page.locator('#incomeAmount').fill('500');
    await next.click();
    await expect(current).toContainText('Major expenses');
    await next.click();
    await expect(current).toContainText('Recurring expenses');
    await next.click();
    await expect(current).toContainText('Review');
    const review = page.locator('.guide-review li');
    await expect(review).toHaveCount(4);
    await expect(review.filter({ hasText: 'Needs saving' })).toHaveCount(0);
    await expect(page.locator('.guide-summary')).toContainText('€1 100.00');
    await expect(review.nth(1)).toContainText('€500.00');
    await page.locator('.save-bar [data-action="guideExit"]').click();
    await expect(guide).toBeHidden();
    await expect(page.locator('.month-review')).toContainText(
      '4 of 4 sections complete',
    );
  });
}
