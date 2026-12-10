/** Pure state model for dynamic batch selection. Query resolvers supply the current filter IDs. */
export class TagBatchSelection {
  allFilter: boolean = false;
  included: Set<string> = new Set<string>();
  excluded: Set<string> = new Set<string>();

  reset(initialId: string = ''): void {
    this.allFilter = false;
    this.included.clear();
    this.excluded.clear();
    if (initialId.trim().length > 0) { this.included.add(initialId); }
  }

  selectAll(): void {
    this.allFilter = true;
    this.excluded.clear();
  }

  clearSelection(): void {
    this.allFilter = false;
    this.included.clear();
    this.excluded.clear();
  }

  toggleAll(): void {
    if (this.allFilter) { this.clearSelection(); }
    else { this.selectAll(); }
  }

  isSelected(id: string, inCurrentFilter: boolean): boolean {
    if (this.excluded.has(id)) { return false; }
    return this.included.has(id) || (this.allFilter && inCurrentFilter);
  }

  toggle(id: string, inCurrentFilter: boolean = true): void {
    if (id.trim().length === 0) { return; }
    if (this.isSelected(id, inCurrentFilter)) {
      this.included.delete(id);
      if (this.allFilter && inCurrentFilter) { this.excluded.add(id); }
      return;
    }
    if (this.allFilter && inCurrentFilter) { this.excluded.delete(id); return; }
    this.included.add(id);
  }

  /** Union of current filter IDs and manual inclusions, minus explicit exceptions. */
  resolve(filterIds: string[]): string[] {
    const result: string[] = [];
    const seen = new Set<string>();
    const add = (id: string): void => {
      if (id.trim().length === 0 || seen.has(id) || this.excluded.has(id)) { return; }
      seen.add(id);
      result.push(id);
    };
    if (this.allFilter) { filterIds.forEach(add); }
    this.included.forEach(add);
    return result;
  }
}
