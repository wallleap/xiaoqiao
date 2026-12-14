/**
 * Process-wide revision for committed ledger writes.
 *
 * The data layer stays free of ArkUI state. UI owners subscribe here and reload
 * their own snapshots after any write commits, so a page never has to remember
 * to refresh every other page that may be showing the same rows.
 */
export class LedgerDataChange {
  private static revisionValue: number = 0;
  private static readonly listeners: Set<() => void> = new Set<() => void>();

  static revision(): number {
    return LedgerDataChange.revisionValue;
  }

  static publish(): void {
    try {
      LedgerDataChange.revisionValue++;
      for (const listener of Array.from(LedgerDataChange.listeners)) {
        try {
          listener();
        } catch (_) {
          // A UI listener must never turn a successful commit into a write failure.
        }
      }
    } catch (_) {
      // Revision publication is best-effort and must never affect the committed write.
    }
  }

  static subscribe(listener: () => void): void {
    LedgerDataChange.listeners.add(listener);
  }

  static unsubscribe(listener: () => void): void {
    LedgerDataChange.listeners.delete(listener);
  }
}
