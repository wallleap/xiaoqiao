import { relationalStore } from '@kit.ArkData';
import { TransactionTagBatchOperation, TransactionTagBatchResult, TransactionTagBatchUndo,
  TransactionTagBatchUndoResult, TransactionTagChoice, TransactionTagRevisionExpectation,
  TransactionTagUndoPair } from '../../domain/model/EntryTagging';
import { Diag } from '../Diag';

const MAX_TAGS_PER_TRANSACTION = 20;
const ID_CHUNK = 500;
const PAIR_CHUNK = 200;

function uniqueIds(values: string[]): string[] {
  const seen = new Set<string>();
  const result: string[] = [];
  for (const value of values) {
    if (!seen.has(value)) {
      seen.add(value);
      result.push(value);
    }
  }
  return result;
}

function chunks(values: string[], size: number): string[][] {
  const result: string[][] = [];
  for (let index = 0; index < values.length; index += size) {
    result.push(values.slice(index, index + size));
  }
  return result;
}

function placeholders(count: number): string {
  return Array.from({ length: count }, (_value: number, _index: number) => '?').join(',');
}

function pairKey(transactionId: string, tagId: string): string {
  return transactionId + '\u0001' + tagId;
}

/** Direct transaction tag writes. Callers must already be inside a LedgerWorkspace write transaction. */
export class RdbTransactionTags {
  private static async transactionRevisions(db: relationalStore.RdbStore, bookId: string,
    ids: string[]): Promise<Map<string, number>> {
    const result = new Map<string, number>();
    for (const part of chunks(ids, ID_CHUNK)) {
      const args: relationalStore.ValueType[] = [bookId];
      part.forEach((id: string) => { args.push(id); });
      const rows = await db.querySql('SELECT id,revision FROM transactions WHERE book_id=? AND posting_state=\'posted\' AND ' +
        'deleted_at_ms IS NULL AND id IN (' + placeholders(part.length) + ')', args);
      try {
        while (rows.goToNextRow()) { result.set(rows.getString(0), rows.getLong(1)); }
      } finally { rows.close(); }
    }
    return result;
  }

  private static async validateTags(db: relationalStore.RdbStore, bookId: string, tagIds: string[],
    operation: TransactionTagBatchOperation): Promise<void> {
    let found = 0;
    for (const part of chunks(tagIds, ID_CHUNK)) {
      const args: relationalStore.ValueType[] = [bookId];
      part.forEach((id: string) => { args.push(id); });
      let active = '';
      if (operation === 'add') { active = ' AND deleted_at_ms IS NULL'; }
      const rows = await db.querySql('SELECT id FROM tags WHERE book_id=? AND id IN (' + placeholders(part.length) + ')' + active, args);
      try { while (rows.goToNextRow()) { found++; } } finally { rows.close(); }
    }
    if (found !== tagIds.length) { throw new Error('TAG_UNAVAILABLE'); }
  }

  private static async linkedPairs(db: relationalStore.RdbStore, bookId: string,
    transactionIds: string[]): Promise<Set<string>> {
    const result = new Set<string>();
    for (const part of chunks(transactionIds, ID_CHUNK)) {
      const args: relationalStore.ValueType[] = [bookId];
      part.forEach((id: string) => { args.push(id); });
      const rows = await db.querySql('SELECT transaction_id,tag_id FROM transaction_tags WHERE book_id=? AND transaction_id IN (' +
        placeholders(part.length) + ')', args);
      try {
        while (rows.goToNextRow()) { result.add(pairKey(rows.getString(0), rows.getString(1))); }
      } finally { rows.close(); }
    }
    return result;
  }

  private static async insertPairs(db: relationalStore.RdbStore, bookId: string,
    pairs: TransactionTagUndoPair[], ignoreExisting: boolean = false): Promise<void> {
    for (let offset = 0; offset < pairs.length; offset += PAIR_CHUNK) {
      const part = pairs.slice(offset, offset + PAIR_CHUNK);
      const args: relationalStore.ValueType[] = [];
      const values: string[] = [];
      part.forEach((pair: TransactionTagUndoPair) => {
        values.push('(?,?,?)');
        args.push(pair.transactionId, pair.tagId, bookId);
      });
      await db.executeSql('INSERT ' + (ignoreExisting ? 'OR IGNORE ' : '') +
        'INTO transaction_tags(transaction_id,tag_id,book_id) VALUES' + values.join(','), args);
    }
  }

