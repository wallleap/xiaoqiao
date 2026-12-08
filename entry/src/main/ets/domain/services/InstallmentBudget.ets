/** 分期预算口径的整数拆分：原消费剩余部分与按计划期次递延的部分合计保持不变。 */

export interface InstallmentBudgetPeriodInput {
  periodId: string;
  dueLocalDate: string;
  principalMinor: string;
}

export interface InstallmentBudgetPeriodAmount {
  periodId: string;
  dueLocalDate: string;
  amountMinor: string;
}

export interface InstallmentBudgetSplit {
  /** 仍留在原始消费发生周期的预算金额。 */
  originalMinor: string;
  /** 移到分期期次中的预算金额合计。 */
  deferredMinor: string;
  periods: InstallmentBudgetPeriodAmount[];
}

function minorValue(text: string, positive: boolean): bigint {
  if (!/^\d+$/.test(text)) { throw new Error('INVALID_INSTALLMENT_BUDGET'); }
  const value = BigInt(text);
  if (value < BigInt(0) || (positive && value <= BigInt(0))) { throw new Error('INVALID_INSTALLMENT_BUDGET'); }
  return value;
}

/**
 * 按原始预算金额的比例拆分分期本金，再把递延总额按期次本金分配。
 * 期次尾差按项目既有固定顺序补到最前期次，全部整数金额守恒。
 */
export function splitInstallmentBudget(sourceBudgetMinor: string, sourcePaidMinor: string,
  installmentPrincipalMinor: string, periods: InstallmentBudgetPeriodInput[]): InstallmentBudgetSplit {
  const budget = minorValue(sourceBudgetMinor, false);
  const paid = minorValue(sourcePaidMinor, true);
  const principal = minorValue(installmentPrincipalMinor, true);
  if (principal > paid) { throw new Error('INVALID_INSTALLMENT_BUDGET'); }
  if (periods.length === 0) { throw new Error('INVALID_INSTALLMENT_BUDGET'); }
  const principals: bigint[] = periods.map((period: InstallmentBudgetPeriodInput): bigint => minorValue(period.principalMinor, true));
  const scheduledPrincipal = principals.reduce((sum: bigint, value: bigint): bigint => sum + value, BigInt(0));
  if (scheduledPrincipal <= BigInt(0)) { throw new Error('INVALID_INSTALLMENT_BUDGET'); }

  const deferred = budget * principal / paid;
  const amounts: bigint[] = principals.map((value: bigint): bigint => value * deferred / scheduledPrincipal);
  const allocated = amounts.reduce((sum: bigint, value: bigint): bigint => sum + value, BigInt(0));
  let remainder = deferred - allocated;
  for (let index = 0; index < amounts.length && remainder > BigInt(0); index++) {
    amounts[index] += BigInt(1);
    remainder -= BigInt(1);
  }
  const rows: InstallmentBudgetPeriodAmount[] = [];
  for (let index = 0; index < periods.length; index++) {
    rows.push({ periodId: periods[index].periodId, dueLocalDate: periods[index].dueLocalDate,
      amountMinor: amounts[index].toString() });
  }
  return { originalMinor: (budget - deferred).toString(), deferredMinor: deferred.toString(), periods: rows };
}
