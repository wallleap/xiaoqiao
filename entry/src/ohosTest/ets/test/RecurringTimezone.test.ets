import { describe, expect, it } from '@ohos/hypium';
import { recurringDateInZone, recurringPostingTime } from '../../../main/ets/domain/model/RecurringEntry';

export default function recurringTimezoneTest(): void {
  describe('RecurringTimezone', () => {
    it('resolves_the_rule_date_even_when_zones_disagree', 0, () => {
      const instant = Date.parse('2026-12-01T00:01:00Z');
      expect(recurringDateInZone(instant, 'Asia/Shanghai')).assertEqual('2026-12-01');
      expect(recurringDateInZone(instant, 'America/Los_Angeles')).assertEqual('2026-11-30');
    });

    it('posts_at_local_noon_with_the_offset_for_that_date', 0, () => {
      expect(recurringPostingTime('2026-03-07', 'America/Los_Angeles').offsetMinutes).assertEqual(-480);
      const after = recurringPostingTime('2026-03-08', 'America/Los_Angeles');
      expect(after.offsetMinutes).assertEqual(-420);
      expect(after.occurredAtMs).assertEqual(Date.parse('2026-03-08T19:00:00Z'));
      const india = recurringPostingTime('2026-12-01', 'Asia/Kolkata');
      expect(india.offsetMinutes).assertEqual(330);
      expect(india.occurredAtMs).assertEqual(Date.parse('2026-12-01T06:30:00Z'));
    });
  });
}