  private static async deletePairs(db: relationalStore.RdbStore, bookId: string,
    pairs: TransactionTagUndoPair[]): Promise<void> {
    for (let offset = 0; offset < pairs.length; offset += PAIR_CHUNK) {
      const part = pairs.slice(offset, offset + PAIR_CHUNK);
      const args: relationalStore.ValueType[] = [bookId];
      const conditions: string[] = [];
      part.forEach((pair: TransactionTagUndoPair) => {
        conditions.push('(transaction_id=? AND tag_id=?)');
        args.push(pair.transactionId, pair.tagId);
      });
      await db.executeSql('DELETE FROM transaction_tags WHERE book_id=? AND (' + conditions.join(' OR ') + ')', args);
    }
  }

  private static async incrementRevision(db: relationalStore.RdbStore, bookId: string, transactionId: string,
    revision: number, now: number): Promise<void> {
    const changed = await db.update({ revision: revision + 1, updated_at_ms: now },
      new relationalStore.RdbPredicates('transactions').equalTo('id', transactionId).equalTo('book_id', bookId)
        .equalTo('revision', revision).equalTo('posting_state', 'posted').isNull('deleted_at_ms'));
    if (changed !== 1) { throw new Error('TRANSACTION_CHANGED'); }
  }

  /** Replace one transaction's complete tag set. Returns true when the relation set changed. */
  static async replace(db: relationalStore.RdbStore, bookId: string, transactionId: string,
    tagIds: string[], expectedRevision: number): Promise<boolean> {
    try {
      if (transactionId.trim().length === 0 || !Number.isSafeInteger(expectedRevision) || expectedRevision < 1) {
        throw new Error('INVALID_TRANSACTION_ID');
      }
      const values = uniqueIds(tagIds);
      if (values.length > MAX_TAGS_PER_TRANSACTION) { throw new Error('TAG_LIMIT_EXCEEDED'); }
      const rows = await db.querySql('SELECT revision FROM transactions WHERE id=? AND book_id=? AND posting_state=\'posted\' AND deleted_at_ms IS NULL',
        [transactionId, bookId]);
      let revision = 0;
      try {
        if (!rows.goToFirstRow()) { throw new Error('TRANSACTION_NOT_FOUND'); }
        revision = rows.getLong(0);
      } finally { rows.close(); }
      if (revision !== expectedRevision) { throw new Error('TRANSACTION_CHANGED'); }

      const linkedRows = await db.querySql('SELECT tag_id FROM transaction_tags WHERE transaction_id=? AND book_id=?', [transactionId, bookId]);
      const existing = new Set<string>();
      try { while (linkedRows.goToNextRow()) { existing.add(linkedRows.getString(0)); } } finally { linkedRows.close(); }

      if (values.length > 0) {
        let found = 0;
        for (const part of chunks(values, ID_CHUNK)) {
          const args: relationalStore.ValueType[] = [bookId];
          part.forEach((id: string) => { args.push(id); });
          const valid = await db.querySql('SELECT id FROM tags WHERE book_id=? AND id IN (' + placeholders(part.length) + ') AND ' +
            '(deleted_at_ms IS NULL OR EXISTS(SELECT 1 FROM transaction_tags linked WHERE linked.transaction_id=? AND linked.tag_id=tags.id))',
            [...args, transactionId]);
          try { while (valid.goToNextRow()) { found++; } } finally { valid.close(); }
        }
        if (found !== values.length) { throw new Error('TAG_UNAVAILABLE'); }
      }

      const wanted = new Set<string>(values);
      const removals: TransactionTagUndoPair[] = [];
      const additions: TransactionTagUndoPair[] = [];
      existing.forEach((tagId: string) => {
        if (!wanted.has(tagId)) { removals.push({ transactionId: transactionId, tagId: tagId, restore: 'delete' }); }
      });
      wanted.forEach((tagId: string) => {
        if (!existing.has(tagId)) { additions.push({ transactionId: transactionId, tagId: tagId, restore: 'insert' }); }
      });
      if (removals.length === 0 && additions.length === 0) { return false; }
      await RdbTransactionTags.deletePairs(db, bookId, removals);
      await RdbTransactionTags.insertPairs(db, bookId, additions);
      await RdbTransactionTags.incrementRevision(db, bookId, transactionId, revision, Date.now());
      return true;
    } catch (error) {
      Diag.error('RdbTransactionTags.replace', error);
      throw error as Error;
    }
  }

