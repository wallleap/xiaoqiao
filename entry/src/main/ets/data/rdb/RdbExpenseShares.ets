import { relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { ExpenseShareMemberView, ExpenseShareSettlementView, ShareMemberAllocationInput, ShareRefundAllocationInput,
  ShareSettlementCommand, validateShareMemberAllocations, validateShareRefundAllocations, validateShareSettlement } from '../../domain/model/ExpenseShare';
import { allocateRecoveryBookParts } from '../../domain/model/RecoveryAllocation';
import { SeedNames } from '../../utils/SeedNames';
import { Diag } from '../Diag';

/** 分摊成员与结算的表内读写；调用方持有 RdbSession 写事务。 */
export class RdbExpenseShares {
  /** 写事务末尾的跨行封口：退款成员映射须完整、已过账分摊集合须仍与父支出吻合。 */
  static async seal(db: relationalStore.RdbStore): Promise<void> {
    try {
      await db.executeSql('INSERT INTO expense_share_check(id) VALUES(1)');
    } catch (error) {
      Diag.error('RdbExpenseShares.seal', error);
      throw error as Error;
    }
  }

  /** 清空分摊成员及其矩阵分配；有结算或退款映射时被触发器拒绝。 */
  static async clearMembers(db: relationalStore.RdbStore, transactionId: string): Promise<void> {
    try {
      await db.executeSql('DELETE FROM expense_share_allocations WHERE member_id IN ' +
        '(SELECT id FROM expense_share_members WHERE transaction_id=?)', [transactionId]);
      await db.delete(new relationalStore.RdbPredicates('expense_share_members').equalTo('transaction_id', transactionId));
    } catch (error) {
      Diag.error('RdbExpenseShares.clearMembers', error);
      throw error as Error;
    }
  }

  /** 仅清空矩阵分配、保留成员：重拆分类行前调用，避免行外键悬空。 */
  static async clearAllocations(db: relationalStore.RdbStore, transactionId: string): Promise<void> {
    try {
      await db.executeSql('DELETE FROM expense_share_allocations WHERE member_id IN ' +
        '(SELECT id FROM expense_share_members WHERE transaction_id=?)', [transactionId]);
    } catch (error) {
      Diag.error('RdbExpenseShares.clearAllocations', error);
      throw error as Error;
    }
  }

  /** 按序插入分摊成员，返回新成员 ID（与入参同序）。 */
  static async insertMembers(db: relationalStore.RdbStore, transactionId: string, bookId: string,
    members: ExpenseMemberInsert[], now: number): Promise<string[]> {
    try {
      const ids: string[] = [];
      for (let index = 0; index < members.length; index++) {
        const id = util.generateRandomUUID();
        ids.push(id);
        await db.insert('expense_share_members', {
          id: id, transaction_id: transactionId, book_id: bookId,
          name: members[index].name, is_self: members[index].isSelf ? 1 : 0,
          share_minor: Number(members[index].shareMinor), book_share_minor: Number(members[index].bookShareMinor),
          sort_order: index, note: '', created_at_ms: now, updated_at_ms: now
        });
      }
      return ids;
    } catch (error) {
      Diag.error('RdbExpenseShares.insertMembers', error);
      throw error as Error;
    }
  }

  /** 插入成员×明细行矩阵单元；lineId 为空串时写 NULL（未拆分类单行）。 */
  static async insertMemberAllocations(db: relationalStore.RdbStore, bookId: string,
    allocations: ShareMemberAllocationInput[], now: number): Promise<void> {
    try {
      const normalized = validateShareMemberAllocations(allocations);
      for (const allocation of normalized) {
        await db.insert('expense_share_allocations', {
          id: util.generateRandomUUID(), member_id: allocation.memberId,
          line_id: allocation.lineId.length > 0 ? allocation.lineId : null, book_id: bookId,
          amount_minor: Number(allocation.amountMinor), book_minor: Number(allocation.bookMinor),
          created_at_ms: now
        });
      }
    } catch (error) {
      Diag.error('RdbExpenseShares.insertMemberAllocations', error);
      throw error as Error;
    }
  }

  /** 读取矩阵推导用的成员状态；excludeRecoveryId 用于编辑回款时排除自身旧映射后的已退金额。 */
  static async loadMatrixMembers(db: relationalStore.RdbStore, transactionId: string,
    excludeRecoveryId: string = ''): Promise<ShareMatrixMember[]> {
    try {
      const rows = await db.querySql("SELECT m.id,CAST(m.share_minor AS TEXT),CAST(m.book_share_minor AS TEXT)," +
        "CAST(COALESCE((SELECT SUM(f.amount_minor) FROM expense_share_refund_allocations f " +
        "JOIN expense_recoveries r ON r.id=f.recovery_id AND r.deleted_at_ms IS NULL AND r.id<>?" +
        " WHERE f.member_id=m.id),0) AS TEXT)," +
        "CAST(COALESCE((SELECT SUM(f.book_minor) FROM expense_share_refund_allocations f " +
        "JOIN expense_recoveries r ON r.id=f.recovery_id AND r.deleted_at_ms IS NULL AND r.id<>?" +
        " WHERE f.member_id=m.id),0) AS TEXT) " +
        'FROM expense_share_members m WHERE m.transaction_id=? ORDER BY m.sort_order,m.id',
        [excludeRecoveryId, excludeRecoveryId, transactionId]);
      const result: ShareMatrixMember[] = [];
      try {
        while (rows.goToNextRow()) {
          result.push({ id: rows.getString(0), shareMinor: BigInt(rows.getString(1)),
            bookShareMinor: BigInt(rows.getString(2)), refundedMinor: BigInt(rows.getString(3)), refundedBookMinor: BigInt(rows.getString(4)) });
        }
      } finally { rows.close(); }
      return result;
    } catch (error) {
      Diag.error('RdbExpenseShares.loadMatrixMembers', error);
      throw error as Error;
    }
  }

  /** 由写入指令构造矩阵推导成员（新建路径，无退款历史）。 */
  static matrixFromInputs(ids: string[], members: ExpenseMemberInsert[]): ShareMatrixMember[] {
    if (ids.length !== members.length) { throw new Error('INVALID_EXPENSE_SHARE'); }
    const result: ShareMatrixMember[] = [];
    for (let index = 0; index < ids.length; index++) {
      result.push({ id: ids[index], shareMinor: BigInt(members[index].shareMinor),
        bookShareMinor: BigInt(members[index].bookShareMinor), refundedMinor: BigInt(0) });
    }
    return result;
  }

  /** 选取矩阵推导用的明细行：行合计（原币/本位币）与成员合计一致时沿用真实行；
   *  不一致（历史明细行与新分摊金额脱节）时回落到单行以成员合计为准，避免抛 INVALID_EXPENSE_SHARE。 */
  static reconcileMatrixLines(lines: ShareMatrixLine[], members: ShareMatrixMember[]): ShareMatrixLine[] {
    let memberAmount = BigInt(0);
    let memberBook = BigInt(0);
    for (const member of members) {
      memberAmount += member.shareMinor;
      memberBook += member.bookShareMinor;
    }
    if (lines.length > 0) {
      let lineAmount = BigInt(0);
      let lineBook = BigInt(0);
      for (const line of lines) {
        lineAmount += line.amountMinor;
        lineBook += line.bookMinor;
      }
      if (lineAmount === memberAmount && lineBook === memberBook) { return lines; }
      Diag.error('RdbExpenseShares.reconcileMatrixLines',
        new Error(`line ${lineAmount}/${lineBook} != member ${memberAmount}/${memberBook}`));
    }
    return [{ id: '', amountMinor: memberAmount, bookMinor: memberBook }];
  }

  /** 未拆分类单行＋成员集合推导矩阵：原币/本位币两列独立按比例取整、余数补偿并钳制容量，行列守恒。 */
  static deriveMemberAllocations(lines: ShareMatrixLine[], members: ShareMatrixMember[]): ShareMemberAllocationInput[] {
    if (lines.length === 0 || members.length === 0) { throw new Error('INVALID_EXPENSE_SHARE'); }
    const amounts = RdbExpenseShares.distributeExact(
      lines.map((line: ShareMatrixLine): bigint => line.amountMinor),
      members.map((member: ShareMatrixMember): bigint => member.shareMinor));
    const books = RdbExpenseShares.distributeExact(
      lines.map((line: ShareMatrixLine): bigint => line.bookMinor),
      members.map((member: ShareMatrixMember): bigint => member.bookShareMinor));
    const result: ShareMemberAllocationInput[] = [];
    for (let lineIndex = 0; lineIndex < lines.length; lineIndex++) {
      for (let memberIndex = 0; memberIndex < members.length; memberIndex++) {
        const amount = amounts[lineIndex][memberIndex];
        const book = books[lineIndex][memberIndex];
        if (amount === BigInt(0) && book === BigInt(0)) { continue; }
        result.push({ memberId: members[memberIndex].id, lineId: lines[lineIndex].id,
          amountMinor: amount.toString(), bookMinor: book.toString() });
      }
    }
    return result;
  }

  /** 回款成员映射缺省预填：按各成员剩余可退（份额−已退）比例取整、余数补偿，合计精确等于回款。 */
  static defaultRefundAllocations(members: ShareMatrixMember[], amount: bigint, bookAmount: bigint):
    ShareRefundAllocationInput[] {
    if (members.length === 0 || amount <= BigInt(0) || bookAmount < BigInt(0)) { throw new Error('INVALID_SHARE_REFUND'); }
    const capacities: bigint[] = members.map((member: ShareMatrixMember): bigint => member.shareMinor - member.refundedMinor);
    const amounts = RdbExpenseShares.distributeLine(amount, capacities, capacities);
    const bookCapacities = members.map((member: ShareMatrixMember): bigint =>
      member.bookShareMinor - (member.refundedBookMinor || BigInt(0)));
    const books = allocateRecoveryBookParts(amounts, capacities, bookCapacities, amount, bookAmount);
    if (books === undefined) { throw new Error('RECOVERY_ALLOCATION_CONFLICT'); }
    const result: ShareRefundAllocationInput[] = [];
    for (let index = 0; index < members.length; index++) {
      if (amounts[index] <= BigInt(0)) { continue; }
      result.push({ memberId: members[index].id, amountMinor: amounts[index].toString(), bookMinor: books[index].toString() });
    }
    return result;
  }

  /** 校验显式回款成员映射：形态合法且原币/本位币两列合计精确等于回款。 */
  static validateExplicitRefunds(inputs: ShareRefundAllocationInput[], amount: bigint, bookAmount: bigint):
    ShareRefundAllocationInput[] {
    const normalized = validateShareRefundAllocations(inputs);
    let sum = BigInt(0);
    let bookSum = BigInt(0);
    for (const input of normalized) {
      sum += BigInt(input.amountMinor);
      bookSum += BigInt(input.bookMinor);
    }
    if (sum !== amount || bookSum !== bookAmount) { throw new Error('SHARE_REFUND_INCOMPLETE'); }
    return normalized;
  }

  /** 记一笔成员结算的完整编排：校验成员/账户/币种与本地日期，缺省本位币按份额比例预填。 */
  static async recordSettlement(db: relationalStore.RdbStore, bookId: string, command: ShareSettlementCommand,
    now: number): Promise<string> {
    try {
      const member = await db.querySql("SELECT m.transaction_id,t.currency_id,t.book_currency_id," +
        "CAST(m.share_minor AS TEXT),CAST(m.book_share_minor AS TEXT) FROM expense_share_members m " +
        "JOIN transactions t ON t.id=m.transaction_id AND t.book_id=m.book_id WHERE m.id=? AND m.book_id=? " +
        "AND t.kind='expense' AND t.posting_state='posted' AND t.deleted_at_ms IS NULL", [command.memberId, bookId]);
      let transactionId: string;
      let currencyId: string;
      let bookCurrencyId: string;
      let share: bigint;
      let bookShare: bigint;
      try {
        if (!member.goToFirstRow()) { throw new Error('SHARE_SETTLEMENT_PARENT_MISMATCH'); }
        transactionId = member.getString(0);
        currencyId = member.getString(1);
        bookCurrencyId = member.getString(2);
        share = BigInt(member.getString(3));
        bookShare = BigInt(member.getString(4));
      } finally { member.close(); }
      const account = await db.querySql('SELECT currency_id FROM accounts WHERE id=? AND deleted_at_ms IS NULL AND archived_at_ms IS NULL',
        [command.accountId]);
      try {
        if (!account.goToFirstRow()) { throw new Error('SHARE_ACCOUNT_UNAVAILABLE'); }
        if (account.getString(0) !== currencyId) { throw new Error('SHARE_SETTLEMENT_CURRENCY_MISMATCH'); }
      } finally { account.close(); }
      let amount: bigint;
      try { amount = BigInt(command.amountMinor); } catch (_) { throw new Error('INVALID_SHARE_SETTLEMENT'); }
      if (amount <= BigInt(0) || !Number.isSafeInteger(command.occurredAtMs) ||
        !/^\d{4}-\d{2}-\d{2}$/.test(command.localDate) || !Number.isInteger(command.offsetMinutes) ||
        Math.abs(command.offsetMinutes) > 840) { throw new Error('INVALID_SHARE_SETTLEMENT'); }
      const local = new Date(command.occurredAtMs + command.offsetMinutes * 60000);
      const actualDate = `${local.getUTCFullYear()}-${String(local.getUTCMonth() + 1).padStart(2, '0')}-${String(local.getUTCDate()).padStart(2, '0')}`;
      if (!Number.isFinite(local.getTime()) || actualDate !== command.localDate) { throw new Error('INVALID_SHARE_SETTLEMENT'); }
      let bookMinor = command.bookMinor;
      if (bookMinor === undefined) {
        if (currencyId !== bookCurrencyId && share <= BigInt(0)) { throw new Error('INVALID_SHARE_SETTLEMENT'); }
        bookMinor = currencyId === bookCurrencyId ? amount.toString()
          : (bookShare * amount / share + (bookShare * amount % share * BigInt(2) >= share ? BigInt(1) : BigInt(0))).toString();
      }
      if (currencyId === bookCurrencyId && BigInt(bookMinor) !== amount) { throw new Error('SHARE_SETTLEMENT_BOOK_MISMATCH'); }
      const input = validateShareSettlement({ memberId: command.memberId, direction: command.direction,
        accountId: command.accountId, amountMinor: command.amountMinor, bookMinor: bookMinor,
        occurredAtMs: command.occurredAtMs, localDate: command.localDate, note: command.note });
      return await RdbExpenseShares.insertSettlement(db, { memberId: input.memberId, transactionId: transactionId,
        bookId: bookId, direction: input.direction, accountId: input.accountId, currencyId: currencyId,
        amountMinor: input.amountMinor, bookMinor: input.bookMinor, occurredAtMs: input.occurredAtMs,
        localDate: input.localDate, note: input.note }, now);
    } catch (error) {
      Diag.error('RdbExpenseShares.recordSettlement', error);
      throw error as Error;
    }
  }

  private static distributeExact(lineTotals: bigint[], memberTotals: bigint[]): bigint[][] {
    const totalMembers = memberTotals.reduce((sum: bigint, value: bigint): bigint => sum + value, BigInt(0));
    const totalLines = lineTotals.reduce((sum: bigint, value: bigint): bigint => sum + value, BigInt(0));
    if (lineTotals.length === 0 || memberTotals.length === 0 || totalMembers !== totalLines) { throw new Error('INVALID_EXPENSE_SHARE'); }
    const remaining: bigint[] = [];
    for (const total of memberTotals) {
      if (total < BigInt(0)) { throw new Error('INVALID_EXPENSE_SHARE'); }
      remaining.push(total);
    }
    const matrix: bigint[][] = [];
    for (let index = 0; index < lineTotals.length; index++) {
      const row: bigint[] = [];
      if (index === lineTotals.length - 1) {
        for (let memberIndex = 0; memberIndex < remaining.length; memberIndex++) {
          if (remaining[memberIndex] < BigInt(0)) { throw new Error('INVALID_EXPENSE_SHARE'); }
          row.push(remaining[memberIndex]);
          remaining[memberIndex] = BigInt(0);
        }
      } else {
        const assigned = RdbExpenseShares.distributeLine(lineTotals[index], remaining, memberTotals);
        for (let memberIndex = 0; memberIndex < remaining.length; memberIndex++) {
          row.push(assigned[memberIndex]);
          remaining[memberIndex] -= assigned[memberIndex];
        }
      }
      matrix.push(row);
    }
    return matrix;
  }

  /** 单行按权重取整分配并钳制容量：余数按小数部分降序补偿，容量不足即失败。 */
  private static distributeLine(total: bigint, capacities: bigint[], weights: bigint[]): bigint[] {
    const totalWeight = weights.reduce((sum: bigint, value: bigint): bigint => sum + value, BigInt(0));
    if (totalWeight <= BigInt(0)) { throw new Error('INVALID_EXPENSE_SHARE'); }
    const floors: bigint[] = [];
    const fracs: bigint[] = [];
    let assigned = BigInt(0);
    for (let index = 0; index < capacities.length; index++) {
      const numerator = total * weights[index];
      const floor = numerator / totalWeight;
      const capped = floor > capacities[index] ? capacities[index] : floor;
      floors.push(capped);
      fracs.push(numerator % totalWeight);
      assigned += capped;
    }
    let shortage = total - assigned;
    const order: number[] = [];
    for (let index = 0; index < capacities.length; index++) { order.push(index); }
    order.sort((a: number, b: number): number => {
      if (fracs[a] > fracs[b]) { return -1; }
      if (fracs[a] < fracs[b]) { return 1; }
      return a - b;
    });
    while (shortage > BigInt(0)) {
      let placed = false;
      for (const index of order) {
        if (shortage === BigInt(0)) { break; }
        if (capacities[index] > floors[index]) { floors[index] += BigInt(1); shortage -= BigInt(1); placed = true; }
      }
      if (!placed) { throw new Error('INVALID_EXPENSE_SHARE'); }
    }
    return floors;
  }

  /** 读取成员及其收款状态；未分摊返回空数组。 */
  static async readMembers(db: relationalStore.RdbStore, transactionId: string): Promise<ExpenseShareMemberView[]> {
    try {
      const rows = await db.querySql("SELECT m.id,m.name,m.is_self,CAST(m.share_minor AS TEXT)," +
        "CAST(m.book_share_minor AS TEXT),CAST(s.refunded_minor AS TEXT),CAST(s.net_received_minor AS TEXT)," +
        "CAST(s.pending_minor AS TEXT),CAST(s.overpaid_minor AS TEXT),m.sort_order " +
        'FROM expense_share_members m JOIN v_share_member_status s ON s.member_id=m.id ' +
        'WHERE m.transaction_id=? ORDER BY m.sort_order,m.id', [transactionId]);
      const result: ExpenseShareMemberView[] = [];
      try {
        while (rows.goToNextRow()) {
          result.push({ id: rows.getString(0), name: rows.getString(1), isSelf: rows.getLong(2) === 1,
            shareMinor: rows.getString(3), bookShareMinor: rows.getString(4), refundedMinor: rows.getString(5),
            netReceivedMinor: rows.getString(6), pendingMinor: rows.getString(7), overpaidMinor: rows.getString(8),
            sortOrder: rows.getLong(9) });
        }
      } finally { rows.close(); }
      return result;
    } catch (error) {
      Diag.error('RdbExpenseShares.readMembers', error);
      throw error as Error;
    }
  }

  /** 记一笔成员结算；金额不可变，修改走撤销＋重录。落库后同步递增父账目 revision，驱动详情页按 id+revision 键重建刷新。 */
  static async insertSettlement(db: relationalStore.RdbStore, settlement: SettlementInsert, now: number): Promise<string> {
    try {
      const parent = await db.querySql('SELECT revision FROM transactions ' +
        'WHERE id=? AND book_id=? AND deleted_at_ms IS NULL', [settlement.transactionId, settlement.bookId]);
      let parentRevision: number;
      try {
        if (!parent.goToFirstRow()) { throw new Error('SHARE_SETTLEMENT_PARENT_MISMATCH'); }
        parentRevision = parent.getLong(0);
      } finally { parent.close(); }
      const id = util.generateRandomUUID();
      await db.insert('expense_share_settlements', {
        id: id, member_id: settlement.memberId, transaction_id: settlement.transactionId,
        book_id: settlement.bookId, direction: settlement.direction, account_id: settlement.accountId,
        currency_id: settlement.currencyId, amount_minor: Number(settlement.amountMinor),
        book_minor: Number(settlement.bookMinor), occurred_at_ms: settlement.occurredAtMs,
        local_date: settlement.localDate, note: settlement.note || '',
        version: 1, created_at_ms: now, updated_at_ms: now
      });
      const bumped = await db.update({ revision: parentRevision + 1, updated_at_ms: now },
        new relationalStore.RdbPredicates('transactions').equalTo('id', settlement.transactionId)
          .equalTo('book_id', settlement.bookId).isNull('deleted_at_ms'));
      if (bumped !== 1) { throw new Error('SHARE_SETTLEMENT_PARENT_MISMATCH'); }
      return id;
    } catch (error) {
      Diag.error('RdbExpenseShares.insertSettlement', error);
      throw error as Error;
    }
  }

  /** 撤销一笔结算：软删除后余额即时回退，可重新记录；version 乐观锁防并发双击，父账目 revision 同步递增以刷新详情页。 */
  static async undoSettlement(db: relationalStore.RdbStore, bookId: string, id: string, version: number, now: number): Promise<void> {
    try {
      const parent = await db.querySql('SELECT s.transaction_id,t.revision FROM expense_share_settlements s ' +
        'JOIN transactions t ON t.id=s.transaction_id AND t.book_id=s.book_id AND t.deleted_at_ms IS NULL ' +
        'WHERE s.id=? AND s.book_id=? AND s.version=? AND s.deleted_at_ms IS NULL', [id, bookId, version]);
      let transactionId: string;
      let parentRevision: number;
      try {
        if (!parent.goToFirstRow()) { throw new Error('SHARE_SETTLEMENT_CHANGED'); }
        transactionId = parent.getString(0);
        parentRevision = parent.getLong(1);
      } finally { parent.close(); }
      const changed = await db.update({ deleted_at_ms: now, updated_at_ms: now, version: version + 1 },
        new relationalStore.RdbPredicates('expense_share_settlements').equalTo('id', id)
          .equalTo('book_id', bookId).equalTo('version', version).isNull('deleted_at_ms'));
      if (changed !== 1) { throw new Error('SHARE_SETTLEMENT_CHANGED'); }
      const bumped = await db.update({ revision: parentRevision + 1, updated_at_ms: now },
        new relationalStore.RdbPredicates('transactions').equalTo('id', transactionId)
          .equalTo('book_id', bookId).isNull('deleted_at_ms'));
      if (bumped !== 1) { throw new Error('SHARE_SETTLEMENT_PARENT_MISMATCH'); }
    } catch (error) {
      Diag.error('RdbExpenseShares.undoSettlement', error);
      throw error as Error;
    }
  }

  /** 读取一笔交易的结算历史（含已撤销）。 */
  static async readSettlements(db: relationalStore.RdbStore, transactionId: string): Promise<ExpenseShareSettlementView[]> {
    try {
      const rows = await db.querySql("SELECT s.id,s.member_id,COALESCE(m.name,''),s.direction,s.account_id," +
        "COALESCE(a.name,''),s.currency_id,CAST(s.amount_minor AS TEXT),CAST(s.book_minor AS TEXT)," +
        "s.occurred_at_ms,s.local_date,s.note,s.deleted_at_ms,s.version " +
        'FROM expense_share_settlements s JOIN expense_share_members m ON m.id=s.member_id ' +
        'LEFT JOIN accounts a ON a.id=s.account_id WHERE s.transaction_id=? ' +
        'ORDER BY s.occurred_at_ms DESC,s.created_at_ms DESC', [transactionId]);
      const result: ExpenseShareSettlementView[] = [];
      try {
        while (rows.goToNextRow()) {
          result.push({ id: rows.getString(0), memberId: rows.getString(1), memberName: rows.getString(2),
            direction: rows.getString(3), accountId: rows.getString(4),
            accountName: SeedNames.account(rows.getString(5)), currencyId: rows.getString(6),
            amountMinor: rows.getString(7), bookMinor: rows.getString(8), occurredAtMs: rows.getLong(9),
            localDate: rows.getString(10), note: rows.getString(11), deleted: !rows.isColumnNull(12),
            version: rows.getLong(13) });
        }
      } finally { rows.close(); }
      return result;
    } catch (error) {
      Diag.error('RdbExpenseShares.readSettlements', error);
      throw error as Error;
    }
  }

  /** 插入退款在成员间的映射；整套替换前先调 deleteRefundAllocations。 */
  static async insertRefundAllocations(db: relationalStore.RdbStore, recoveryId: string, bookId: string,
    allocations: RefundAllocationInsert[], now: number): Promise<void> {
    try {
      for (const allocation of allocations) {
        await db.insert('expense_share_refund_allocations', {
          id: util.generateRandomUUID(), recovery_id: recoveryId, member_id: allocation.memberId,
          book_id: bookId, amount_minor: Number(allocation.amountMinor), book_minor: Number(allocation.bookMinor),
          created_at_ms: now
        });
      }
    } catch (error) {
      Diag.error('RdbExpenseShares.insertRefundAllocations', error);
      throw error as Error;
    }
  }

  static async deleteRefundAllocations(db: relationalStore.RdbStore, recoveryId: string): Promise<void> {
    try {
      await db.delete(new relationalStore.RdbPredicates('expense_share_refund_allocations').equalTo('recovery_id', recoveryId));
    } catch (error) {
      Diag.error('RdbExpenseShares.deleteRefundAllocations', error);
      throw error as Error;
    }
  }

  /** 读取一笔回款已保存的成员映射（memberId → 金额文本）。 */
  static async loadRefundAllocations(db: relationalStore.RdbStore, recoveryId: string): Promise<Map<string, string>> {
    try {
      const rows = await db.querySql('SELECT member_id,CAST(amount_minor AS TEXT) ' +
        'FROM expense_share_refund_allocations WHERE recovery_id=?', [recoveryId]);
      const result: Map<string, string> = new Map();
      try {
        while (rows.goToNextRow()) { result.set(rows.getString(0), rows.getString(1)); }
      } finally { rows.close(); }
      return result;
    } catch (error) {
      Diag.error('RdbExpenseShares.loadRefundAllocations', error);
      throw error as Error;
    }
  }
}

/** 成员写入行（insertMembers 入参）。 */
export interface ExpenseMemberInsert {
  name: string;
  isSelf: boolean;
  shareMinor: string;
  bookShareMinor: string;
}

/** 矩阵推导的明细行输入：未拆分类支出传单行且 id 为空串。 */
export interface ShareMatrixLine {
  id: string;
  amountMinor: bigint;
  bookMinor: bigint;
}

/** 矩阵推导用的成员状态：refundedMinor 仅用于回款成员映射的缺省预填。 */
export interface ShareMatrixMember {
  id: string;
  shareMinor: bigint;
  bookShareMinor: bigint;
  refundedMinor: bigint;
  refundedBookMinor?: bigint;
}

/** 结算写入行（insertSettlement 入参）。 */
export interface SettlementInsert {
  memberId: string;
  transactionId: string;
  bookId: string;
  direction: string;
  accountId: string;
  currencyId: string;
  amountMinor: string;
  bookMinor: string;
  occurredAtMs: number;
  localDate: string;
  note?: string;
}

/** 退款成员映射写入行（insertRefundAllocations 入参）。 */
export interface RefundAllocationInsert {
  memberId: string;
  amountMinor: string;
  bookMinor: string;
}
