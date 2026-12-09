/** 交易标签快捷/批量维护。只描述 transaction_tags 关系，不改变交易财务字段。 */
export type TransactionTagBatchOperation = 'add' | 'remove';

export interface TransactionTagUndoPair {
  transactionId: string;
  tagId: string;
  /** insert 表示撤销时恢复关系；delete 表示撤销时删除本次新增关系。 */
  restore: 'insert' | 'delete';
}

export interface TransactionTagRevisionExpectation {
  transactionId: string;
  /** 批量操作完成后的 revision；撤销时仍匹配才允许恢复该交易。 */
  revision: number;
}

export interface TransactionTagBatchUndo {
  bookId: string;
  pairs: TransactionTagUndoPair[];
  revisions: TransactionTagRevisionExpectation[];
}

export interface TransactionTagBatchResult {
  operation: TransactionTagBatchOperation;
  targetCount: number;
  changedCount: number;
  addedCount: number;
  removedCount: number;
  alreadyCount: number;
  missingCount: number;
  capSkippedCount: number;
  undo?: TransactionTagBatchUndo;
}

export interface TransactionTagBatchUndoResult {
  changedCount: number;
  skippedCount: number;
  insertedCount: number;
  deletedCount: number;
}

/** 批量目标上已经出现的标签；deleted 用于只允许移除、禁止添加。 */
export interface TransactionTagChoice {
  id: string;
  name: string;
  colorKey: string;
  groupName: string;
  deleted: boolean;
}
