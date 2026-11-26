import { I18nText } from './I18nText';
import { BUILTIN_CURRENCIES } from '../core/money/Currencies';

/**
 * 显示时解析内置种子名称：默认分类、消费属性、默认账本以及快照 SQL 生成的固定文案。
 * 匹配基于种子写入的中文原文；用户改名或自建数据不匹配任何条目时原样返回。
 */
export class SeedNames {
  /** 分类名与快照 CASE 产生的转账标题共用同一显示通道。 */
  static category(name: string): string {
    switch (name) {
      case '餐饮': return I18nText.get($r('app.string.seed_cat_food'));
      case '交通': return I18nText.get($r('app.string.seed_cat_transport'));
      case '服饰': return I18nText.get($r('app.string.seed_cat_clothes'));
      case '汽车': return I18nText.get($r('app.string.seed_cat_car'));
      case '娱乐': return I18nText.get($r('app.string.seed_cat_fun'));
      case '个护': return I18nText.get($r('app.string.seed_cat_care'));
      case '生活': return I18nText.get($r('app.string.seed_cat_home'));
      case '学习': return I18nText.get($r('app.string.seed_cat_study'));
      case '医疗健康': return I18nText.get($r('app.string.seed_cat_health'));
      case '人情': return I18nText.get($r('app.string.seed_cat_social'));
      case '公益': return I18nText.get($r('app.string.seed_cat_charity'));
      case '保险': return I18nText.get($r('app.string.seed_cat_insurance'));
      case '其他': return I18nText.get($r('app.string.seed_cat_other'));
      case '早餐': return I18nText.get($r('app.string.seed_cat_breakfast'));
      case '午餐': return I18nText.get($r('app.string.seed_cat_lunch'));
      case '晚餐': return I18nText.get($r('app.string.seed_cat_dinner'));
      case '夜宵': return I18nText.get($r('app.string.seed_cat_late_snack'));
      case '外卖': return I18nText.get($r('app.string.seed_cat_takeout'));
      case '工资': return I18nText.get($r('app.string.seed_cat_salary'));
      case '奖金': return I18nText.get($r('app.string.seed_cat_bonus'));
      case '兼职': return I18nText.get($r('app.string.seed_cat_sidejob'));
      case '理财': return I18nText.get($r('app.string.seed_cat_investment'));
      case '红包': return I18nText.get($r('app.string.seed_cat_redpacket'));
      case '其他收入': return I18nText.get($r('app.string.seed_cat_other_income'));
      case '转账': return I18nText.get($r('app.string.seed_purpose_transfer'));
      case '信用卡还款': return I18nText.get($r('app.string.seed_purpose_credit_repayment'));
      case '借款还款': return I18nText.get($r('app.string.seed_purpose_loan_repayment'));
      case '借入': return I18nText.get($r('app.string.seed_purpose_borrow'));
      case '借出': return I18nText.get($r('app.string.seed_purpose_lend'));
      case '单边收款': return I18nText.get($r('app.string.seed_purpose_external_receipt'));
      case '充值': return I18nText.get($r('app.string.seed_purpose_topup'));
      case '提现': return I18nText.get($r('app.string.seed_purpose_withdrawal'));
      case '预付款': return I18nText.get($r('app.string.seed_prepaid'));
      case '预付款退款': return I18nText.get($r('app.string.seed_prepaid_refund'));
      default: return name;
    }
  }

  static nature(name: string): string {
    switch (name) {
      case '生存保障': return I18nText.get($r('app.string.seed_nature_survival'));
      case '体验享受': return I18nText.get($r('app.string.seed_nature_experience'));
      case '成长提升': return I18nText.get($r('app.string.seed_nature_growth'));
      case '突发支出': return I18nText.get($r('app.string.seed_nature_emergency'));
      default: return name;
    }
  }

  static prepaidStatus(status: string): string {
    switch (status) {
      case '已结清': return I18nText.get($r('app.string.seed_prepaid_settled'));
      case '待核销': return I18nText.get($r('app.string.seed_prepaid_pending'));
      default: return SeedNames.category(status);
    }
  }

  static account(name: string): string {
    return name === '不使用账户' ? I18nText.get($r('app.string.seed_no_account')) : name;
  }

  /** 默认账本种子 ID 与 LedgerDatabase.DEFAULT_BOOK_ID 保持一致；此处硬编码避免数据层反向依赖。 */
  static book(id: string, name: string): string {
    return id === 'book-default' && name === '日常账本' ? I18nText.get($r('app.string.seed_book_default')) : name;
  }

  /** 内置币种名按 ISO 代码本地化；用户改名或自建币种原样返回。 */
  static currency(code: string, name: string): string {
    const seed = BUILTIN_CURRENCIES.find((item) => item.code === code);
    if (seed === undefined || name !== seed.name) { return name; }
    switch (code) {
      case 'CNY': return I18nText.get($r('app.string.currency_cny'));
      case 'USD': return I18nText.get($r('app.string.currency_usd'));
      case 'EUR': return I18nText.get($r('app.string.currency_eur'));
      case 'HKD': return I18nText.get($r('app.string.currency_hkd'));
      case 'JPY': return I18nText.get($r('app.string.currency_jpy'));
      case 'GBP': return I18nText.get($r('app.string.currency_gbp'));
      case 'AUD': return I18nText.get($r('app.string.currency_aud'));
      case 'CAD': return I18nText.get($r('app.string.currency_cad'));
      case 'SGD': return I18nText.get($r('app.string.currency_sgd'));
      case 'KRW': return I18nText.get($r('app.string.currency_krw'));
      case 'CHF': return I18nText.get($r('app.string.currency_chf'));
      case 'THB': return I18nText.get($r('app.string.currency_thb'));
      case 'NZD': return I18nText.get($r('app.string.currency_nzd'));
      case 'MYR': return I18nText.get($r('app.string.currency_myr'));
      case 'IDR': return I18nText.get($r('app.string.currency_idr'));
      case 'INR': return I18nText.get($r('app.string.currency_inr'));
      case 'PHP': return I18nText.get($r('app.string.currency_php'));
      case 'BRL': return I18nText.get($r('app.string.currency_brl'));
      case 'CZK': return I18nText.get($r('app.string.currency_czk'));
      case 'DKK': return I18nText.get($r('app.string.currency_dkk'));
      case 'HUF': return I18nText.get($r('app.string.currency_huf'));
      case 'ILS': return I18nText.get($r('app.string.currency_ils'));
      case 'ISK': return I18nText.get($r('app.string.currency_isk'));
      case 'MXN': return I18nText.get($r('app.string.currency_mxn'));
      case 'NOK': return I18nText.get($r('app.string.currency_nok'));
      case 'PLN': return I18nText.get($r('app.string.currency_pln'));
      case 'RON': return I18nText.get($r('app.string.currency_ron'));
      case 'SEK': return I18nText.get($r('app.string.currency_sek'));
      case 'TRY': return I18nText.get($r('app.string.currency_try'));
      case 'ZAR': return I18nText.get($r('app.string.currency_zar'));
      default: return name;
    }
  }
}
