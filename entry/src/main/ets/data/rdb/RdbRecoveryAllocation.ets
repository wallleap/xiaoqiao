import { relationalStore } from '@kit.ArkData';
import { RecoveryLineAllocationInput } from '../../domain/model/ExpenseLine';
import { ShareRefundAllocationInput } from '../../domain/model/ExpenseShare';
import { Diag } from '../Diag';
import { ShareMatrixMember } from './RdbExpenseShares';

interface RecoveryCell {
  lineId: string;
  memberId: string;
  amount: bigint;
  book: bigint;
}

interface RecoveryMargins {
  id: string;
  createdAt: number;
  lines: RecoveryLineAllocationInput[];
  members: ShareRefundAllocationInput[];
}

interface RecoveryHistory {
  selfId: string;
  cells: RecoveryCell[];
  refunds: RecoveryMargins[];
}

export class RdbRecoveryAllocation {
  /** 校验本次行、成员合计可以落入原支出的同一组分摊单元。 */
  static async prepare(db: relationalStore.RdbStore, bookId: string, transactionId: string, recoveryId: string,
    now: number, lines: RecoveryLineAllocationInput[], members: ShareRefundAllocationInput[] | undefined,
    memberStates: ShareMatrixMember[]): Promise<ShareRefundAllocationInput[]> {
    const histories = await RdbRecoveryAllocation.read(db, 't.book_id=? AND t.id=?', [bookId, transactionId]);
    const history = histories.get(transactionId);
    if (history === undefined) { throw new Error('RECOVERY_ALLOCATION_CONFLICT'); }
    const before = RdbRecoveryAllocation.resolve(history);
    const previous = history.refunds.find((item: RecoveryMargins): boolean => item.id === recoveryId);
    const createdAt = previous?.createdAt ?? now;
    const orderedLines = lines.slice().sort((a: RecoveryLineAllocationInput, b: RecoveryLineAllocationInput): number =>
      a.lineId < b.lineId ? -1 : a.lineId > b.lineId ? 1 : 0);
    const replacement: RecoveryMargins = { id: recoveryId, createdAt: createdAt, lines: orderedLines, members: [] };
    const orderedMembers = members ?? RdbRecoveryAllocation.defaultMembers(history, replacement, memberStates);
    replacement.members = orderedMembers.slice().sort((a: ShareRefundAllocationInput, b: ShareRefundAllocationInput): number =>
      a.memberId < b.memberId ? -1 : a.memberId > b.memberId ? 1 : 0);
    history.refunds = history.refunds.filter((item: RecoveryMargins): boolean => item.id !== recoveryId);
    history.refunds.push(replacement);
    history.refunds.sort(RdbRecoveryAllocation.compare);
    const after = RdbRecoveryAllocation.resolve(history);
    if (!after.has(recoveryId)) { throw new Error('RECOVERY_ALLOCATION_CONFLICT'); }
    for (const id of before.keys()) {
      if (!after.has(id)) { throw new Error('RECOVERY_ALLOCATION_CONFLICT'); }
    }
    return replacement.members;
  }

