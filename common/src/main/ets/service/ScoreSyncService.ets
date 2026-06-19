import { AppConstants } from '../constants/AppConstants';
import {
  AppState, LoginType, ScoreSyncBatch, SyncStatus, SyncSummary, UserInfo
} from '../model/Models';
import { Prefs } from '../utils/Prefs';
import { Api } from '../api/Api';

export class ScoreSyncService {
  private static syncTimer?: number;
  private static syncing: boolean = false;

  static async hydrate(appState: AppState): Promise<void> {
    const user: UserInfo | undefined = await Prefs.loadUser();
    const token = await Prefs.loadToken();
    const todayCount = await Prefs.loadTodayCount();
    const batches = await Prefs.loadPendingScoreBatches();
    appState.todayCount = todayCount;
    appState.pendingCount = ScoreSyncService.sumBatchCount(batches);
    appState.lastSyncAt = await Prefs.loadLastSyncAt();
    if (user !== undefined && token.length > 0) {
      appState.isLogin = true;
      appState.nickname = user.nickname.length > 0 ? user.nickname : '轻赞用户';
      appState.avatar = user.avatar;
      appState.loginType = user.loginType;
      appState.totalCount = user.totalCount;
      appState.provinceTodayCount = user.provinceTodayCount;
      appState.provinceCode = user.provinceCode;
      appState.provinceName = user.provinceName;
      appState.locationEligible = user.locationEligible;
      appState.provinceEligibleSince = user.provinceEligibleSince;
      appState.syncStatus = appState.pendingCount > 0 ? SyncStatus.PENDING : SyncStatus.SYNCED;
      appState.syncMessage = appState.pendingCount > 0 ? '待同步到个人成绩' : '个人成绩已保存';
      if (appState.lastSyncAt.length === 0 && appState.pendingCount === 0) {
        appState.syncMessage = '登录后成绩将自动保存';
      }
    } else {
      appState.isLogin = false;
      appState.nickname = '游客';
      appState.avatar = '';
      appState.loginType = LoginType.NONE;
      appState.totalCount = 0;
      appState.provinceTodayCount = 0;
      appState.syncStatus = appState.pendingCount > 0 ? SyncStatus.PENDING : SyncStatus.LOCAL_ONLY;
      appState.syncMessage = appState.pendingCount > 0 ? '本机已暂存，登录后可保存成绩' : '登录后可保存个人成绩';
    }
  }