  /** Apply an idempotent batch add/remove in the caller's current write transaction. */
  static async applyBatch(db: relationalStore.RdbStore, bookId: string, targetIds: string[], tagIds: string[],
    operation: TransactionTagBatchOperation): Promise<TransactionTagBatchResult> {
    try {
      if (operation !== 'add' && operation !== 'remove') { throw new Error('INVALID_TAG_BATCH'); }
      const targets = uniqueIds(targetIds);
      const tags = uniqueIds(tagIds);
      if (targets.length === 0 || tags.length === 0 || targets.some((id: string) => id.trim().length === 0) ||
        tags.some((id: string) => id.trim().length === 0)) { throw new Error('INVALID_TAG_BATCH'); }
      if (tags.length > MAX_TAGS_PER_TRANSACTION) { throw new Error('TAG_LIMIT_EXCEEDED'); }

      const revisions = await RdbTransactionTags.transactionRevisions(db, bookId, targets);
      if (revisions.size !== targets.length) { throw new Error('TAG_TARGETS_CHANGED'); }
      await RdbTransactionTags.validateTags(db, bookId, tags, operation);
      const linked = await RdbTransactionTags.linkedPairs(db, bookId, targets);
      const counts = new Map<string, number>();
      linked.forEach((key: string) => {
        const transactionId = key.split('\u0001')[0];
        counts.set(transactionId, (counts.get(transactionId) || 0) + 1);
      });

      const writes: TransactionTagUndoPair[] = [];
      const undoPairs: TransactionTagUndoPair[] = [];
      const changedSet = new Set<string>();
      let addedCount = 0;
      let removedCount = 0;
      let alreadyCount = 0;
      let missingCount = 0;
      let capSkippedCount = 0;
      for (const transactionId of targets) {
        let count = counts.get(transactionId) || 0;
        let changed = false;
        for (const tagId of tags) {
          const key = pairKey(transactionId, tagId);
          const exists = linked.has(key);
          if (operation === 'add') {
            if (exists) { alreadyCount++; continue; }
            if (count >= MAX_TAGS_PER_TRANSACTION) { capSkippedCount++; continue; }
            writes.push({ transactionId: transactionId, tagId: tagId, restore: 'insert' });
            undoPairs.push({ transactionId: transactionId, tagId: tagId, restore: 'delete' });
            count++; addedCount++; changed = true;
          } else {
            if (!exists) { missingCount++; continue; }
            writes.push({ transactionId: transactionId, tagId: tagId, restore: 'delete' });
            undoPairs.push({ transactionId: transactionId, tagId: tagId, restore: 'insert' });
            if (count > 0) { count--; }
            removedCount++; changed = true;
          }
        }
        if (changed) { counts.set(transactionId, count); changedSet.add(transactionId); }
      }

      const inserts = writes.filter((pair: TransactionTagUndoPair) => pair.restore === 'insert');
      const deletes = writes.filter((pair: TransactionTagUndoPair) => pair.restore === 'delete');
      await RdbTransactionTags.insertPairs(db, bookId, inserts);
      await RdbTransactionTags.deletePairs(db, bookId, deletes);

      const changedIds = targets.filter((transactionId: string) => changedSet.has(transactionId));
      const now = Date.now();
      const expectations: TransactionTagRevisionExpectation[] = [];
      for (const transactionId of changedIds) {
        const revision = revisions.get(transactionId) || 0;
        await RdbTransactionTags.incrementRevision(db, bookId, transactionId, revision, now);
        expectations.push({ transactionId: transactionId, revision: revision + 1 });
      }
      const result: TransactionTagBatchResult = {
        operation: operation, targetCount: targets.length, changedCount: changedIds.length,
        addedCount: addedCount, removedCount: removedCount, alreadyCount: alreadyCount,
        missingCount: missingCount, capSkippedCount: capSkippedCount
      };
      if (undoPairs.length > 0) {
        result.undo = { bookId: bookId, pairs: undoPairs, revisions: expectations };
      }
      return result;
    } catch (error) {
      Diag.error('RdbTransactionTags.applyBatch', error);
      throw error as Error;
    }
  }

