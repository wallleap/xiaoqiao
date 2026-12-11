import { MonthlyBudget } from '../../domain/model/MonthlyBudget';
import { currencyUnit } from '../../core/money/Currencies';
import { Money } from '../../core/money/Money';
import { i18n } from '@kit.LocalizationKit';
import { I18nText } from '../../utils/I18nText';

export interface BillCalendarDay {
  date: string;
  day: number;
  inMonth: boolean;
  secondary: string;
  festival: boolean;
}

export function billDateKey(date: Date): string {
  return date.getFullYear().toString() + '-' + (date.getMonth() + 1).toString().padStart(2, '0') + '-' + date.getDate().toString().padStart(2, '0');
}

/** Festival labels only: these rules do not claim statutory leave or adjusted workdays. */
function gregorianFestival(date: Date): string {
  const key = (date.getMonth() + 1).toString() + '-' + date.getDate().toString();
  const labels: Map<string, string> = new Map([
    ['1-1', I18nText.get($r('app.string.calendar_1'))], ['2-14', I18nText.get($r('app.string.calendar_2'))], ['3-8', I18nText.get($r('app.string.calendar_3'))], ['5-1', I18nText.get($r('app.string.calendar_4'))],
    ['5-4', I18nText.get($r('app.string.calendar_5'))], ['6-1', I18nText.get($r('app.string.calendar_6'))], ['9-10', I18nText.get($r('app.string.calendar_7'))], ['10-1', I18nText.get($r('app.string.calendar_8'))], ['12-25', I18nText.get($r('app.string.calendar_9'))]
  ]);
  return labels.get(key) || '';
}

function lunarLabel(date: Date): string[] {
  const solar = gregorianFestival(date);
  try {
    const calendar = i18n.getCalendar('zh-Hans-CN', 'chinese');
    calendar.setTime(date);
    const month = calendar.get('month') + 1;
    const day = calendar.get('date');
    const leap = calendar.get('is_leap_month') === 1;
    if (solar) { return [solar, 'festival']; }
    if (!leap) {
      const festivals: Map<string, string> = new Map([
        ['1-1', I18nText.get($r('app.string.calendar_10'))], ['1-15', I18nText.get($r('app.string.calendar_11'))], ['5-5', I18nText.get($r('app.string.calendar_12'))], ['7-7', I18nText.get($r('app.string.calendar_13'))],
        ['8-15', I18nText.get($r('app.string.calendar_14'))], ['9-9', I18nText.get($r('app.string.calendar_15'))], ['12-8', I18nText.get($r('app.string.calendar_16'))]
      ]);
      const festival = festivals.get(month.toString() + '-' + day.toString());
      if (festival) { return [festival, 'festival']; }
      if (month === 12 && day >= 29) {
        const tomorrow = new Date(date.getFullYear(), date.getMonth(), date.getDate() + 1, 12);
        calendar.setTime(tomorrow);
        if (calendar.get('month') === 0 && calendar.get('date') === 1) { return [I18nText.get($r('app.string.calendar_17')), 'festival']; }
      }
    }
    const months = [I18nText.get($r('app.string.calendar_18')), I18nText.get($r('app.string.calendar_19')), I18nText.get($r('app.string.calendar_20')), I18nText.get($r('app.string.calendar_21')), I18nText.get($r('app.string.calendar_22')), I18nText.get($r('app.string.calendar_23')), I18nText.get($r('app.string.calendar_24')), I18nText.get($r('app.string.calendar_25')), I18nText.get($r('app.string.calendar_26')), I18nText.get($r('app.string.calendar_27')), I18nText.get($r('app.string.calendar_28')), I18nText.get($r('app.string.calendar_29'))];
    if (day === 1) { return [(leap ? I18nText.get($r('app.string.calendar_30')) : '') + (months[month - 1] || ''), 'lunar']; }
    const digits = [I18nText.get($r('app.string.calendar_digit_1')), I18nText.get($r('app.string.calendar_digit_2')), I18nText.get($r('app.string.calendar_digit_3')), I18nText.get($r('app.string.calendar_digit_4')), I18nText.get($r('app.string.calendar_digit_5')), I18nText.get($r('app.string.calendar_digit_6')), I18nText.get($r('app.string.calendar_digit_7')), I18nText.get($r('app.string.calendar_digit_8')), I18nText.get($r('app.string.calendar_digit_9'))];
    const text = day === 10 ? I18nText.get($r('app.string.calendar_34')) : day === 20 ? I18nText.get($r('app.string.calendar_35')) : day === 30 ? I18nText.get($r('app.string.calendar_36')) :
      (day < 10 ? I18nText.get($r('app.string.calendar_37')) : day < 20 ? I18nText.get($r('app.string.calendar_38')) : I18nText.get($r('app.string.calendar_39'))) + (digits[(day - 1) % 10] || '');
    return [text, 'lunar'];
  } catch (_) { return solar ? [solar, 'festival'] : ['', 'lunar']; }
}

