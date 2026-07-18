import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { AppSettings, LocationAuthStatus, ScoreSyncBatch, UserInfo } from '../model/Models';

/**
 * 偏好持久化：应用设置 / 登录态 / 今日点赞计数。
 */
export class Prefs {
  private static readonly STORE = 'qingzan_store';
  private static readonly KEY_SETTINGS = 'app_settings';
  private static readonly KEY_TOKEN = 'token';
  private static readonly KEY_USER = 'user_info';
  private static readonly KEY_COUNT_PREFIX = 'count_';
  private static readonly KEY_GUEST_COUNT_PREFIX = 'guest_count_';
  private static readonly KEY_PENDING_BATCHES = 'pending_score_batches';
  private static readonly KEY_LAST_SYNC_AT = 'last_sync_at';
  private static readonly KEY_LOCATION_AUTH_STATUS = 'location_auth_status';
  private static readonly KEY_PRIVACY_CONSENT_ACCEPTED = 'privacy_consent_accepted';

  private static store: preferences.Preferences | undefined = undefined;

  static async init(context: common.UIAbilityContext): Promise<void> {
    if (Prefs.store === undefined) {
      Prefs.store = await preferences.getPreferences(context, Prefs.STORE);
    }
  }

  static async loadSettings(): Promise<AppSettings> {
    const fallback = new AppSettings();
    if (Prefs.store === undefined) {
      return fallback;
    }
    const raw = await Prefs.store.get(Prefs.KEY_SETTINGS, '') as string;
    if (raw.length === 0) {
      return fallback;
    }
    return JSON.parse(raw) as AppSettings;
  }

  static async saveSettings(settings: AppSettings): Promise<void> {
    if (Prefs.store === undefined) {
      return;
    }
    await Prefs.store.put(Prefs.KEY_SETTINGS, JSON.stringify(settings));
    await Prefs.store.flush();
  }

  static async loadToken(): Promise<string> {
    if (Prefs.store === undefined) {
      return '';
    }
    return await Prefs.store.get(Prefs.KEY_TOKEN, '') as string;
  }

  static async saveToken(token: string): Promise<void> {
    if (Prefs.store === undefined) {
      return;
    }
    await Prefs.store.put(Prefs.KEY_TOKEN, token);
    await Prefs.store.flush();
  }

  static async loadUser(): Promise<UserInfo | undefined> {
    if (Prefs.store === undefined) {
      return undefined;
    }
    const raw = await Prefs.store.get(Prefs.KEY_USER, '') as string;
    if (raw.length === 0) {
      return undefined;
    }
    return JSON.parse(raw) as UserInfo;
  }

  static async saveUser(user: UserInfo | undefined): Promise<void> {
    if (Prefs.store === undefined) {
      return;
    }
    await Prefs.store.put(Prefs.KEY_USER, user === undefined ? '' : JSON.stringify(user));
    await Prefs.store.flush();
  }

  /** 今日触发计数（按日期分 key，跨天自动归零） */
  static async loadTodayCount(): Promise<number> {
    if (Prefs.store === undefined) {
      return 0;
    }
    return await Prefs.store.get(Prefs.KEY_COUNT_PREFIX + Prefs.today(), 0) as number;
  }

  static async saveTodayCount(count: number): Promise<void> {
    if (Prefs.store === undefined) {
      return;
    }
    await Prefs.store.put(Prefs.KEY_COUNT_PREFIX + Prefs.today(), count);
    await Prefs.store.flush();
  }

  /** 游客今日点赞（本机、仅未登录时计，按日分 key 自动跨天归零）。与账号今日隔离，登录后不并入账号。 */
  static async loadGuestTodayCount(): Promise<number> {
    if (Prefs.store === undefined) {
      return 0;
    }
    return await Prefs.store.get(Prefs.KEY_GUEST_COUNT_PREFIX + Prefs.today(), 0) as number;
  }

  static async saveGuestTodayCount(count: number): Promise<void> {
    if (Prefs.store === undefined) {
      return;
    }
    await Prefs.store.put(Prefs.KEY_GUEST_COUNT_PREFIX + Prefs.today(), count);
    await Prefs.store.flush();
  }

  static async loadPendingScoreBatches(): Promise<ScoreSyncBatch[]> {
    if (Prefs.store === undefined) {
      return [];
    }
    const raw = await Prefs.store.get(Prefs.KEY_PENDING_BATCHES, '') as string;
    if (raw.length === 0) {
      return [];
    }
    return JSON.parse(raw) as ScoreSyncBatch[];
  }

  static async savePendingScoreBatches(batches: ScoreSyncBatch[]): Promise<void> {
    if (Prefs.store === undefined) {
      return;
    }
    await Prefs.store.put(Prefs.KEY_PENDING_BATCHES, JSON.stringify(batches));
    await Prefs.store.flush();
  }

  static async loadLastSyncAt(): Promise<string> {
    if (Prefs.store === undefined) {
      return '';
    }
    return await Prefs.store.get(Prefs.KEY_LAST_SYNC_AT, '') as string;
  }

  static async saveLastSyncAt(value: string): Promise<void> {
    if (Prefs.store === undefined) {
      return;
    }
    await Prefs.store.put(Prefs.KEY_LAST_SYNC_AT, value);
    await Prefs.store.flush();
  }

  static async loadLocationAuthStatus(): Promise<LocationAuthStatus> {
    if (Prefs.store === undefined) {
      return LocationAuthStatus.UNKNOWN;
    }
    const raw = await Prefs.store.get(Prefs.KEY_LOCATION_AUTH_STATUS, LocationAuthStatus.UNKNOWN) as string;
    return raw as LocationAuthStatus;
  }

  static async saveLocationAuthStatus(status: LocationAuthStatus): Promise<void> {
    if (Prefs.store === undefined) {
      return;
    }
    await Prefs.store.put(Prefs.KEY_LOCATION_AUTH_STATUS, status);
    await Prefs.store.flush();
  }

  static async loadPrivacyConsentAccepted(): Promise<boolean> {
    if (Prefs.store === undefined) {
      return false;
    }
    return await Prefs.store.get(Prefs.KEY_PRIVACY_CONSENT_ACCEPTED, false) as boolean;
  }

  static async savePrivacyConsentAccepted(accepted: boolean): Promise<void> {
    if (Prefs.store === undefined) {
      return;
    }
    await Prefs.store.put(Prefs.KEY_PRIVACY_CONSENT_ACCEPTED, accepted);
    await Prefs.store.flush();
  }

  private static today(): string {
    const d = new Date();
    return `${d.getFullYear()}-${d.getMonth() + 1}-${d.getDate()}`;
  }
}
