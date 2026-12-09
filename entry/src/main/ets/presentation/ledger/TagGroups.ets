export interface GroupableTag {
  id: string;
  name: string;
  groupName: string;
}

export interface TagGroup<T> {
  name: string;
  tags: T[];
}

/** Preserve the input order within each group, and the first occurrence of each named group. */
export function groupTags<T extends GroupableTag>(tags: T[], search: string = ''): TagGroup<T>[] {
  const named = new Map<string, TagGroup<T>>();
  const ungrouped: TagGroup<T> = { name: '', tags: [] };
  const keyword = search.trim().toLowerCase();
  for (const tag of tags) {
    let group = ungrouped;
    if (tag.groupName.length > 0) {
      const existing = named.get(tag.groupName);
      if (existing === undefined) {
        group = { name: tag.groupName, tags: [] };
        named.set(tag.groupName, group);
      } else {
        group = existing;
      }
    }
    if (!keyword || tag.name.toLowerCase().includes(keyword) || group.name.toLowerCase().includes(keyword)) {
      group.tags.push(tag);
    }
  }
  const groups = Array.from(named.values()).filter((group: TagGroup<T>) => group.tags.length > 0);
  if (ungrouped.tags.length > 0) { groups.push(ungrouped); }
  return groups;
}
