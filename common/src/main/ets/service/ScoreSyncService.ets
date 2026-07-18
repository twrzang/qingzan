import { AppConstants } from '../constants/AppConstants';
import {
  AppState, LoginType, ScoreSyncBatch, SyncStatus, SyncSummary, UserInfo
} from '../model/Models';
import { Prefs } from '../utils/Prefs';
import { Api } from '../api/Api';

export class ScoreSyncService {
  private static syncTimer?: number;
  private static syncingPromise?: Promise<void>;

  /**
   * 登录态发布到全局 AppStorage —— 唯一可信来源（UI 侧）。
   * AppStorage 是全局响应式存储，跨 Tab / Navigation / NavDestination 均可靠传播，
   * 不受 @Observed + @Provide/@Consume 一级响应失效问题影响。UI 用 @StorageProp('isLogin') 读取。
   */
  private static publishAuth(appState: AppState): void {
    AppStorage.setOrCreate('isLogin', appState.isLogin);
    AppStorage.setOrCreate('nickname', appState.nickname);
  }

  /**
   * 计数变更发布到 AppStorage：HomeView 的今日/累计/省榜展示值是 @State 快照，
   * 通过 @StorageProp('profileTick') @Watch 感知此版本号后重新取 appState 刷新。
   */
  static publishCounters(): void {
    AppStorage.setOrCreate('profileTick', Date.now());
  }

  static async hydrate(appState: AppState): Promise<void> {
    const user: UserInfo | undefined = await Prefs.loadUser();
    const token = await Prefs.loadToken();
    const batches = await Prefs.loadPendingScoreBatches();
    appState.lastSyncAt = await Prefs.loadLastSyncAt();
    if (user !== undefined && token.length > 0) {
      appState.userId = user.userId;
      // 游客点击不入账：只保留本账号自己的未同步批次，丢弃任何匿名/他人批次
      const ownedBatches = ScoreSyncService.filterSyncableBatches(batches, user.userId);
      if (ownedBatches.length !== batches.length) {
        await Prefs.savePendingScoreBatches(ownedBatches);
      }
      appState.isLogin = true;
      appState.nickname = user.nickname.length > 0 ? user.nickname : '轻赞用户';
      appState.avatar = user.avatar;
      appState.loginType = user.loginType;
      appState.totalCount = user.totalCount;
      appState.todayCount = user.todayCount;   // 登录态今日 = 账号今日（服务端口径，缓存于 user）
      appState.provinceTodayCount = user.provinceTodayCount;
      appState.provinceCode = user.provinceCode;
      appState.provinceName = user.provinceName;
      appState.locationEligible = user.locationEligible;
      appState.provinceEligibleSince = user.provinceEligibleSince;
      appState.pendingCount = ScoreSyncService.sumVisibleBatchCount(ownedBatches, true, appState.userId);
      appState.syncStatus = appState.pendingCount > 0 ? SyncStatus.PENDING : SyncStatus.SYNCED;
      appState.syncMessage = appState.pendingCount > 0 ? '待同步到个人成绩' : '个人成绩已保存';
      if (appState.lastSyncAt.length === 0 && appState.pendingCount === 0) {
        appState.syncMessage = '登录后成绩将自动保存';
      }
    } else {
      appState.userId = '';
      appState.isLogin = false;
      appState.nickname = '游客';
      appState.avatar = '';
      appState.loginType = LoginType.NONE;
      appState.totalCount = 0;
      appState.provinceTodayCount = 0;
      appState.todayCount = await Prefs.loadGuestTodayCount();   // 游客态今日 = 游客今日账
      appState.pendingCount = 0;                                  // 游客不产生同步批次
      appState.syncStatus = SyncStatus.LOCAL_ONLY;
      appState.syncMessage = '登录后可保存个人成绩';
    }
    ScoreSyncService.publishAuth(appState);
    ScoreSyncService.publishCounters();
  }

  static async recordHit(appState: AppState): Promise<void> {
    if (!appState.isLogin) {
      // 游客：只加"游客今日"，不建同步批次、不入账号累计/省份。登录后也不追认。
      const guestToday = (await Prefs.loadGuestTodayCount()) + 1;
      await Prefs.saveGuestTodayCount(guestToday);
      appState.todayCount = guestToday;
      appState.pendingCount = 0;
      appState.syncStatus = SyncStatus.LOCAL_ONLY;
      appState.syncMessage = '登录后可保存个人成绩';
      return;
    }
    // 登录：账号今日 +1、账号累计 +1；当时有省份（locationEligible）则该省 +1（逐次归属）
    const eligible = appState.locationEligible;
    appState.todayCount += 1;
    appState.totalCount += 1;
    if (eligible) {
      appState.provinceTodayCount += 1;
    }
    const batches = await Prefs.loadPendingScoreBatches();
    const bizDate = ScoreSyncService.today();
    const last = batches.length > 0 ? batches[batches.length - 1] : undefined;
    if (last !== undefined && last.bizDate === bizDate && last.eligibleForProvinceRank === eligible &&
      last.provinceCode === appState.provinceCode && ScoreSyncService.ownerOf(last) === appState.userId) {
      last.deltaCount += 1;
    } else {
      const batch = new ScoreSyncBatch();
      batch.clientBatchId = `batch_${Date.now()}_${batches.length + 1}`;
      batch.ownerUserId = appState.userId;
      batch.bizDate = bizDate;
      batch.deltaCount = 1;
      batch.eligibleForProvinceRank = eligible;
      batch.provinceCode = eligible ? appState.provinceCode : '';
      batch.provinceName = eligible ? appState.provinceName : '';
      batch.createdAt = `${Date.now()}`;
      batches.push(batch);
    }
    await Prefs.savePendingScoreBatches(batches);
    appState.pendingCount = ScoreSyncService.sumVisibleBatchCount(batches, true, appState.userId);
    await ScoreSyncService.updateCachedUserCounters(appState);
    appState.syncStatus = SyncStatus.PENDING;
    appState.syncMessage = '待同步到个人成绩';
    ScoreSyncService.scheduleSync(appState);
  }