  private static compare(a: RecoveryMargins, b: RecoveryMargins): number {
    return a.createdAt - b.createdAt || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0);
  }

  /** 默认入口先确定退款分类，再从这些分类仍可退的成员余额中分配。 */
  private static defaultMembers(history: RecoveryHistory, refund: RecoveryMargins,
    states: ShareMatrixMember[]): ShareRefundAllocationInput[] {
    const previous = history.refunds.filter((item: RecoveryMargins): boolean =>
      item.id !== refund.id && RdbRecoveryAllocation.compare(item, refund) < 0);
    const remaining = RdbRecoveryAllocation.copyCells(history);
    RdbRecoveryAllocation.resolve({ selfId: history.selfId, refunds: previous, cells: history.cells }, remaining);
    const zero = BigInt(0);
    refund.members = states.map((state: ShareMatrixMember): ShareRefundAllocationInput => ({
      memberId: state.id, amountMinor: (state.shareMinor - state.refundedMinor).toString(),
      bookMinor: (state.bookShareMinor - (state.refundedBookMinor ?? zero)).toString()
    }));
    const original = RdbRecoveryAllocation.route(refund, remaining, false, false);
    if (original === undefined) { throw new Error('RECOVERY_ALLOCATION_CONFLICT'); }
    const amounts: Map<string, bigint> = new Map();
    for (let i = 0; i < remaining.length; i++) {
      const id = remaining[i].memberId;
      amounts.set(id, (amounts.get(id) ?? zero) + original[i]);
    }
    refund.members = refund.members.filter((member: ShareRefundAllocationInput): boolean =>
      (amounts.get(member.memberId) ?? zero) > zero);
    const book = RdbRecoveryAllocation.route(refund, remaining, true, false);
    if (book === undefined) { throw new Error('RECOVERY_ALLOCATION_CONFLICT'); }
    const books: Map<string, bigint> = new Map();
    for (let i = 0; i < remaining.length; i++) {
      const id = remaining[i].memberId;
      books.set(id, (books.get(id) ?? zero) + book[i]);
    }
    return refund.members.map((member: ShareRefundAllocationInput): ShareRefundAllocationInput => ({
      memberId: member.memberId, amountMinor: (amounts.get(member.memberId) ?? zero).toString(),
      bookMinor: (books.get(member.memberId) ?? zero).toString()
    }));
  }

  static async personalLines(db: relationalStore.RdbStore, bookId: string, start: string,
    end: string): Promise<Map<string, Map<string, bigint>>> {
    const histories = await RdbRecoveryAllocation.read(db, 't.book_id=? AND EXISTS(' +
      'SELECT 1 FROM expense_recoveries r WHERE r.transaction_id=t.id AND r.book_id=t.book_id ' +
      'AND r.deleted_at_ms IS NULL AND r.local_date>=? AND r.local_date<?)', [bookId, start, end]);
    const result: Map<string, Map<string, bigint>> = new Map();
    for (const history of histories.values()) {
      RdbRecoveryAllocation.resolve(history).forEach((lines: Map<string, bigint>, id: string): void => {
        result.set(id, lines);
      });
    }
    return result;
  }

  private static async read(db: relationalStore.RdbStore, scope: string,
    args: string[]): Promise<Map<string, RecoveryHistory>> {
    try {
      const rows = await db.querySql(
        'WITH parents AS (SELECT t.id,t.book_id,m.id AS self_id FROM transactions t ' +
        'JOIN expense_share_members m ON m.transaction_id=t.id AND m.book_id=t.book_id AND m.is_self=1 ' +
        'WHERE ' + scope + ' AND EXISTS(SELECT 1 FROM expense_category_lines l WHERE l.transaction_id=t.id AND l.book_id=t.book_id)), ' +
        'refunds AS (SELECT r.id,r.transaction_id,r.book_id,r.created_at_ms,p.self_id FROM expense_recoveries r ' +
        'JOIN parents p ON p.id=r.transaction_id AND p.book_id=r.book_id WHERE r.deleted_at_ms IS NULL) ' +
        "SELECT p.id AS tx,p.self_id AS self,'' AS refund,0 AS created,0 AS kind,a.line_id AS line,a.member_id AS member," +
        'CAST(a.amount_minor AS TEXT) AS amount,CAST(a.book_minor AS TEXT) AS book FROM parents p ' +
        'JOIN expense_category_lines l ON l.transaction_id=p.id AND l.book_id=p.book_id ' +
        'JOIN expense_share_allocations a ON a.line_id=l.id AND a.book_id=l.book_id ' +
        "UNION ALL SELECT r.transaction_id,r.self_id,r.id,r.created_at_ms,1,a.line_id,''," +
        'CAST(a.amount_minor AS TEXT),CAST(a.book_minor AS TEXT) FROM refunds r ' +
        'JOIN expense_recovery_allocations a ON a.recovery_id=r.id AND a.book_id=r.book_id ' +
        "UNION ALL SELECT r.transaction_id,r.self_id,r.id,r.created_at_ms,2,'',a.member_id," +
        'CAST(a.amount_minor AS TEXT),CAST(a.book_minor AS TEXT) FROM refunds r ' +
        'JOIN expense_share_refund_allocations a ON a.recovery_id=r.id AND a.book_id=r.book_id ' +
        'ORDER BY tx,created,refund,kind,line,member', args);
      const result: Map<string, RecoveryHistory> = new Map();
      try {
        while (rows.goToNextRow()) {
          const transactionId = rows.getString(0);
          let history = result.get(transactionId);
          if (history === undefined) {
            history = { selfId: rows.getString(1), cells: [], refunds: [] };
            result.set(transactionId, history);
          }
          const kind = rows.getLong(4);
          const lineId = rows.getString(5);
          const memberId = rows.getString(6);
          const amount = rows.getString(7);
          const book = rows.getString(8);
          if (kind === 0) {
            history.cells.push({ lineId: lineId, memberId: memberId, amount: BigInt(amount), book: BigInt(book) });
            continue;
          }
          const id = rows.getString(2);
          let refund = history.refunds[history.refunds.length - 1];
          if (refund === undefined || refund.id !== id) {
            refund = { id: id, createdAt: rows.getLong(3), lines: [], members: [] };
            history.refunds.push(refund);
          }
          if (kind === 1) {
            refund.lines.push({ lineId: lineId, amountMinor: amount, bookMinor: book });
          } else {
            refund.members.push({ memberId: memberId, amountMinor: amount, bookMinor: book });
          }
        }
        return result;
      } finally { rows.close(); }
    } catch (error) {
      Diag.error('RdbRecoveryAllocation.read', error);
      throw error as Error;
    }
  }

  private static copyCells(history: RecoveryHistory): RecoveryCell[] {
    return history.cells.map((cell: RecoveryCell): RecoveryCell =>
      ({ lineId: cell.lineId, memberId: cell.memberId, amount: cell.amount, book: cell.book }));
  }

  /** 历史记录只保存了行列合计，按记录创建顺序推导每次占用的原始分摊余额。 */
  private static resolve(history: RecoveryHistory, remaining: RecoveryCell[] = RdbRecoveryAllocation.copyCells(history)):
    Map<string, Map<string, bigint>> {
    const result: Map<string, Map<string, bigint>> = new Map();
    for (const refund of history.refunds) {
      const original = RdbRecoveryAllocation.route(refund, remaining, false);
      const book = RdbRecoveryAllocation.route(refund, remaining, true);
      if (original === undefined || book === undefined) { continue; }
      const personal: Map<string, bigint> = new Map();
      for (let i = 0; i < remaining.length; i++) {
        const cell = remaining[i];
        cell.amount -= original[i];
        cell.book -= book[i];
        if (cell.memberId === history.selfId) { personal.set(cell.lineId, book[i]); }
      }
      result.set(refund.id, personal);
    }
    return result;
  }

  /** 源点→分类→成员→汇点的增广路径，反向边允许撤回先前的选择以满足两边合计。 */
  private static route(refund: RecoveryMargins, cells: RecoveryCell[], useBook: boolean,
    exactMembers: boolean = true): bigint[] | undefined {
    const zero = BigInt(0);
    const membersAt = refund.lines.length + 1;
    const sink = membersAt + refund.members.length;
    const residual: bigint[][] = [];
    for (let i = 0; i <= sink; i++) { residual.push(new Array<bigint>(sink + 1).fill(zero)); }
    const lineIndex: Map<string, number> = new Map();
    const memberIndex: Map<string, number> = new Map();
    let target = zero;
    let memberTotal = zero;
    for (let i = 0; i < refund.lines.length; i++) {
      const row = refund.lines[i];
      const value = BigInt(useBook ? row.bookMinor : row.amountMinor);
      lineIndex.set(row.lineId, i + 1);
      residual[0][i + 1] = value;
      target += value;
    }
    for (let i = 0; i < refund.members.length; i++) {
      const member = refund.members[i];
      const value = BigInt(useBook ? member.bookMinor : member.amountMinor);
      memberIndex.set(member.memberId, membersAt + i);
      residual[membersAt + i][sink] = value;
      memberTotal += value;
    }
    if (target > memberTotal || (exactMembers && target !== memberTotal) ||
      refund.lines.length === 0 || refund.members.length === 0) { return undefined; }
    for (const cell of cells) {
      const line = lineIndex.get(cell.lineId);
      const member = memberIndex.get(cell.memberId);
      if (line !== undefined && member !== undefined) { residual[line][member] = useBook ? cell.book : cell.amount; }
    }

    let assigned = zero;
    while (assigned < target) {
      const parent = new Array<number>(sink + 1).fill(-1);
      parent[0] = 0;
      const queue: number[] = [0];
      for (let i = 0; i < queue.length && parent[sink] < 0; i++) {
        const from = queue[i];
        for (let to = 1; to <= sink; to++) {
          if (parent[to] < 0 && residual[from][to] > zero) {
            parent[to] = from;
            queue.push(to);
          }
        }
      }
      if (parent[sink] < 0) { return undefined; }
      let flow = target - assigned;
      for (let node = sink; node !== 0; node = parent[node]) {
        const capacity = residual[parent[node]][node];
        if (capacity < flow) { flow = capacity; }
      }
      for (let node = sink; node !== 0; node = parent[node]) {
        residual[parent[node]][node] -= flow;
        residual[node][parent[node]] += flow;
      }
      assigned += flow;
    }
    return cells.map((cell: RecoveryCell): bigint => {
      const line = lineIndex.get(cell.lineId);
      const member = memberIndex.get(cell.memberId);
      return line === undefined || member === undefined ? zero : residual[member][line];
    });
  }
}
