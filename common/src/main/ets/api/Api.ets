import { AppConstants } from '../constants/AppConstants';
import { HttpClient } from './HttpClient';
import {
  LeaderboardKind, LeaderboardResponse, LoginResult, LoginType, ProvinceResolveResult, ScoreSyncBatch, SyncSummary,
  UserInfo
} from '../model/Models';
import { Prefs } from '../utils/Prefs';

class ScoreSyncPayload {
  batches: ScoreSyncPayloadBatch[] = [];
}

class ScoreSyncPayloadBatch {
  clientBatchId: string = '';
  bizDate: string = '';
  deltaCount: number = 0;
  eligibleForProvinceRank: boolean = false;
  provinceCode: string = '';
  provinceName: string = '';
  createdAt: string = '';
}

class HuaweiLoginPayload {
  authCode: string = '';
  idToken: string = '';
  unionID: string = '';
  openID: string = '';
}

class ProfileUpdatePayload {
  nickname: string = '';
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
 *   POST   /api/v1/user/profile      更新用户资料     { nickname } -> UserInfo
 *   POST   /api/v1/user/location/resolve 省份归属    -> UserInfo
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

  static async loginWithHuawei(authCode: string, idToken: string, unionID: string, openID: string): Promise<LoginResult> {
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
    payload.unionID = unionID;
    payload.openID = openID;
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

  static async updateNickname(nickname: string): Promise<UserInfo> {
    const payload: ProfileUpdatePayload = new ProfileUpdatePayload();
    payload.nickname = nickname;
    if (AppConstants.USE_MOCK) {
      const user: UserInfo | undefined = await Prefs.loadUser();
      if (user === undefined) {
        return new UserInfo();
      }
      user.nickname = nickname;
      await Prefs.saveUser(user);
      return user;
    }
    return HttpClient.post<UserInfo>('/api/v1/user/profile', payload);
  }

  static async resolveProvince(result: ProvinceResolveResult): Promise<UserInfo> {
    if (AppConstants.USE_MOCK) {
      await Api.delay(180);
      const user: UserInfo | undefined = await Prefs.loadUser();
      const nextUser: UserInfo = user !== undefined ? user : new UserInfo();
      const provinceChanged: boolean = nextUser.provinceCode.length > 0 && nextUser.provinceCode !== result.provinceCode;
      nextUser.provinceCode = result.provinceCode;
      nextUser.provinceName = result.provinceName;
      nextUser.locationEligible = true;
      if (nextUser.provinceEligibleSince.length === 0 || provinceChanged) {
        nextUser.provinceEligibleSince = Api.nowText();
      }
      if (provinceChanged) {
        nextUser.provinceTodayCount = 0;
      }
      await Prefs.saveUser(nextUser);
      return nextUser;
    }
    const payload: ProvinceResolveResult = new ProvinceResolveResult();
    payload.provinceCode = result.provinceCode;
    payload.provinceName = result.provinceName;
    payload.latitude = result.latitude;
    payload.longitude = result.longitude;
    return HttpClient.post<UserInfo>('/api/v1/user/location/resolve', payload);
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
    payload.batches = batches.map((batch: ScoreSyncBatch) => {
      const item: ScoreSyncPayloadBatch = new ScoreSyncPayloadBatch();
      item.clientBatchId = batch.clientBatchId;
      item.bizDate = batch.bizDate;
      item.deltaCount = batch.deltaCount;
      item.eligibleForProvinceRank = batch.eligibleForProvinceRank;
      item.provinceCode = batch.provinceCode;
      item.provinceName = batch.provinceName;
      item.createdAt = batch.createdAt;
      return item;
    });
    return HttpClient.post<SyncSummary>('/api/v1/score/sync', payload);
  }

  static async getLeaderboard(kind: LeaderboardKind, page: number): Promise<LeaderboardResponse> {
    if (AppConstants.USE_MOCK) {
      return new LeaderboardResponse();
    }
    const path = kind === LeaderboardKind.PERSONAL
      ? `/api/v1/leaderboard/personal?page=${page}`
      : `/api/v1/leaderboard/province?page=${page}`;
    return HttpClient.get<LeaderboardResponse>(path);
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
