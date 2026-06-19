import { AppConstants } from '../constants/AppConstants';
import { HttpClient } from './HttpClient';
import {
  LeaderboardItem, LeaderboardKind, LeaderboardResponse, LeaderboardMine, LoginResult,
  LoginType, ProvinceResolveResult, ScoreSyncBatch, SyncSummary, UserInfo
} from '../model/Models';
import { Prefs } from '../utils/Prefs';

class ScoreSyncPayload {
  batches: ScoreSyncBatch[] = [];
}

class HuaweiLoginPayload {
  authCode: string = '';
  idToken: string = '';
}

/**
 * 业务 API 层。AppConstants.USE_MOCK 为 true 时返回本地 Mock 数据，
 * 后端就绪后切换为 false 即走 HttpClient 真实请求。
 *
 * 接口契约（与后端约定）：
 *   POST   /api/v1/auth/sms          发送验证码     { phone }
 *   POST   /api/v1/auth/login        调试登录       { phone, code } -> LoginResult
 *   POST   /api/v1/auth/huawei/login 华为账号登录    { authCode, idToken } -> LoginResult
 *   POST   /api/v1/auth/logout       退出登录
 *   DELETE /api/v1/account           注销账号
 *   GET    /api/v1/user/profile      用户信息        -> UserInfo
 *   POST   /api/v1/user/location/resolve 省份归属    -> ProvinceResolveResult
 *   POST   /api/v1/score/sync        批量同步点赞    { batches }
 *   GET    /api/v1/leaderboard/personal?page= 个人榜 -> LeaderboardResponse
 *   GET    /api/v1/leaderboard/province?page= 省榜   -> LeaderboardResponse
 *   POST   /api/v1/feedback          意见反馈        { content, contact }
 */
export class Api {

  static async sendSmsCode(phone: string): Promise<void> {
    if (AppConstants.USE_MOCK) {
      await Api.delay(300);
      return;
    }
    await HttpClient.post<Object>('/api/v1/auth/sms', { 'phone': phone } as Record<string, string>);
  }

  static async login(phone: string, code: string): Promise<LoginResult> {
    if (AppConstants.USE_MOCK) {
      await Api.delay(500);
      const result: LoginResult = new LoginResult();
      const cached: UserInfo | undefined = await Prefs.loadUser();
      result.token = `mock-token-${Date.now()}`;
      result.user = cached !== undefined ? cached : new UserInfo();
      result.user.userId = `debug_${phone}`;
      result.user.nickname = result.user.nickname.length > 0 ? result.user.nickname : `用户${phone.slice(-4)}`;
      result.user.phone = phone;
      result.user.loginType = LoginType.PHONE_DEBUG;
      HttpClient.setToken(result.token);
      return result;
    }
    const result = await HttpClient.post<LoginResult>('/api/v1/auth/login',
      { 'phone': phone, 'code': code } as Record<string, string>);
    HttpClient.setToken(result.token);
    return result;
  }

  static async loginWithHuawei(authCode: string, idToken: string): Promise<LoginResult> {
    if (!AppConstants.HUAWEI_AUTH_SERVER_READY) {
      throw new Error('华为账号服务端尚未接入');
    }
    if (AppConstants.USE_MOCK) {
      await Api.delay(400);
      const result: LoginResult = new LoginResult();
      result.token = `huawei-mock-token-${Date.now()}-${authCode.length}`;
      result.user.userId = `hw_${Date.now()}`;
      result.user.nickname = '华为用户';
      result.user.loginType = LoginType.HUAWEI;
      HttpClient.setToken(result.token);
      return result;
    }
    const payload: HuaweiLoginPayload = new HuaweiLoginPayload();
    payload.authCode = authCode;
    payload.idToken = idToken;
    const result = await HttpClient.post<LoginResult>('/api/v1/auth/huawei/login', payload);
    HttpClient.setToken(result.token);
    return result;
  }

  static async logout(): Promise<void> {
    if (!AppConstants.USE_MOCK) {
      await HttpClient.post<Object>('/api/v1/auth/logout');
    }
    HttpClient.setToken('');
  }

  static async deleteAccount(): Promise<void> {
    if (!AppConstants.USE_MOCK) {
      await HttpClient.del<Object>('/api/v1/account');
    }
    HttpClient.setToken('');
  }

  static async getUserProfile(): Promise<UserInfo> {
    if (AppConstants.USE_MOCK) {
      const user: UserInfo | undefined = await Prefs.loadUser();
      if (user !== undefined) {
        return user;
      }
      return new UserInfo();
    }
    return HttpClient.get<UserInfo>('/api/v1/user/profile');
  }

  static async resolveProvince(result: ProvinceResolveResult): Promise<ProvinceResolveResult> {
    if (AppConstants.USE_MOCK) {
      await Api.delay(180);
      return result;
    }
    const payload: ProvinceResolveResult = new ProvinceResolveResult();
    payload.provinceCode = result.provinceCode;
    payload.provinceName = result.provinceName;
    payload.latitude = result.latitude;
    payload.longitude = result.longitude;
    return HttpClient.post<ProvinceResolveResult>('/api/v1/user/location/resolve', payload);
  }