  static scheduleSync(appState: AppState): void {
    if (ScoreSyncService.syncTimer !== undefined) {
      clearTimeout(ScoreSyncService.syncTimer);
    }
    ScoreSyncService.syncTimer = setTimeout(() => {
      ScoreSyncService.syncPending(appState);
    }, AppConstants.SYNC_DEBOUNCE_MS);
  }

  static async syncPending(appState: AppState): Promise<void> {
    if (!appState.isLogin) {
      return;
    }
    // 已有一次同步在途：等它完成再返回，而不是直接放弃——
    // 否则「首页点同步 → 立刻切排名页」时，榜单请求会赶在同步落库前发出，拿到旧数据
    if (ScoreSyncService.syncingPromise !== undefined) {
      await ScoreSyncService.syncingPromise;
      return;
    }
    const task = ScoreSyncService.doSyncPending(appState);
    ScoreSyncService.syncingPromise = task;
    try {
      await task;
    } finally {
      ScoreSyncService.syncingPromise = undefined;
    }
  }

  private static async doSyncPending(appState: AppState): Promise<void> {
    const batches = await Prefs.loadPendingScoreBatches();
    const syncable = ScoreSyncService.filterSyncableBatches(batches, appState.userId);
    if (syncable.length === 0) {
      appState.pendingCount = 0;
      appState.syncStatus = SyncStatus.SYNCED;
      appState.syncMessage = appState.lastSyncAt.length > 0 ? '个人成绩已保存' : '登录后成绩将自动保存';
      return;
    }
    const syncingUserId = appState.userId;
    appState.syncStatus = SyncStatus.SYNCING;
    appState.syncMessage = '正在保存个人成绩…';
    try {
      const summary: SyncSummary = await Api.syncScore(syncable);
      const remaining = ScoreSyncService.removeSyncedBatches(batches, syncable);
      await Prefs.savePendingScoreBatches(remaining);
      await Prefs.saveLastSyncAt(summary.lastSyncAt);
      if (!appState.isLogin || appState.userId !== syncingUserId) {
        return;
      }
      appState.pendingCount = ScoreSyncService.sumVisibleBatchCount(remaining, true, appState.userId);
      appState.totalCount = summary.totalCount;
      appState.todayCount = summary.todayCount;
      appState.provinceTodayCount = summary.provinceTodayCount;
      appState.lastSyncAt = summary.lastSyncAt;
      appState.syncStatus = SyncStatus.SYNCED;
      appState.syncMessage = AppConstants.USE_MOCK ? '体验版个人成绩已保存' : '个人成绩已保存';
      ScoreSyncService.publishCounters();
      const user: UserInfo | undefined = await Prefs.loadUser();
      if (user !== undefined) {
        user.totalCount = summary.totalCount;
        user.todayCount = summary.todayCount;
        user.lastSyncAt = summary.lastSyncAt;
        user.provinceTodayCount = summary.provinceTodayCount;
        await Prefs.saveUser(user);
      }
    } catch (error) {
      appState.syncStatus = SyncStatus.FAILED;
      appState.syncMessage = ScoreSyncService.syncFailedMessage(error as Error);
    }
  }

  static async refreshProfile(appState: AppState): Promise<boolean> {
    if (!appState.isLogin) {
      return false;
    }
    if (appState.pendingCount > 0) {
      await ScoreSyncService.syncPending(appState);
    }
    try {
      const user: UserInfo = await Api.getUserProfile();
      await ScoreSyncService.applyUserProfile(appState, user);
      const batches = await Prefs.loadPendingScoreBatches();
      appState.pendingCount = ScoreSyncService.sumVisibleBatchCount(batches, true, appState.userId);
      if (appState.pendingCount === 0) {
        appState.syncStatus = SyncStatus.SYNCED;
        appState.syncMessage = '个人成绩已保存';
      }
      ScoreSyncService.publishCounters();
      return true;
    } catch (_) {
      return false;
    }
  }

