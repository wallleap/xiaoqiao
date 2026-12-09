export const TAG_COLORS: string[] = ['brand', 'income', 'warning', 'alert', 'neutral'];

export function isCustomTagColor(value: string): boolean {
  return /^#[0-9a-fA-F]{6}$/.test(value);
}

export interface TagProfile {
  id: string;
  name: string;
  colorKey: string;
  /** 分组名；空串表示未分组。 */
  groupName: string;
  sortOrder: number;
  revision: number;
}

export interface TagCommand {
  id: string;
  name: string;
  colorKey: string;
  /** 分组名；空串表示未分组，最长 20 个字符。编辑时省略则保留原分组，新建时省略为未分组。 */
  groupName?: string;
}

export interface TagRecommendationResult {
  added: number;
  skipped: number;
}

export class ValidatedTag {
  readonly command: TagCommand;

  constructor(command: TagCommand) {
    const name = command.name.trim();
    const groupName = command.groupName?.trim();
    if (command.id.trim().length === 0 || name.length === 0 || name.length > 20 || (groupName !== undefined && groupName.length > 20) ||
      (!TAG_COLORS.includes(command.colorKey) && !isCustomTagColor(command.colorKey))) {
      throw new Error('INVALID_TAG');
    }
    this.command = { id: command.id, name: name, colorKey: isCustomTagColor(command.colorKey) ? command.colorKey.toUpperCase() : command.colorKey,
      groupName: groupName };
  }
}