  static async submitFeedback(content: string, contact: string): Promise<void> {
    if (AppConstants.USE_MOCK) {
      await Api.delay(300);
      return;
    }
    await HttpClient.post<Object>('/api/v1/feedback',
      { 'content': content, 'contact': contact } as Record<string, string>);
  }

  static async syncScore(batches: ScoreSyncBatch[]): Promise<SyncSummary> {
    if (AppConstants.USE_MOCK) {
      await Api.delay(240);
      const summary: SyncSummary = new SyncSummary();
      const user: UserInfo = await Api.getUserProfile();
      const personalAccepted: number = batches.reduce((acc: number, item: ScoreSyncBatch) => {
        return acc + item.deltaCount;
      }, 0);
      const provinceAccepted: number = batches.reduce((acc: number, item: ScoreSyncBatch) => {
        if (item.eligibleForProvinceRank && item.provinceCode === user.provinceCode) {
          return acc + item.deltaCount;
        }
        return acc;
      }, 0);
      user.totalCount += personalAccepted;
      user.todayCount += personalAccepted;
      user.provinceTodayCount += provinceAccepted;
      user.lastSyncAt = Api.nowText();
      await Prefs.saveUser(user);
      summary.acceptedCount = personalAccepted;
      summary.totalCount = user.totalCount;
      summary.todayCount = user.todayCount;
      summary.provinceTodayCount = user.provinceTodayCount;
      summary.lastSyncAt = user.lastSyncAt;
      return summary;
    }
    const payload: ScoreSyncPayload = new ScoreSyncPayload();
    payload.batches = batches;
    return HttpClient.post<SyncSummary>('/api/v1/score/sync', payload);
  }

  static async getLeaderboard(kind: LeaderboardKind, page: number, provinceName: string): Promise<LeaderboardResponse> {
    if (AppConstants.USE_MOCK) {
      await Api.delay(260);
      return kind === LeaderboardKind.PERSONAL ? Api.mockPersonalLeaderboard(page) : Api.mockProvinceLeaderboard(page, provinceName);
    }
    const path = kind === LeaderboardKind.PERSONAL
      ? `/api/v1/leaderboard/personal?page=${page}`
      : `/api/v1/leaderboard/province?page=${page}`;
    return HttpClient.get<LeaderboardResponse>(path);
  }

  // ---------- Mock ----------

  private static async mockPersonalLeaderboard(page: number): Promise<LeaderboardResponse> {
    const data: LeaderboardResponse = new LeaderboardResponse();
    const me: UserInfo | undefined = await Prefs.loadUser();
    const mine: LeaderboardMine = new LeaderboardMine();
    const myScore: number = me !== undefined ? me.todayCount : 0;
    mine.rank = myScore > 0 ? Math.max(8, 180 - myScore) : 0;
    mine.score = myScore;
    data.mine = mine;
    const names: string[] = ['闪电阿赞', '热梗火箭队', '连击王', '玛丽三连冠', '冰雹特效师',
      '动作派', '轻赞冲锋队', '拍桌异议', '笑声制造机', '飞天大拇指'];
    const pageSize: number = 10;
    for (let i = 0; i < pageSize; i++) {
      const item: LeaderboardItem = new LeaderboardItem();
      item.rank = (page - 1) * pageSize + i + 1;
      item.displayName = names[i % names.length];
      item.score = Math.max(20, 880 - item.rank * 37);
      item.avatar = `${['😎', '🚀', '🔥', '🎯', '🍄'][i % 5]}`;
      data.list.push(item);
    }
    data.hasMore = page < 3;
    data.updatedAt = Api.nowText();
    return data;
  }

  private static async mockProvinceLeaderboard(page: number, provinceName: string): Promise<LeaderboardResponse> {
    const data: LeaderboardResponse = new LeaderboardResponse();
    const me: UserInfo | undefined = await Prefs.loadUser();
    const mine: LeaderboardMine = new LeaderboardMine();
    mine.rank = me !== undefined && me.locationEligible && me.provinceTodayCount > 0 ? Math.max(3, 40 - me.provinceTodayCount) : 0;
    mine.score = me !== undefined ? me.provinceTodayCount : 0;
    mine.provinceName = provinceName;
    data.mine = mine;
    const provinces: string[] = ['广东省', '浙江省', '江苏省', '四川省', '山东省',
      '河南省', '湖北省', '福建省', '湖南省', '陕西省'];
    const pageSize: number = 10;
    for (let i = 0; i < pageSize; i++) {
      const item: LeaderboardItem = new LeaderboardItem();
      item.rank = (page - 1) * pageSize + i + 1;
      item.displayName = provinces[i % provinces.length];
      item.provinceName = item.displayName;
      item.score = Math.max(30, 1680 - item.rank * 71);
      item.avatar = `${['🛡️', '⚡', '🌊', '🧨', '🎉'][i % 5]}`;
      data.list.push(item);
    }
    data.hasMore = page < 2;
    data.updatedAt = Api.nowText();
    return data;
  }

  private static delay(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(resolve, ms);
    });
  }

  private static nowText(): string {
    const now = new Date();
    const month = now.getMonth() + 1;
    const day = now.getDate();
    const hour = now.getHours();
    const minute = now.getMinutes();
    const mm = minute < 10 ? `0${minute}` : `${minute}`;
    return `${month}/${day} ${hour}:${mm}`;
  }
}
