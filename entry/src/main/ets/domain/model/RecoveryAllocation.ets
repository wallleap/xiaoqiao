export interface RecoveryAllocationRange {
  minimum: bigint;
  maximum: bigint;
}

/** 已退完整行原币时一并冲完其本位币。零原币的行不能承接本次退款。 */
export function recoveryAllocationRange(parts: bigint[], original: bigint[],
  book: bigint[]): RecoveryAllocationRange {
  const zero = BigInt(0);
  let minimum = zero;
  let maximum = zero;
  for (let i = 0; i < parts.length; i++) {
    if (parts[i] <= zero || book[i] <= zero) { continue; }
    maximum += book[i];
    if (parts[i] === original[i]) { minimum += book[i]; }
  }
  return { minimum: minimum, maximum: maximum };
}

/** 按原币份额分配本位币，在逐项余额约束内补齐合计。 */
export function allocateRecoveryBookParts(parts: bigint[], original: bigint[], book: bigint[],
  amount: bigint, target: bigint): bigint[] | undefined {
  const range = recoveryAllocationRange(parts, original, book);
  if (target < range.minimum || target > range.maximum) { return undefined; }
  const zero = BigInt(0);
  const result: bigint[] = [];
  const floors: bigint[] = [];
  let allocated = zero;
  for (let i = 0; i < parts.length; i++) {
    const capacity = parts[i] > zero && book[i] > zero ? book[i] : zero;
    const floor = parts[i] === original[i] ? capacity : zero;
    const proportional = target * parts[i] / amount;
    const part = proportional < floor ? floor : proportional > capacity ? capacity : proportional;
    result.push(part);
    floors.push(floor);
    allocated += part;
  }
  for (let i = parts.length - 1; i >= 0 && allocated !== target; i--) {
    if (parts[i] <= zero) { continue; }
    if (allocated < target) {
      const short = target - allocated;
      const room = book[i] - result[i];
      if (room <= zero) { continue; }
      const extra = room < short ? room : short;
      result[i] += extra;
      allocated += extra;
    } else {
      const excess = allocated - target;
      const room = result[i] - floors[i];
      const removed = room < excess ? room : excess;
      result[i] -= removed;
      allocated -= removed;
    }
  }
  return allocated === target ? result : undefined;
}
