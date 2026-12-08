interface ExpensePresetCategory {
  key: string;
  name: string;
  iconKey: string;
}

interface ExpensePresetGroup extends ExpensePresetCategory {
  children: ExpensePresetCategory[];
}

// Category keys are stable seed ID suffixes. Localized display names are resolved by SeedNames.
export const EXPENSE_CATEGORY_PRESET: ExpensePresetGroup[] = [
  { key: 'food', name: '餐饮', iconKey: 'food', children: [
    { key: 'breakfast', name: '早餐', iconKey: 'icon00250' },
    { key: 'lunch', name: '午餐', iconKey: 'icon00290' },
    { key: 'dinner', name: '晚餐', iconKey: 'icon00239' },
    { key: 'midnight', name: '夜宵', iconKey: 'icon00112' },
    { key: 'fruit', name: '水果', iconKey: 'icon00220' },
    { key: 'coffee-tea', name: '咖啡奶茶', iconKey: 'icon00095' },
    { key: 'drinks', name: '饮料', iconKey: 'icon00388' },
    { key: 'snacks', name: '零食甜点', iconKey: 'icon00379' },
    { key: 'groceries', name: '买菜食材', iconKey: 'icon00333' },
    { key: 'seasonings', name: '调料', iconKey: 'icon00219' },
    { key: 'alcohol', name: '酒水', iconKey: 'icon00345' }
  ] },
  { key: 'transport', name: '交通', iconKey: 'transport', children: [
    { key: 'bus', name: '公交', iconKey: 'icon00223' },
    { key: 'metro', name: '地铁', iconKey: 'icon00110' },
    { key: 'taxi', name: '打车', iconKey: 'icon00222' },
    { key: 'car-rental', name: '租车', iconKey: 'icon00059' },
    { key: 'train', name: '火车高铁', iconKey: 'icon00238' },
    { key: 'flight', name: '飞机', iconKey: 'icon00297' },
    { key: 'coach', name: '长途客车', iconKey: 'icon00380' },
    { key: 'bicycle', name: '单车', iconKey: 'icon00296' },
    { key: 'ferry', name: '轮船', iconKey: 'icon00366' }
  ] },
  { key: 'clothes', name: '服饰', iconKey: 'clothes', children: [
    { key: 'hats', name: '帽子', iconKey: 'icon00370' },
    { key: 'tops', name: '上衣', iconKey: 'icon00369' },
    { key: 'dresses', name: '裙装', iconKey: 'icon00119' },
    { key: 'underwear', name: '内衣', iconKey: 'icon00371' },
    { key: 'trousers', name: '裤子', iconKey: 'icon00368' },
    { key: 'footwear', name: '鞋袜', iconKey: 'icon00374' },
    { key: 'accessories', name: '箱包配饰', iconKey: 'icon00244' },
    { key: 'jewelry', name: '珠宝首饰', iconKey: 'icon00279' }
  ] },
  { key: 'car', name: '汽车', iconKey: 'car', children: [
    { key: 'car-wash', name: '洗车', iconKey: 'icon00224' },
    { key: 'maintenance', name: '保养', iconKey: 'icon00022' },
    { key: 'repair', name: '维修', iconKey: 'icon00367' },
    { key: 'fuel', name: '加油费', iconKey: 'icon00064' },
    { key: 'charging', name: '充电费', iconKey: 'icon00046' },
    { key: 'tolls', name: '高速费', iconKey: 'icon00109' },
    { key: 'parking', name: '停车费', iconKey: 'icon00043' },
    { key: 'inspection', name: '车检', iconKey: 'icon00068' },
    { key: 'fines', name: '交通罚款', iconKey: 'icon00035' },
    { key: 'compensation', name: '事故赔偿', iconKey: 'icon00165' },
    { key: 'purchase', name: '购车款', iconKey: 'icon00014' }
  ] },
  { key: 'fun', name: '娱乐', iconKey: 'fun', children: [
    { key: 'movies', name: '电影电视', iconKey: 'icon00145' },
    { key: 'karaoke', name: '唱歌', iconKey: 'icon00001' },
    { key: 'videogames', name: '游戏电玩', iconKey: 'icon00235' },
    { key: 'board-games', name: '棋牌桌游', iconKey: 'icon00375' },
    { key: 'outings', name: '聚会玩乐', iconKey: 'icon00053' },
    { key: 'streaming', name: '视听会员', iconKey: 'icon00004' },
    { key: 'shows', name: '歌舞演出', iconKey: 'icon00012' },
    { key: 'travel', name: '旅行', iconKey: 'icon00197' },
    { key: 'lottery', name: '彩票', iconKey: 'icon00027' },
    { key: 'fitness', name: '运动健身', iconKey: 'icon00044' },
    { key: 'hobbies', name: '兴趣用品', iconKey: 'icon00298' }
  ] },
  { key: 'care', name: '个护', iconKey: 'care', children: [
    { key: 'skin-care', name: '护肤', iconKey: 'icon00376' },
    { key: 'makeup', name: '彩妆', iconKey: 'icon00377' },
    { key: 'perfume', name: '香水', iconKey: 'icon00381' },
    { key: 'toiletries', name: '个人洗护', iconKey: 'icon00378' },
    { key: 'salon', name: '美容美发', iconKey: 'icon00070' },
    { key: 'bath-spa', name: '洗浴足浴', iconKey: 'icon00382' }
  ] },
  { key: 'home', name: '生活', iconKey: 'home', children: [
    { key: 'household', name: '日用清洁', iconKey: 'icon00389' },
    { key: 'homeware', name: '家居厨具', iconKey: 'icon00325' },
    { key: 'appliances', name: '家用电器', iconKey: 'icon00133' },
    { key: 'electronics', name: '数码电子', iconKey: 'icon00045' },
    { key: 'hardware', name: '五金工具', iconKey: 'icon00386' },
    { key: 'plants', name: '鲜花绿植', iconKey: 'icon00387' },
    { key: 'baby', name: '母婴用品', iconKey: 'icon00218' },
    { key: 'pets', name: '宠物用品', iconKey: 'icon00127' },
    { key: 'tobacco', name: '烟草', iconKey: 'icon00385' },
    { key: 'phone-internet', name: '话费网费', iconKey: 'icon00005' },
    { key: 'renovation', name: '装修建材', iconKey: 'icon00304' },
    { key: 'postage', name: '快递邮费', iconKey: 'icon00245' },
    { key: 'rent', name: '房租', iconKey: 'icon00176' },
    { key: 'utilities', name: '水电燃气', iconKey: 'icon00065' },
    { key: 'rental-fees', name: '租赁费', iconKey: 'icon00159' },
    { key: 'property', name: '物业维修', iconKey: 'icon00243' },
    { key: 'housekeeping', name: '家政保洁', iconKey: 'icon00249' },
    { key: 'hotels', name: '酒店住宿', iconKey: 'icon00343' },
    { key: 'subscriptions', name: '软件订阅', iconKey: 'icon00309' }
  ] },
  { key: 'study', name: '学习', iconKey: 'study', children: [
    { key: 'tuition', name: '学费教材', iconKey: 'icon00077' },
    { key: 'training', name: '考试培训', iconKey: 'icon00157' },
    { key: 'tutoring', name: '家教补习', iconKey: 'icon00191' },
    { key: 'stationery', name: '办公文具', iconKey: 'icon00186' },
    { key: 'abroad', name: '出国留学', iconKey: 'icon00192' }
  ] },
  { key: 'health', name: '医疗健康', iconKey: 'health', children: [
    { key: 'supplements', name: '保健用品', iconKey: 'icon00036' },
    { key: 'registration', name: '挂号', iconKey: 'icon00073' },
    { key: 'outpatient', name: '门诊', iconKey: 'icon00210' },
    { key: 'inpatient', name: '住院', iconKey: 'icon00074' },
    { key: 'medication', name: '药品', iconKey: 'icon00383' },
    { key: 'checkup', name: '体检', iconKey: 'icon00152' },
    { key: 'dental', name: '口腔牙科', iconKey: 'icon00384' }
  ] },
  { key: 'gift', name: '人情', iconKey: 'gift', children: [
    { key: 'gifts', name: '礼物', iconKey: 'icon00330' },
    { key: 'cash-gifts', name: '礼金', iconKey: 'icon00082' },
    { key: 'redpacket', name: '红包', iconKey: 'icon00075' },
    { key: 'treat', name: '请客', iconKey: 'icon00291' },
    { key: 'elders', name: '孝敬长辈', iconKey: 'icon00019' }
  ] },
  { key: 'charity', name: '公益', iconKey: 'charity', children: [
    { key: 'donation', name: '公益捐赠', iconKey: 'icon00054' },
    { key: 'volunteering', name: '志愿服务', iconKey: 'icon00066' }
  ] },
  { key: 'insurance', name: '保险', iconKey: 'insurance', children: [
    { key: 'auto', name: '车险', iconKey: 'icon00123' },
    { key: 'health', name: '医疗保险', iconKey: 'icon00124' },
    { key: 'accident', name: '意外保险', iconKey: 'icon00038' },
    { key: 'life', name: '寿险', iconKey: 'icon00207' }
  ] },
  { key: 'other', name: '其他', iconKey: 'other', children: [] }
];
