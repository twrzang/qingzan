/**
 * 数据模型与静态配置（武器 / 手势均来自 PRD）
 */

export enum WeaponCategory {
  HOT = '热武器',
  COLD = '冷兵器',
  ACG = '二次元'
}

export enum LoginType {
  NONE = 'none',
  PHONE_DEBUG = 'phone_debug',
  HUAWEI = 'huawei'
}

export enum SyncStatus {
  LOCAL_ONLY = 'local_only',
  PENDING = 'pending',
  SYNCING = 'syncing',
  SYNCED = 'synced',
  FAILED = 'failed'
}

export enum LocationAuthStatus {
  UNKNOWN = 'unknown',
  NOT_DETERMINED = 'not_determined',
  GRANTED = 'granted',
  DENIED = 'denied',
  SWITCH_OFF = 'switch_off',
  FAILED = 'failed'
}

export enum LeaderboardKind {
  PERSONAL = 'personal',
  PROVINCE = 'province'
}

export class Weapon {
  id: string;
  name: string;
  icon: string;
  category: WeaponCategory;
  /** rawfile/sounds 下的音效文件名（不含扩展名） */
  sound: string;

  constructor(id: string, name: string, icon: string, category: WeaponCategory, sound: string) {
    this.id = id;
    this.name = name;
    this.icon = icon;
    this.category = category;
    this.sound = sound;
  }
}

export class GestureItem {
  id: string;
  name: string;
  icon: string;

  constructor(id: string, name: string, icon: string) {
    this.id = id;
    this.name = name;
    this.icon = icon;
  }
}

export class RankItem {
  rank: number = 0;
  teamName: string = '';
  count: number = 0;
}

export class RankData {
  myRank: number = 0;
  myCount: number = 0;
  list: RankItem[] = [];
  hasMore: boolean = false;
}

export class UserInfo {
  userId: string = '';
  nickname: string = '';
  avatar: string = '';
  phone: string = '';
  provinceCode: string = '';
  provinceName: string = '';
  locationEligible: boolean = false;
  provinceEligibleSince: string = '';
  todayCount: number = 0;
  provinceTodayCount: number = 0;
  totalCount: number = 0;
  lastSyncAt: string = '';
  loginType: LoginType = LoginType.NONE;
}

export class LoginResult {
  token: string = '';
  user: UserInfo = new UserInfo();
}

export class ApiResponse<T> {
  code: number = -1;
  msg: string = '';
  data?: T;
}

export class ScoreSyncBatch {
  clientBatchId: string = '';
  ownerUserId: string = '';
  bizDate: string = '';
  deltaCount: number = 0;
  eligibleForProvinceRank: boolean = false;
  provinceCode: string = '';
  provinceName: string = '';
  createdAt: string = '';
}

export class SyncSummary {
  acceptedCount: number = 0;
  totalCount: number = 0;
  todayCount: number = 0;
  provinceTodayCount: number = 0;
  lastSyncAt: string = '';
}

export class LeaderboardMine {
  rank: number = 0;
  score: number = 0;
  provinceName: string = '';
}

export class LeaderboardItem {
  rank: number = 0;
  displayName: string = '';
  score: number = 0;
  avatar: string = '';
  provinceName: string = '';
}

export class LeaderboardResponse {
  mine: LeaderboardMine = new LeaderboardMine();
  list: LeaderboardItem[] = [];
  hasMore: boolean = false;
  cursor: string = '';
  updatedAt: string = '';
}

export class ProvinceResolveResult {
  provinceCode: string = '';
  provinceName: string = '';
  latitude: number = 0;
  longitude: number = 0;
}

@Observed
export class AppState {
  userId: string = '';
  isLogin: boolean = false;
  nickname: string = '游客';
  avatar: string = '';
  loginType: LoginType = LoginType.NONE;
  todayCount: number = 0;
  totalCount: number = 0;
  provinceTodayCount: number = 0;
  pendingCount: number = 0;
  syncStatus: SyncStatus = SyncStatus.LOCAL_ONLY;
  syncMessage: string = '登录后可保存个人成绩';
  lastSyncAt: string = '';
  provinceCode: string = '';
  provinceName: string = '';
  locationAuthStatus: LocationAuthStatus = LocationAuthStatus.UNKNOWN;
  locationEligible: boolean = false;
  provinceEligibleSince: string = '';
}

