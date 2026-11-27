import { AccountCalibration, AccountCalibrationCommand, AccountAdjustment, AdjustmentCursor, AdjustmentPage } from '../../domain/model/AccountCalibration';
import { relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { AccountCommand, AccountDraft, AccountOverview, AccountOrderItem, AccountProfile, requireAccountRevision } from '../../domain/model/AccountProfile';
import { RdbSession } from './RdbSession';

export class RdbAccountRepository {
  private readonly session: RdbSession;
  constructor(store: relationalStore.RdbStore) { this.session = RdbSession.forStore(store); }

  async snapshot(): Promise<AccountOverview> {
    return this.session.read(async (db: relationalStore.RdbStore): Promise<AccountOverview> => {
      const accounts: AccountProfile[] = [];
      const rows = await db.querySql("SELECT id,name,kind,currency_id,COALESCE(brand,''),COALESCE(icon_key,'bank_card'),COALESCE(icon_variant,'monochrome'),COALESCE(brand_color,'#5378B8'),include_in_net_assets,revision,archived_at_ms,account_type,issuer_key,card_tail,note,CAST(credit_limit_minor AS TEXT),bill_day,due_day,next_due_date_ms,CAST(next_due_minor AS TEXT) FROM accounts WHERE deleted_at_ms IS NULL ORDER BY sort_order,created_at_ms,id");
      try {
        while (rows.goToNextRow()) {
          accounts.push({ id: rows.getString(0), name: rows.getString(1), kind: rows.getString(2), currencyId: rows.getString(3),
            brand: rows.getString(4), iconKey: rows.getString(5), iconVariant: rows.getString(6), brandColor: rows.getString(7),
            includeInNetAssets: rows.getLong(8) === 1, revision: rows.getLong(9), archived: !rows.isColumnNull(10), balanceMinor: '0',
            accountType: rows.getString(11), issuerKey: rows.getString(12), cardTail: rows.getString(13), note: rows.getString(14),
            creditLimitMinor: rows.getString(15), billDay: rows.getLong(16), dueDay: rows.getLong(17), nextDueDateMs: rows.getLong(18),
            nextDueMinor: rows.getString(19) });
        }
      } finally { rows.close(); }
      // Sum individual integer-text movements with BigInt, never SQLite SUM or floating point.
      const movements = await db.querySql('SELECT account_id,CAST(delta_minor AS TEXT) FROM v_effective_movements');
      const balances: Map<string, bigint> = new Map();
      try { while (movements.goToNextRow()) { const id = movements.getString(0);
        balances.set(id, (balances.get(id) || BigInt(0)) + BigInt(movements.getString(1))); } }
      finally { movements.close(); }
      let assets: bigint = BigInt(0); let liabilities: bigint = BigInt(0);
      for (const account of accounts) {
        const balance = balances.get(account.id) || BigInt(0); account.balanceMinor = balance.toString();
        if (!account.archived && account.includeInNetAssets && account.currencyId === 'CNY') {
          if (balance >= BigInt(0)) { assets += balance; } else { liabilities -= balance; }
        }
      }
      return { accounts: accounts, assetsMinor: assets.toString(), liabilitiesMinor: liabilities.toString(), netMinor: (assets - liabilities).toString() };
    });
  }

  /** Reorder the complete active set. No movements, archived accounts, or balances are updated. */
  async reorder(order: AccountOrderItem[]): Promise<void> {
    if (order.length === 0 || new Set<string>(order.map((item: AccountOrderItem) => item.id)).size !== order.length ||
      order.some((item: AccountOrderItem) => !item.id.trim() || !Number.isSafeInteger(item.revision) ||
        item.revision < 1 || item.revision >= Number.MAX_SAFE_INTEGER)) { throw new Error('INVALID_ACCOUNT_ORDER'); }
    await this.session.write(async (db: relationalStore.RdbStore): Promise<void> => {
      const rows = await db.querySql('SELECT id,revision FROM accounts WHERE deleted_at_ms IS NULL AND archived_at_ms IS NULL');
      const current: Map<string, number> = new Map<string, number>();
      try { while (rows.goToNextRow()) { current.set(rows.getString(0), rows.getLong(1)); } } finally { rows.close(); }
      if (current.size !== order.length || order.some((item: AccountOrderItem) => current.get(item.id) !== item.revision)) {
        throw new Error('ACCOUNT_CHANGED');
      }
      const now = Date.now();
      for (let index = 0; index < order.length; index++) {
        const item = order[index];
        const changed = await db.update({ sort_order: index, updated_at_ms: now, revision: item.revision + 1 },
          new relationalStore.RdbPredicates('accounts').equalTo('id', item.id).equalTo('revision', item.revision)
            .isNull('deleted_at_ms').isNull('archived_at_ms'));
        if (changed !== 1) { throw new Error('ACCOUNT_CHANGED'); }
      }
    });
  }

  async create(command: AccountCommand): Promise<void> {
    const draft = new AccountDraft(command); const value = draft.command;
    await this.session.write(async (db: relationalStore.RdbStore): Promise<void> => {
      const now = Date.now();
      await db.insert('accounts', { id: value.id, name: value.name, kind: value.kind, currency_id: value.opening.currency.id,
        brand: draft.style.brand, icon_key: draft.style.key, icon_variant: draft.style.variant || 'monochrome', brand_color: draft.style.color,
        account_type: value.accountType || 'other_asset', issuer_key: value.issuerKey || '', card_tail: value.cardTail || '', note: value.note || '',
        credit_limit_minor: Number(value.creditLimitMinor || '0'), bill_day: value.billDay || 0, due_day: value.dueDay || 0,
        next_due_date_ms: value.nextDueDateMs || 0, next_due_minor: Number(value.nextDueMinor || '0'),
        include_in_net_assets: value.includeInNetAssets ? 1 : 0, created_at_ms: now, updated_at_ms: now });
      const adjustment = util.generateRandomUUID();
      const minor = value.opening.toSafeMinorNumber();
      await db.insert('balance_adjustments', { id: adjustment, account_id: value.id, kind: 'opening', before_minor: 0,
        after_minor: minor, delta_minor: minor, reason: '设置期初余额', occurred_at_ms: now, created_at_ms: now });
      await db.insert('account_movements', { id: util.generateRandomUUID(), account_id: value.id, currency_id: value.opening.currency.id,
        adjustment_id: adjustment, leg: 'adjustment', delta_minor: minor, occurred_at_ms: now });
      await db.update({ posting_state: 'posted' }, new relationalStore.RdbPredicates('balance_adjustments').equalTo('id', adjustment));
    });
  }

  async calibrate(command: AccountCalibrationCommand): Promise<void> {
    const draft = new AccountCalibration(command); const value = draft.command;
    await this.session.write(async (db: relationalStore.RdbStore): Promise<void> => {
      const account = await db.querySql("SELECT revision FROM accounts WHERE id=? AND currency_id=? AND deleted_at_ms IS NULL AND archived_at_ms IS NULL", [value.accountId, value.before.currency.id]);
      try {
        if (!account.goToFirstRow() || account.getLong(0) !== value.expectedRevision) { throw new Error('ACCOUNT_CHANGED'); }
      } finally { account.close(); }
      let current = BigInt(0);
      const movements = await db.querySql('SELECT CAST(delta_minor AS TEXT) FROM v_effective_movements WHERE account_id=?', [value.accountId]);
      try { while (movements.goToNextRow()) { current += BigInt(movements.getString(0)); } } finally { movements.close(); }
      if (current !== value.before.minor) { throw new Error('BALANCE_CHANGED'); }
      const now = Date.now();
      const changed = await db.update({ revision: value.expectedRevision + 1, updated_at_ms: now },
        new relationalStore.RdbPredicates('accounts').equalTo('id', value.accountId).equalTo('revision', value.expectedRevision)
          .equalTo('currency_id', value.before.currency.id).isNull('archived_at_ms').isNull('deleted_at_ms'));
      if (changed !== 1) { throw new Error('ACCOUNT_CHANGED'); }
      await db.insert('balance_adjustments', { id: value.id, account_id: value.accountId, kind: 'calibration',
        before_minor: value.before.toSafeMinorNumber(), after_minor: value.after.toSafeMinorNumber(), delta_minor: draft.delta.toSafeMinorNumber(),
        reason: value.reason, occurred_at_ms: now, created_at_ms: now });
      await db.insert('account_movements', { id: util.generateRandomUUID(), account_id: value.accountId, currency_id: value.before.currency.id,
        adjustment_id: value.id, leg: 'adjustment', delta_minor: draft.delta.toSafeMinorNumber(), occurred_at_ms: now });
      const published = await db.update({ posting_state: 'posted' }, new relationalStore.RdbPredicates('balance_adjustments').equalTo('id', value.id).equalTo('posting_state', 'draft'));
      if (published !== 1) { throw new Error('ACCOUNT_CHANGED'); }
    });
  }

  async adjustmentHistory(accountId: string, cursor: AdjustmentCursor | undefined = undefined): Promise<AdjustmentPage> {
    if (!accountId.trim() || (cursor !== undefined && (!cursor.id.trim() || !Number.isSafeInteger(cursor.occurredAtMs) || cursor.occurredAtMs < 0))) { throw new Error('INVALID_ADJUSTMENT_QUERY'); }
    return this.session.read(async (db: relationalStore.RdbStore): Promise<AdjustmentPage> => {
      const account = await db.querySql("SELECT id FROM accounts WHERE id=? AND deleted_at_ms IS NULL", [accountId]);
      try { if (!account.goToFirstRow()) { throw new Error('ACCOUNT_UNAVAILABLE'); } } finally { account.close(); }
      const args: relationalStore.ValueType[] = [accountId, accountId];
      let predicate: string = '';
      if (cursor !== undefined) { predicate = ' WHERE (occurred_at_ms<? OR (occurred_at_ms=? AND id<?))'; args.push(cursor.occurredAtMs, cursor.occurredAtMs, cursor.id); }
      const rows = await db.querySql("SELECT * FROM (" +
        "SELECT id,kind,CAST(before_minor AS TEXT),CAST(after_minor AS TEXT),CAST(delta_minor AS TEXT),reason,occurred_at_ms,'' AS raw_amount,NULL AS offset_minutes " +
        "FROM balance_adjustments WHERE account_id=? AND posting_state='posted' UNION ALL " +
        "SELECT id,'balance_snapshot','',CAST(after_minor AS TEXT),'',note,occurred_at_ms,raw_amount,occurred_offset_minutes " +
        "FROM imported_balance_snapshots WHERE account_id=?)" + predicate + ' ORDER BY occurred_at_ms DESC,id DESC LIMIT 21', args);
      const items: AccountAdjustment[] = []; let more: boolean = false;
      try {
        while (rows.goToNextRow()) {
          if (items.length === 20) { more = true; break; }
          items.push({ id: rows.getString(0), kind: rows.getString(1), beforeMinor: rows.getString(2), afterMinor: rows.getString(3), deltaMinor: rows.getString(4), reason: rows.getString(5), occurredAtMs: rows.getLong(6), rawAmount: rows.getString(7), offsetMinutes: rows.isColumnNull(8) ? undefined : rows.getLong(8) });
        }
      } finally { rows.close(); }
      const last = items[items.length - 1];
      return { items: items, next: more ? { occurredAtMs: last.occurredAtMs, id: last.id } : undefined };
    });
  }

  async update(command: AccountCommand, revision: number): Promise<void> {
    const draft = new AccountDraft(command); requireAccountRevision(revision);
    await this.session.write(async (db: relationalStore.RdbStore): Promise<void> => {
      // Opening is immutable after creation. Metadata edits cannot move money or change the account kind/currency.
      const changed = await db.update({ name: draft.command.name, brand: draft.style.brand, icon_key: draft.style.key,
        account_type: draft.command.accountType || 'other_asset', issuer_key: draft.command.issuerKey || '',
        card_tail: draft.command.cardTail || '', note: draft.command.note || '',
        credit_limit_minor: Number(draft.command.creditLimitMinor || '0'), bill_day: draft.command.billDay || 0,
        due_day: draft.command.dueDay || 0, next_due_date_ms: draft.command.nextDueDateMs || 0,
        next_due_minor: Number(draft.command.nextDueMinor || '0'),
        icon_variant: draft.style.variant || 'monochrome', brand_color: draft.style.color, include_in_net_assets: command.includeInNetAssets ? 1 : 0,
        updated_at_ms: Date.now(), revision: revision + 1 }, new relationalStore.RdbPredicates('accounts')
        .equalTo('id', command.id).equalTo('kind', command.kind).equalTo('currency_id', command.opening.currency.id)
        .equalTo('revision', revision).isNull('deleted_at_ms'));
      if (changed !== 1) { throw new Error('ACCOUNT_CHANGED'); }
    });
  }

  async archive(id: string, revision: number, archived: boolean): Promise<void> {
    requireAccountRevision(revision);
    if (id.trim().length === 0) { throw new Error('INVALID_ACCOUNT'); }
    await this.session.write(async (db: relationalStore.RdbStore): Promise<void> => {
      const changed = await db.update({ archived_at_ms: archived ? Date.now() : null, revision: revision + 1,
        updated_at_ms: Date.now() }, new relationalStore.RdbPredicates('accounts').equalTo('id', id)
        .equalTo('revision', revision).isNull('deleted_at_ms'));
      if (changed !== 1) { throw new Error('ACCOUNT_CHANGED'); }
    });
  }
}