  static async onLogin(appState: AppState, user: UserInfo): Promise<void> {
    const batches = await Prefs.loadPendingScoreBatches();
    // 游客点击不入账：登录不再认领匿名批次；只保留本账号自己的未同步批次
    const ownedBatches = ScoreSyncService.filterSyncableBatches(batches, user.userId);
    if (ownedBatches.length !== batches.length) {
      await Prefs.savePendingScoreBatches(ownedBatches);
    }
    appState.isLogin = true;
    await ScoreSyncService.applyUserProfile(appState, user);
    appState.pendingCount = ScoreSyncService.sumVisibleBatchCount(ownedBatches, true, appState.userId);
    appState.syncStatus = appState.pendingCount > 0 ? SyncStatus.PENDING : SyncStatus.SYNCED;
    appState.syncMessage = appState.pendingCount > 0 ? '待同步到个人成绩' : '个人成绩已保存';
    ScoreSyncService.publishAuth(appState);
    ScoreSyncService.scheduleSync(appState);
  }

  static async applyUserProfile(appState: AppState, user: UserInfo): Promise<void> {
    await Prefs.saveUser(user);
    appState.userId = user.userId;
    appState.nickname = user.nickname.length > 0 ? user.nickname : '轻赞用户';
    appState.avatar = user.avatar;
    appState.loginType = user.loginType;
    appState.totalCount = user.totalCount;
    appState.todayCount = user.todayCount;
    appState.provinceTodayCount = user.provinceTodayCount;
    appState.provinceCode = user.provinceCode;
    appState.provinceName = user.provinceName;
    appState.locationEligible = user.locationEligible;
    appState.provinceEligibleSince = user.provinceEligibleSince;
    appState.lastSyncAt = user.lastSyncAt;
    ScoreSyncService.publishAuth(appState);
    ScoreSyncService.publishCounters();
  }

  static async onLogout(appState: AppState): Promise<void> {
    appState.isLogin = false;
    appState.userId = '';
    appState.nickname = '游客';
    appState.avatar = '';
    appState.loginType = LoginType.NONE;
    appState.totalCount = 0;
    appState.provinceTodayCount = 0;
    appState.provinceCode = '';
    appState.provinceName = '';
    appState.locationEligible = false;
    appState.provinceEligibleSince = '';
    // 今日切回"登录前的游客今日"（与登录切成账号今日对称；已跨天则为 0）
    appState.todayCount = await Prefs.loadGuestTodayCount();
    appState.pendingCount = 0;   // 游客无账号，不显示待同步（本账号未同步批次留存本地，重登再传）
    appState.syncStatus = SyncStatus.LOCAL_ONLY;
    appState.syncMessage = '登录后可保存个人成绩';
    appState.lastSyncAt = '';
    ScoreSyncService.publishAuth(appState);
    ScoreSyncService.publishCounters();
  }

  private static async updateCachedUserCounters(appState: AppState): Promise<void> {
    const user: UserInfo | undefined = await Prefs.loadUser();
    if (user === undefined) {
      return;
    }
    user.todayCount = appState.todayCount;
    user.totalCount = appState.totalCount;
    user.provinceTodayCount = appState.provinceTodayCount;
    await Prefs.saveUser(user);
  }

  private static sumVisibleBatchCount(batches: ScoreSyncBatch[], isLogin: boolean, userId: string): number {
    return batches.reduce((acc: number, item: ScoreSyncBatch) => {
      const ownerUserId = ScoreSyncService.ownerOf(item);
      if (isLogin) {
        return ownerUserId === userId ? acc + item.deltaCount : acc;
      }
      return ownerUserId.length === 0 ? acc + item.deltaCount : acc;
    }, 0);
  }

  private static filterSyncableBatches(batches: ScoreSyncBatch[], userId: string): ScoreSyncBatch[] {
    return batches.filter((item: ScoreSyncBatch) => {
      return ScoreSyncService.ownerOf(item) === userId;
    });
  }

  private static removeSyncedBatches(batches: ScoreSyncBatch[], synced: ScoreSyncBatch[]): ScoreSyncBatch[] {
    return batches.filter((item: ScoreSyncBatch) => {
      const matched = synced.some((syncedItem: ScoreSyncBatch) => {
        return syncedItem.clientBatchId === item.clientBatchId;
      });
      return !matched;
    });
  }

  private static ownerOf(batch: ScoreSyncBatch): string {
    if (batch.ownerUserId === undefined) {
      return '';
    }
    return batch.ownerUserId;
  }

  private static syncFailedMessage(error: Error): string {
    if (AppConstants.USE_MOCK) {
      return '体验版保存失败，稍后重试';
    }
    const detail = error.message;
    if (detail.indexOf('token expired') >= 0 || detail.indexOf('invalid token') >= 0 ||
      detail.indexOf('missing bearer token') >= 0) {
      return '登录状态失效，请重新登录后同步';
    }
    if (detail.length > 0) {
      return `保存失败：${detail}`;
    }
    return '保存失败，稍后重试';
  }

  private static today(): string {
    const now = new Date();
    const month = now.getMonth() + 1;
    const date = now.getDate();
    const mm = month < 10 ? `0${month}` : `${month}`;
    const dd = date < 10 ? `0${date}` : `${date}`;
    return `${now.getFullYear()}-${mm}-${dd}`;
  }
}