  /** Restore the exact inverse relation pairs whose transactions have not been edited since the batch. */
  static async undoBatch(db: relationalStore.RdbStore, bookId: string,
    undo: TransactionTagBatchUndo): Promise<TransactionTagBatchUndoResult> {
    try {
      if (undo.bookId !== bookId || undo.pairs.length === 0 || undo.revisions.length === 0) { throw new Error('INVALID_TAG_BATCH'); }
      const ids = uniqueIds(undo.revisions.map((item: TransactionTagRevisionExpectation) => item.transactionId));
      const current = await RdbTransactionTags.transactionRevisions(db, bookId, ids);
      const eligible = new Set<string>();
      undo.revisions.forEach((item: TransactionTagRevisionExpectation) => {
        if (current.get(item.transactionId) === item.revision) { eligible.add(item.transactionId); }
      });
      const pairs = undo.pairs.filter((pair: TransactionTagUndoPair) => eligible.has(pair.transactionId));
      const inserts = pairs.filter((pair: TransactionTagUndoPair) => pair.restore === 'insert');
      const deletes = pairs.filter((pair: TransactionTagUndoPair) => pair.restore === 'delete');
      await RdbTransactionTags.insertPairs(db, bookId, inserts, true);
      await RdbTransactionTags.deletePairs(db, bookId, deletes);
      const now = Date.now();
      for (const transactionId of Array.from(eligible)) {
        const revision = current.get(transactionId) || 0;
        await RdbTransactionTags.incrementRevision(db, bookId, transactionId, revision, now);
      }
      return {
        changedCount: eligible.size,
        skippedCount: ids.length - eligible.size,
        insertedCount: inserts.length,
        deletedCount: deletes.length
      };
    } catch (error) {
      Diag.error('RdbTransactionTags.undoBatch', error);
      throw error as Error;
    }
  }

  /** Distinct tags currently linked to a target set, including soft-deleted tags for batch removal. */
  static async tagChoicesForTransactions(db: relationalStore.RdbStore, bookId: string,
    targetIds: string[]): Promise<TransactionTagChoice[]> {
    try {
      const targets = uniqueIds(targetIds).filter((id: string) => id.trim().length > 0);
      if (targets.length === 0) { return []; }
      const values = new Map<string, TransactionTagChoice>();
      for (const part of chunks(targets, ID_CHUNK)) {
        const args: relationalStore.ValueType[] = [bookId];
        part.forEach((id: string) => { args.push(id); });
        const rows = await db.querySql('SELECT DISTINCT t.id,t.name,COALESCE(t.color_token,\'\'),COALESCE(t.group_name,\'\'),' +
          'CASE WHEN t.deleted_at_ms IS NULL THEN 0 ELSE 1 END FROM transaction_tags x ' +
          'JOIN tags t ON t.id=x.tag_id AND t.book_id=x.book_id WHERE x.book_id=? AND x.transaction_id IN (' +
          placeholders(part.length) + ')', args);
        try {
          while (rows.goToNextRow()) {
            const id = rows.getString(0);
            values.set(id, { id: id, name: rows.getString(1), colorKey: rows.getString(2),
              groupName: rows.getString(3), deleted: rows.getLong(4) === 1 });
          }
        } finally { rows.close(); }
      }
      return Array.from(values.values()).sort((a: TransactionTagChoice, b: TransactionTagChoice) => a.name.localeCompare(b.name));
    } catch (error) {
      Diag.error('RdbTransactionTags.tagChoicesForTransactions', error);
      throw error as Error;
    }
  }
}