/** Monday-first complete weeks, including muted adjoining-month dates. Local noon avoids DST boundaries. */
export function billCalendarDays(monthKey: string, startDay: number = 1): BillCalendarDay[] {
  const parts = monthKey.split('-');
  const year = Number(parts[0]); const month = Number(parts[1]) - 1;
  if (!Number.isInteger(year) || !Number.isInteger(month) || month < 0 || month > 11) { return []; }
  const period = MonthlyBudget.period(monthKey, startDay);
  const first = new Date(period.start + 'T12:00:00');
  const offset = (first.getDay() + 6) % 7;
  const days = Math.round((Date.parse(period.endExclusive + 'T12:00:00Z') - Date.parse(period.start + 'T12:00:00Z')) / 86400000);
  const count = Math.max(35, Math.ceil((offset + days) / 7) * 7);
  const result: BillCalendarDay[] = [];
  for (let index = 0; index < count; index++) {
    const date = new Date(first.getFullYear(), first.getMonth(), first.getDate() + index - offset, 12);
    const inMonth = billDateKey(date) >= period.start && billDateKey(date) < period.endExclusive;
    const label = inMonth ? lunarLabel(date) : ['', ''];
    result.push({ date: billDateKey(date), day: date.getDate(), inMonth: inMonth, secondary: label[0], festival: label[1] === 'festival' });
  }
  return result;
}

/** Moves a monthly budget key by whole months; handles year rollover and invalid input. */
export function shiftBillMonthKey(monthKey: string, offset: number): string {
  const parts = monthKey.split('-');
  const year = Number(parts[0]); const month = Number(parts[1]);
  if (!Number.isInteger(year) || !Number.isInteger(month) || month < 1 || month > 12 || !Number.isInteger(offset)) { return monthKey; }
  const date = new Date(year, month - 1 + offset, 1);
  return date.getFullYear().toString() + '-' + (date.getMonth() + 1).toString().padStart(2, '0');
}

/** Release decision for the horizontal calendar drag: commit a month flip or bounce back. */
export function billMonthShiftOutcome(offsetX: number, velocityX: number, width: number): number {
  if (width <= 0) { return 0; }
  const threshold = Math.min(28, width * 0.15);
  if (offsetX <= -threshold || velocityX <= -400) { return 1; }
  if (offsetX >= threshold || velocityX >= 400) { return -1; }
  return 0;
}

export function trimBillDecimal(minor: string, code: string = 'CNY'): string {
  const negative = minor.startsWith('-');
  const absolute = negative ? -BigInt(minor) : BigInt(minor);
  const decimal = Money.fromMinor(absolute, currencyUnit(code)).toDecimalString();
  return (negative ? '−' : '') + (decimal.includes('.') ? decimal.replace(/0+$/, '').replace(/\.$/, '') : decimal);
}

/** Truncates compact labels only; exact minor-unit totals remain available below the calendar. */
export function compactBillAmount(minor: string, digits: number = 2, code: string = 'CNY'): string {
  const value = BigInt(minor); const absolute = value < BigInt(0) ? -value : value;
  const unit = BigInt(10) ** BigInt(currencyUnit(code).scale);
  if (absolute < unit * BigInt(1000)) { return trimBillDecimal(minor, code); }
  const english = I18nText.isEnglish();
  const smallDivisor = english ? BigInt(1000) : BigInt(10000);
  const bigDivisor = english ? BigInt(1000000) : BigInt(100000000);
  const divisor = absolute >= unit * bigDivisor ? unit * bigDivisor : unit * smallDivisor;
  const scale = BigInt(10) ** BigInt(digits);
  const scaled = absolute * scale / divisor;
  const whole = (scaled / scale).toString();
  const fraction = digits > 0 ? (scaled % scale).toString().padStart(digits, '0').replace(/0+$/, '') : '';
  return (value < BigInt(0) ? '−' : '') + whole + (fraction ? '.' + fraction : '') + (divisor === unit * smallDivisor ? I18nText.get($r('app.string.calendar_40')) : I18nText.get($r('app.string.calendar_41')));
}
