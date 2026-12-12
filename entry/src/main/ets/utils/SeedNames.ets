import { I18nText } from './I18nText';
import { BUILTIN_CURRENCIES } from '../core/money/Currencies';

/**
 * 显示时解析内置种子名称：默认分类、消费属性、默认账本以及快照 SQL 生成的固定文案。
 * 匹配基于种子写入的中文原文；用户改名或自建数据不匹配任何条目时原样返回。
 */

/** 测试运行器等无资源上下文场景下回退到种子写入时的中文原文。 */
function seedText(name: string, res: Resource): string {
  if (!I18nText.available()) { return name; }
  const text = I18nText.get(res);
  return text.length > 0 ? text : name;
}

export class SeedNames {
  /** 分类名与快照 CASE 产生的转账标题共用同一显示通道。 */
  static category(name: string): string {
    switch (name) {
      case '餐饮': return seedText(name, $r('app.string.seed_cat_food'));
      case '交通': return seedText(name, $r('app.string.seed_cat_transport'));
      case '服饰': return seedText(name, $r('app.string.seed_cat_clothes'));
      case '汽车': return seedText(name, $r('app.string.seed_cat_car'));
      case '娱乐': return seedText(name, $r('app.string.seed_cat_fun'));
      case '个护': return seedText(name, $r('app.string.seed_cat_care'));
      case '生活': return seedText(name, $r('app.string.seed_cat_home'));
      case '学习': return seedText(name, $r('app.string.seed_cat_study'));
      case '医疗健康': return seedText(name, $r('app.string.seed_cat_health'));
      case '人情': return seedText(name, $r('app.string.seed_cat_social'));
      case '公益': return seedText(name, $r('app.string.seed_cat_charity'));
      case '保险': return seedText(name, $r('app.string.seed_cat_insurance'));
      case '其他': return seedText(name, $r('app.string.seed_cat_other'));
      case '早餐': return seedText(name, $r('app.string.seed_cat_breakfast'));
      case '午餐': return seedText(name, $r('app.string.seed_cat_lunch'));
      case '晚餐': return seedText(name, $r('app.string.seed_cat_dinner'));
      case '夜宵': return seedText(name, $r('app.string.seed_cat_late_snack'));
      case '外卖': return seedText(name, $r('app.string.seed_cat_takeout'));
      case '水果': return seedText(name, $r('app.string.seed_cat_fruit'));
      case '咖啡奶茶': return seedText(name, $r('app.string.seed_cat_coffee_tea'));
      case '饮料': return seedText(name, $r('app.string.seed_cat_drinks'));
      case '零食甜点': return seedText(name, $r('app.string.seed_cat_snacks'));
      case '买菜食材': return seedText(name, $r('app.string.seed_cat_groceries'));
      case '调料': return seedText(name, $r('app.string.seed_cat_seasonings'));
      case '酒水': return seedText(name, $r('app.string.seed_cat_alcohol'));
      case '公交': return seedText(name, $r('app.string.seed_cat_bus'));
      case '地铁': return seedText(name, $r('app.string.seed_cat_metro'));
      case '打车': return seedText(name, $r('app.string.seed_cat_taxi'));
      case '租车': return seedText(name, $r('app.string.seed_cat_car_rental'));
      case '火车高铁': return seedText(name, $r('app.string.seed_cat_train'));
      case '飞机': return seedText(name, $r('app.string.seed_cat_flight'));
      case '长途客车': return seedText(name, $r('app.string.seed_cat_coach'));
      case '单车': return seedText(name, $r('app.string.seed_cat_bicycle'));
      case '轮船': return seedText(name, $r('app.string.seed_cat_ferry'));
      case '帽子': return seedText(name, $r('app.string.seed_cat_hats'));
      case '上衣': return seedText(name, $r('app.string.seed_cat_tops'));
      case '裙装': return seedText(name, $r('app.string.seed_cat_dresses'));
      case '内衣': return seedText(name, $r('app.string.seed_cat_underwear'));
      case '裤子': return seedText(name, $r('app.string.seed_cat_trousers'));
      case '鞋袜': return seedText(name, $r('app.string.seed_cat_footwear'));
      case '箱包配饰': return seedText(name, $r('app.string.seed_cat_accessories'));
      case '珠宝首饰': return seedText(name, $r('app.string.seed_cat_jewelry'));
      case '洗车': return seedText(name, $r('app.string.seed_cat_car_wash'));
      case '保养': return seedText(name, $r('app.string.seed_cat_maintenance'));
      case '维修': return seedText(name, $r('app.string.seed_cat_repair'));
      case '加油费': return seedText(name, $r('app.string.seed_cat_fuel'));
      case '充电费': return seedText(name, $r('app.string.seed_cat_charging'));
      case '高速费': return seedText(name, $r('app.string.seed_cat_tolls'));
      case '停车费': return seedText(name, $r('app.string.seed_cat_parking'));
      case '车检': return seedText(name, $r('app.string.seed_cat_inspection'));
      case '交通罚款': return seedText(name, $r('app.string.seed_cat_fines'));
      case '事故赔偿': return seedText(name, $r('app.string.seed_cat_compensation'));
      case '购车款': return seedText(name, $r('app.string.seed_cat_car_purchase'));
      case '电影电视': return seedText(name, $r('app.string.seed_cat_movies'));
      case '唱歌': return seedText(name, $r('app.string.seed_cat_karaoke'));
      case '游戏电玩': return seedText(name, $r('app.string.seed_cat_videogames'));
      case '棋牌桌游': return seedText(name, $r('app.string.seed_cat_board_games'));
      case '聚会玩乐': return seedText(name, $r('app.string.seed_cat_outings'));
      case '视听会员': return seedText(name, $r('app.string.seed_cat_streaming'));
      case '歌舞演出': return seedText(name, $r('app.string.seed_cat_shows'));
      case '旅行': return seedText(name, $r('app.string.seed_cat_travel'));
      case '彩票': return seedText(name, $r('app.string.seed_cat_lottery'));
      case '运动健身': return seedText(name, $r('app.string.seed_cat_fitness'));
      case '兴趣用品': return seedText(name, $r('app.string.seed_cat_hobbies'));
      case '护肤': return seedText(name, $r('app.string.seed_cat_skin_care'));
      case '彩妆': return seedText(name, $r('app.string.seed_cat_makeup'));
      case '香水': return seedText(name, $r('app.string.seed_cat_perfume'));
      case '个人洗护': return seedText(name, $r('app.string.seed_cat_toiletries'));
      case '美容美发': return seedText(name, $r('app.string.seed_cat_salon'));
      case '洗浴足浴': return seedText(name, $r('app.string.seed_cat_bath_spa'));
      case '日用清洁': return seedText(name, $r('app.string.seed_cat_household'));
      case '家居厨具': return seedText(name, $r('app.string.seed_cat_homeware'));
      case '家用电器': return seedText(name, $r('app.string.seed_cat_appliances'));
      case '数码电子': return seedText(name, $r('app.string.seed_cat_electronics'));
      case '五金工具': return seedText(name, $r('app.string.seed_cat_hardware'));
      case '鲜花绿植': return seedText(name, $r('app.string.seed_cat_plants'));
      case '母婴用品': return seedText(name, $r('app.string.seed_cat_baby'));
      case '宠物用品': return seedText(name, $r('app.string.seed_cat_pets'));
      case '烟草': return seedText(name, $r('app.string.seed_cat_tobacco'));
      case '话费网费': return seedText(name, $r('app.string.seed_cat_phone_internet'));
      case '装修建材': return seedText(name, $r('app.string.seed_cat_renovation'));
      case '快递邮费': return seedText(name, $r('app.string.seed_cat_postage'));
      case '房租': return seedText(name, $r('app.string.seed_cat_rent'));
      case '水电燃气': return seedText(name, $r('app.string.seed_cat_utilities'));
      case '租赁费': return seedText(name, $r('app.string.seed_cat_rental_fees'));
      case '物业维修': return seedText(name, $r('app.string.seed_cat_property'));
      case '家政保洁': return seedText(name, $r('app.string.seed_cat_housekeeping'));
      case '酒店住宿': return seedText(name, $r('app.string.seed_cat_hotels'));
      case '软件订阅': return seedText(name, $r('app.string.seed_cat_subscriptions'));
      case '学费教材': return seedText(name, $r('app.string.seed_cat_tuition'));
      case '考试培训': return seedText(name, $r('app.string.seed_cat_training'));
      case '家教补习': return seedText(name, $r('app.string.seed_cat_tutoring'));
      case '办公文具': return seedText(name, $r('app.string.seed_cat_stationery'));
      case '出国留学': return seedText(name, $r('app.string.seed_cat_abroad'));
      case '保健用品': return seedText(name, $r('app.string.seed_cat_supplements'));
      case '挂号': return seedText(name, $r('app.string.seed_cat_registration'));
      case '门诊': return seedText(name, $r('app.string.seed_cat_outpatient'));
      case '住院': return seedText(name, $r('app.string.seed_cat_inpatient'));
      case '药品': return seedText(name, $r('app.string.seed_cat_medication'));
      case '体检': return seedText(name, $r('app.string.seed_cat_checkup'));
      case '口腔牙科': return seedText(name, $r('app.string.seed_cat_dental'));
      case '礼物': return seedText(name, $r('app.string.seed_cat_gifts'));
      case '礼金': return seedText(name, $r('app.string.seed_cat_cash_gifts'));
      case '请客': return seedText(name, $r('app.string.seed_cat_treat'));
      case '孝敬长辈': return seedText(name, $r('app.string.seed_cat_elders'));
      case '公益捐赠': return seedText(name, $r('app.string.seed_cat_donation'));
      case '志愿服务': return seedText(name, $r('app.string.seed_cat_volunteering'));
      case '车险': return seedText(name, $r('app.string.seed_cat_auto_insurance'));
      case '医疗保险': return seedText(name, $r('app.string.seed_cat_health_insurance'));
      case '意外保险': return seedText(name, $r('app.string.seed_cat_accident_insurance'));
      case '寿险': return seedText(name, $r('app.string.seed_cat_life_insurance'));
      case '工资': return seedText(name, $r('app.string.seed_cat_salary'));
      case '奖金': return seedText(name, $r('app.string.seed_cat_bonus'));
      // 兼职、理财、外卖：遗留分类名，当前预设已不再写入，仅为兼容老账本显示保留。
      case '兼职': return seedText(name, $r('app.string.seed_cat_sidejob'));
      case '理财': return seedText(name, $r('app.string.seed_cat_investment'));
      case '红包': return seedText(name, $r('app.string.seed_cat_redpacket'));
      case '年终奖': return seedText(name, $r('app.string.seed_cat_annual_bonus'));
      case '兼职外快': return seedText(name, $r('app.string.seed_cat_side_income'));
      case '经营所得': return seedText(name, $r('app.string.seed_cat_business_income'));
      case '福利补贴': return seedText(name, $r('app.string.seed_cat_income_subsidy'));
      case '养老金': return seedText(name, $r('app.string.seed_cat_pension'));
      case '生活费': return seedText(name, $r('app.string.seed_cat_living_allowance'));
      case '利息': return seedText(name, $r('app.string.seed_cat_interest'));
      case '租金': return seedText(name, $r('app.string.seed_cat_rental_income'));
      case '理财收益': return seedText(name, $r('app.string.seed_cat_investment_returns'));
      case '分红': return seedText(name, $r('app.string.seed_cat_dividend'));
      case '收红包': return seedText(name, $r('app.string.seed_cat_income_redpacket'));
      case '压岁钱': return seedText(name, $r('app.string.seed_cat_new_year_money'));
      case '收礼金': return seedText(name, $r('app.string.seed_cat_income_cash_gifts'));
      case '中奖': return seedText(name, $r('app.string.seed_cat_prize'));
      case '保险理赔': return seedText(name, $r('app.string.seed_cat_insurance_claim'));
      case '退税': return seedText(name, $r('app.string.seed_cat_tax_refund'));
      case '闲置转卖': return seedText(name, $r('app.string.seed_cat_resale_income'));
      case '其他收入': return seedText(name, $r('app.string.seed_cat_other_income'));
      case '转账': return seedText(name, $r('app.string.seed_purpose_transfer'));
      case '信用卡还款': return seedText(name, $r('app.string.seed_purpose_credit_repayment'));
      case '借款还款': return seedText(name, $r('app.string.seed_purpose_loan_repayment'));
      case '借入': return seedText(name, $r('app.string.seed_purpose_borrow'));
      case '借出': return seedText(name, $r('app.string.seed_purpose_lend'));
      case '单边收款': return seedText(name, $r('app.string.seed_purpose_external_receipt'));
      case '充值': return seedText(name, $r('app.string.seed_purpose_topup'));
      case '提现': return seedText(name, $r('app.string.seed_purpose_withdrawal'));
      case '预付款': return seedText(name, $r('app.string.seed_prepaid'));
      case '预付款退款': return seedText(name, $r('app.string.seed_prepaid_refund'));
      default: return name;
    }
  }