/** 应用设置（持久化到 preferences） */
@Observed
export class AppSettings {
  weaponId: string = 'pistol';
  gestureId: string = 'swing_up';
  /** 高级设置 */
  vibration: boolean = true;
  keepScreenOn: boolean = true;
  independentVolume: boolean = false;
  /** 独立音量值 0~1，仅 independentVolume 开启时生效 */
  volume: number = 0.8;
  /** 特效设置 */
  fxShake: boolean = true;
  fxRing: boolean = true;
  fxHail: boolean = false;
}

export const WEAPONS: Weapon[] = [
  // 热武器
  new Weapon('pistol', '手枪', '🔫', WeaponCategory.HOT, 'pistol'),
  new Weapon('smg', '冲锋枪', '🔫', WeaponCategory.HOT, 'smg'),
  new Weapon('shotgun', '霰弹枪', '💥', WeaponCategory.HOT, 'shotgun'),
  new Weapon('sniper', '狙击枪', '🎯', WeaponCategory.HOT, 'sniper'),
  new Weapon('rocket', '火箭筒', '🚀', WeaponCategory.HOT, 'rocket'),
  new Weapon('grenade', '手榴弹', '💣', WeaponCategory.HOT, 'grenade'),
  // 冷兵器
  new Weapon('punch', '拳击', '🥊', WeaponCategory.COLD, 'punch'),
  new Weapon('sword', '大宝剑', '⚔️', WeaponCategory.COLD, 'sword'),
  new Weapon('axe', '斧头', '🪓', WeaponCategory.COLD, 'axe'),
  new Weapon('laser', '激光剑', '🗡️', WeaponCategory.COLD, 'laser'),
  new Weapon('table', '拍桌子', '🫳', WeaponCategory.COLD, 'table'),
  // 二次元
  new Weapon('yyls', '遥遥领先', '📡', WeaponCategory.ACG, 'yyls'),
  new Weapon('hajimi', '哈基米', '🐱', WeaponCategory.ACG, 'hajimi'),
  new Weapon('axiba', '阿西吧', '😤', WeaponCategory.ACG, 'axiba'),
  new Weapon('woca', '我擦', '😱', WeaponCategory.ACG, 'woca'),
  new Weapon('mario', '超级玛丽', '🍄', WeaponCategory.ACG, 'mario')
];

export const GESTURES: GestureItem[] = [
  new GestureItem('swing_up', '向上挥舞（开枪）', '👆'),
  new GestureItem('swing_down', '向下挥舞（竖个大拇指）', '👍'),
  // 方向性手势暂时停用，需要时取消注释即可恢复（GestureDetector.matchGesture 对应 case 也已一并注释）
  // new GestureItem('swing_left', '向左挥舞', '👈'),
  // new GestureItem('swing_right', '向右挥舞', '👉'),
  new GestureItem('swing_lr', '左右挥舞（挥剑）', '👋'),
  // new GestureItem('thrust_fwd', '向前推', '🤚'),
  // new GestureItem('thrust_back', '向后拉', '🖐️'),
  new GestureItem('open_arms', '张开双臂', '🤗'),
  new GestureItem('slap', '上下拍击（拍桌异议）', '🫲'),
  new GestureItem('punch_fwd', '向前挥拳（拳击）', '👊')
];

export function weaponById(id: string): Weapon {
  const found = WEAPONS.find((w: Weapon) => w.id === id);
  return found !== undefined ? found : WEAPONS[0];
}

export function gestureById(id: string): GestureItem {
  const found = GESTURES.find((g: GestureItem) => g.id === id);
  return found !== undefined ? found : GESTURES[0];
}
