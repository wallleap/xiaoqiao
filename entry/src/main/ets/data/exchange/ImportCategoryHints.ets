const EXPENSE_HINT_TARGETS: Record<string, string[]> = {
  '购物': [], '家庭': [],
  '通讯': ['话费网费', '数码电子'],
  '住房': ['房租', '水电燃气', '物业维修', '家政保洁', '装修建材'],
  '社交': ['请客', '聚会玩乐', '礼物', '礼金', '红包'],
  '烟酒': ['烟草', '酒水'],
  '追星': ['歌舞演出', '兴趣用品', '电影电视'],
  '维修': ['维修', '物业维修'],
  '办公': ['办公文具', '数码电子', '家居厨具', '软件订阅'],
  '会员': ['视听会员', '软件订阅', '运动健身']
};

const ITEM_NAMES: Record<string, string> = {
  '香蕉': '水果', '苹果': '水果', '橙子': '水果', '草莓': '水果', '葡萄': '水果',
  't恤': '上衣', 't恤衫': '上衣', '短袖': '上衣', '洗衣液': '日用清洁', '洗洁精': '日用清洁',
  '洗衣粉': '日用清洁', '抽纸': '日用清洁', '青菜': '买菜食材', '西红柿': '买菜食材',
  '话费充值': '话费网费', '宽带续费': '话费网费', '手机话费': '话费网费',
  '手机': '数码电子', '苹果手机': '数码电子', '笔记本电脑': '数码电子', '键盘': '数码电子',
  '月租': '房租', '交房租': '房租', '房屋租金': '房租', '电费缴费': '水电燃气',
  '住房维修': '物业维修', '水管维修': '物业维修', '复印纸': '办公文具', '打印纸': '办公文具',
  '汽车修理': '维修', '修汽车': '维修', '汽车修理费': '维修',
  '看演唱会': '歌舞演出', '演唱会': '歌舞演出', '演唱会门票': '歌舞演出', '明星周边': '兴趣用品',
  '白酒': '酒水', '红酒': '酒水', '视频会员': '视听会员', '健身会员': '运动健身'
};

export function isBroadExpenseName(source: string): boolean {
  return Array.isArray(EXPENSE_HINT_TARGETS[source]);
}

export function expenseHintTarget(source: string, note: string, product: string, communicationDefault: boolean,
  aliases: Record<string, string>, presetNames: Set<string>): string {
  const allowed = EXPENSE_HINT_TARGETS[source];
  if (!Array.isArray(allowed)) { return ''; }
  let found = '';
  for (const text of [product, note]) {
    if (!text) { continue; }
    if (/[、，,+＋&＆/;；]|和|以及/.test(text)) { return ''; }
    const item = text.replace(/^(?:购买了?|买了?)/, '');
    if (item === source) { continue; }
    const target = ITEM_NAMES[item] || (presetNames.has(item) ? item : aliases[item]);
    if (typeof target !== 'string' || !target) { continue; }
    if ((allowed.length > 0 && !allowed.includes(target)) || (found && target !== found)) { return ''; }
    found = target;
  }
  return found || (source === '通讯' && !note && !product && communicationDefault ? '话费网费' : '');
}
