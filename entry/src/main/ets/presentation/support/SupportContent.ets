import { I18nText } from '../../utils/I18nText';
export type SupportPageKind = 'help' | 'feedback' | 'about';
export interface HelpQuestion { id: string; question: string; answer: string; }
export interface FeedbackDraft { title: string; detail: string; contact: string; version: string; }
export const FEEDBACK_EMAIL: string = 'vonnelu@163.com';
/** 工信部 ICP 备案号与查询页。备案号为法定公示文本，不做多语言。 */
export const ICP_RECORD_TEXT: string = '赣ICP备20000895号-4A';
export const ICP_RECORD_URL: string = 'https://beian.miit.gov.cn/';

export const HELP_QUESTIONS: HelpQuestion[] = [
  { id: 'local', question: I18nText.get($r('app.string.supportct_1')), answer: I18nText.get($r('app.string.supportct_2')) },
  { id: 'books', question: I18nText.get($r('app.string.supportct_3')), answer: I18nText.get($r('app.string.supportct_4')) },
  { id: 'period', question: I18nText.get($r('app.string.supportct_5')), answer: I18nText.get($r('app.string.supportct_6')) },
  { id: 'rates', question: I18nText.get($r('app.string.supportct_7')), answer: I18nText.get($r('app.string.supportct_8')) },
  { id: 'prepaid', question: I18nText.get($r('app.string.supportct_9')), answer: I18nText.get($r('app.string.supportct_10')) },
  { id: 'backup', question: I18nText.get($r('app.string.supportct_11')), answer: I18nText.get($r('app.string.supportct_12')) },
  { id: 'import', question: I18nText.get($r('app.string.supportct_13')), answer: I18nText.get($r('app.string.supportct_14')) },
  { id: 'colors', question: I18nText.get($r('app.string.supportct_15')), answer: I18nText.get($r('app.string.supportct_16')) }
];

export function supportTitle(kind: SupportPageKind): string {
  return kind === 'help' ? I18nText.get($r('app.string.supportct_17')) : kind === 'feedback' ? I18nText.get($r('app.string.supportct_18')) : I18nText.get($r('app.string.supportct_19'));
}
export function searchHelp(query: string): HelpQuestion[] {
  const text = query.trim().toLowerCase();
  return HELP_QUESTIONS.filter((item: HelpQuestion) => !text || (item.question + item.answer).toLowerCase().includes(text));
}
export function feedbackText(draft: FeedbackDraft): string {
  const title = draft.title.trim().replace(/[\r\n]+/g,' ');
  const detail = draft.detail.trim();
  const contact = draft.contact.trim();
  if (!title || !detail) { throw new Error('FEEDBACK_REQUIRED'); }
  if (title.length > 80 || detail.length > 2000 || contact.length > 100) { throw new Error('FEEDBACK_TOO_LONG'); }
  return I18nText.get($r('app.string.supportct_20')) + title + I18nText.get($r('app.string.supportct_21')) + detail +
    (contact ? I18nText.get($r('app.string.supportct_22')) + contact : '') + I18nText.get($r('app.string.supportct_23')) + draft.version;
}
export function feedbackMailUri(draft: FeedbackDraft): string {
  const body = feedbackText(draft);
  const subject = I18nText.get($r('app.string.supportct_24')) + draft.title.trim().replace(/[\r\n]+/g,' ');
  return 'mailto:' + FEEDBACK_EMAIL + '?subject=' + encodeURIComponent(subject) + '&body=' + encodeURIComponent(body);
}