  static nature(name: string): string {
    switch (name) {
      case '生存保障': return seedText(name, $r('app.string.seed_nature_survival'));
      case '体验享受': return seedText(name, $r('app.string.seed_nature_experience'));
      case '成长提升': return seedText(name, $r('app.string.seed_nature_growth'));
      case '突发支出': return seedText(name, $r('app.string.seed_nature_emergency'));
      default: return name;
    }
  }

  static prepaidStatus(status: string): string {
    switch (status) {
      case '已结清': return seedText(status, $r('app.string.seed_prepaid_settled'));
      case '待核销': return seedText(status, $r('app.string.seed_prepaid_pending'));
      default: return SeedNames.category(status);
    }
  }

  static account(name: string): string {
    return name === '不使用账户' ? seedText(name, $r('app.string.seed_no_account')) : name;
  }

  /** 默认账本种子 ID 与 LedgerDatabase.DEFAULT_BOOK_ID 保持一致；此处硬编码避免数据层反向依赖。 */
  static book(id: string, name: string): string {
    return id === 'book-default' && name === '日常账本' ? seedText(name, $r('app.string.seed_book_default')) : name;
  }

  /** 内置币种名按 ISO 代码本地化；用户改名或自建币种原样返回。 */
  static currency(code: string, name: string): string {
    const seed = BUILTIN_CURRENCIES.find((item) => item.code === code);
    if (seed === undefined || name !== seed.name) { return name; }
    switch (code) {
      case 'CNY': return seedText(name, $r('app.string.currency_cny'));
      case 'USD': return seedText(name, $r('app.string.currency_usd'));
      case 'EUR': return seedText(name, $r('app.string.currency_eur'));
      case 'HKD': return seedText(name, $r('app.string.currency_hkd'));
      case 'JPY': return seedText(name, $r('app.string.currency_jpy'));
      case 'GBP': return seedText(name, $r('app.string.currency_gbp'));
      case 'AUD': return seedText(name, $r('app.string.currency_aud'));
      case 'CAD': return seedText(name, $r('app.string.currency_cad'));
      case 'SGD': return seedText(name, $r('app.string.currency_sgd'));
      case 'KRW': return seedText(name, $r('app.string.currency_krw'));
      case 'CHF': return seedText(name, $r('app.string.currency_chf'));
      case 'THB': return seedText(name, $r('app.string.currency_thb'));
      case 'NZD': return seedText(name, $r('app.string.currency_nzd'));
      case 'MYR': return seedText(name, $r('app.string.currency_myr'));
      case 'IDR': return seedText(name, $r('app.string.currency_idr'));
      case 'INR': return seedText(name, $r('app.string.currency_inr'));
      case 'PHP': return seedText(name, $r('app.string.currency_php'));
      case 'BRL': return seedText(name, $r('app.string.currency_brl'));
      case 'CZK': return seedText(name, $r('app.string.currency_czk'));
      case 'DKK': return seedText(name, $r('app.string.currency_dkk'));
      case 'HUF': return seedText(name, $r('app.string.currency_huf'));
      case 'ILS': return seedText(name, $r('app.string.currency_ils'));
      case 'ISK': return seedText(name, $r('app.string.currency_isk'));
      case 'MXN': return seedText(name, $r('app.string.currency_mxn'));
      case 'NOK': return seedText(name, $r('app.string.currency_nok'));
      case 'PLN': return seedText(name, $r('app.string.currency_pln'));
      case 'RON': return seedText(name, $r('app.string.currency_ron'));
      case 'SEK': return seedText(name, $r('app.string.currency_sek'));
      case 'TRY': return seedText(name, $r('app.string.currency_try'));
      case 'ZAR': return seedText(name, $r('app.string.currency_zar'));
      default: return name;
    }
  }
}