  static async recordHit(appState: AppState): Promise<void> {
    appState.todayCount += 1;
    await Prefs.saveTodayCount(appState.todayCount);
    const batches = await Prefs.loadPendingScoreBatches();
    const bizDate = ScoreSyncService.today();
    const eligible = appState.isLogin && appState.locationEligible;
    const last = batches.length > 0 ? batches[batches.length - 1] : undefined;
    if (last !== undefined && last.bizDate === bizDate && last.eligibleForProvinceRank === eligible &&
      last.provinceCode === appState.provinceCode) {
      last.deltaCount += 1;
    } else {
      const batch = new ScoreSyncBatch();
      batch.clientBatchId = `batch_${Date.now()}_${batches.length + 1}`;
      batch.bizDate = bizDate;
      batch.deltaCount = 1;
      batch.eligibleForProvinceRank = eligible;
      batch.provinceCode = eligible ? appState.provinceCode : '';
      batch.provinceName = eligible ? appState.provinceName : '';
      batch.createdAt = `${Date.now()}`;
      batches.push(batch);
    }
    await Prefs.savePendingScoreBatches(batches);
    appState.pendingCount = ScoreSyncService.sumBatchCount(batches);
    if (eligible) {
      appState.provinceTodayCount += 1;
      await ScoreSyncService.updateUserProvinceTodayCount(appState.provinceTodayCount);
    }
    appState.syncStatus = appState.isLogin ? SyncStatus.PENDING : SyncStatus.LOCAL_ONLY;
    appState.syncMessage = appState.isLogin ? '待同步到个人成绩' : '本机已暂存，登录后可保存成绩';
    if (appState.isLogin) {
      ScoreSyncService.scheduleSync(appState);
    }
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
    if (!appState.isLogin || ScoreSyncService.syncing) {
      return;
    }
    const batches = await Prefs.loadPendingScoreBatches();
    if (batches.length === 0) {
      appState.syncStatus = SyncStatus.SYNCED;
      appState.syncMessage = appState.lastSyncAt.length > 0 ? '个人成绩已保存' : '登录后成绩将自动保存';
      return;
    }
    ScoreSyncService.syncing = true;
    appState.syncStatus = SyncStatus.SYNCING;
    appState.syncMessage = '正在保存个人成绩…';
    try {
      const summary: SyncSummary = await Api.syncScore(batches);
      await Prefs.savePendingScoreBatches([]);
      await Prefs.saveLastSyncAt(summary.lastSyncAt);
      appState.pendingCount = 0;
      appState.totalCount = summary.totalCount;
      appState.lastSyncAt = summary.lastSyncAt;
      appState.syncStatus = SyncStatus.SYNCED;
      appState.syncMessage = AppConstants.USE_MOCK ? '体验版个人成绩已保存' : '个人成绩已保存';
      const user: UserInfo | undefined = await Prefs.loadUser();
      if (user !== undefined) {
        user.totalCount = summary.totalCount;
        user.todayCount = summary.todayCount;
        user.lastSyncAt = summary.lastSyncAt;
        user.provinceTodayCount = appState.provinceTodayCount;
        await Prefs.saveUser(user);
      }
    } catch (_) {
      appState.syncStatus = SyncStatus.FAILED;
      appState.syncMessage = AppConstants.USE_MOCK ? '体验版保存失败，稍后重试' : '保存失败，稍后重试';
    } finally {
      ScoreSyncService.syncing = false;
    }
  }

  static async onLogin(appState: AppState, user: UserInfo): Promise<void> {
    await Prefs.saveUser(user);
    appState.isLogin = true;
    appState.nickname = user.nickname;
    appState.avatar = user.avatar;
    appState.loginType = user.loginType;
    appState.totalCount = user.totalCount;
    appState.provinceCode = user.provinceCode;
    appState.provinceName = user.provinceName;
    appState.locationEligible = user.locationEligible;
    appState.provinceEligibleSince = user.provinceEligibleSince;
    appState.provinceTodayCount = user.provinceTodayCount;
    const batches = await Prefs.loadPendingScoreBatches();
    appState.pendingCount = ScoreSyncService.sumBatchCount(batches);
    appState.syncStatus = appState.pendingCount > 0 ? SyncStatus.PENDING : SyncStatus.SYNCED;
    appState.syncMessage = appState.pendingCount > 0 ? '待同步到个人成绩' : '个人成绩已保存';
    ScoreSyncService.scheduleSync(appState);
  }

  static async onLogout(appState: AppState): Promise<void> {
    appState.isLogin = false;
    appState.nickname = '游客';
    appState.avatar = '';
    appState.loginType = LoginType.NONE;
    appState.totalCount = 0;
    appState.provinceTodayCount = 0;
    appState.provinceCode = '';
    appState.provinceName = '';
    appState.locationEligible = false;
    appState.provinceEligibleSince = '';
    appState.syncStatus = appState.pendingCount > 0 ? SyncStatus.PENDING : SyncStatus.LOCAL_ONLY;
    appState.syncMessage = appState.pendingCount > 0 ? '本机已暂存，登录后可保存成绩' : '登录后可保存个人成绩';
    appState.lastSyncAt = '';
  }

  private static async updateUserProvinceTodayCount(value: number): Promise<void> {
    const user: UserInfo | undefined = await Prefs.loadUser();
    if (user === undefined) {
      return;
    }
    user.provinceTodayCount = value;
    await Prefs.saveUser(user);
  }

  private static sumBatchCount(batches: ScoreSyncBatch[]): number {
    return batches.reduce((acc: number, item: ScoreSyncBatch) => {
      return acc + item.deltaCount;
    }, 0);
  }

  private static today(): string {
    const now = new Date();
    return `${now.getFullYear()}-${now.getMonth() + 1}-${now.getDate()}`;
  }
}
