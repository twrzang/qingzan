import { abilityAccessCtrl, bundleManager, common, Permissions } from '@kit.AbilityKit';
import { geoLocationManager } from '@kit.LocationKit';
import {
  AppState, LocationAuthStatus, ProvinceResolveResult, UserInfo
} from '../model/Models';
import { Prefs } from '../utils/Prefs';
import { Api } from '../api/Api';

export class LocationService {
  private static readonly LOCATION_PERMISSION: Permissions = 'ohos.permission.APPROXIMATELY_LOCATION';

  static async hydrate(appState: AppState): Promise<void> {
    appState.locationAuthStatus = await Prefs.loadLocationAuthStatus();
    const user: UserInfo | undefined = await Prefs.loadUser();
    if (user !== undefined) {
      appState.provinceCode = user.provinceCode;
      appState.provinceName = user.provinceName;
      appState.locationEligible = user.locationEligible;
      appState.provinceEligibleSince = user.provinceEligibleSince;
      appState.provinceTodayCount = user.provinceTodayCount;
    }
  }

  /**
   * 刷新权限状态。FAILED / SWITCH_OFF 是定位「结果」状态，不代表用户拒绝过授权：
   * 未授权时只有此前明确记录过 DENIED 才维持 DENIED，其余一律回到 NOT_DETERMINED，
   * 保证后续走 requestPermissionsFromUser 弹系统授权框，而不是误入设置弹窗死路。
   */
  static async refreshPermissionStatus(appState: AppState): Promise<LocationAuthStatus> {
    try {
      const savedStatus = await Prefs.loadLocationAuthStatus();
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
      const atManager = abilityAccessCtrl.createAtManager();
      const grant = atManager.checkAccessTokenSync(info.appInfo.accessTokenId, LocationService.LOCATION_PERMISSION);
      let nextStatus: LocationAuthStatus;
      if (grant === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) {
        nextStatus = geoLocationManager.isLocationEnabled()
          ? LocationAuthStatus.GRANTED
          : LocationAuthStatus.SWITCH_OFF;
      } else {
        nextStatus = savedStatus === LocationAuthStatus.DENIED
          ? LocationAuthStatus.DENIED
          : LocationAuthStatus.NOT_DETERMINED;
      }
      appState.locationAuthStatus = nextStatus;
      await Prefs.saveLocationAuthStatus(nextStatus);
      return nextStatus;
    } catch (_) {
      appState.locationAuthStatus = LocationAuthStatus.UNKNOWN;
      return LocationAuthStatus.UNKNOWN;
    }
  }

  static async ensureProvince(context: common.UIAbilityContext, appState: AppState): Promise<boolean> {
    try {
      let status = await LocationService.refreshPermissionStatus(appState);
      if (status === LocationAuthStatus.SWITCH_OFF) {
        return false;
      }
      if (status !== LocationAuthStatus.GRANTED) {
        // 未授权（含 DENIED）统一先走系统授权框；系统已不再弹框时 requestPermission 内部会转设置弹窗
        status = await LocationService.requestPermission(context, appState);
      }
      if (status !== LocationAuthStatus.GRANTED) {
        appState.locationEligible = false;
        return false;
      }
      if (!geoLocationManager.isLocationEnabled()) {
        appState.locationAuthStatus = LocationAuthStatus.SWITCH_OFF;
        await Prefs.saveLocationAuthStatus(LocationAuthStatus.SWITCH_OFF);
        return false;
      }
      const resolved = await LocationService.resolveCurrentProvince();
      if (resolved.provinceCode.length === 0) {
        appState.locationAuthStatus = LocationAuthStatus.FAILED;
        await Prefs.saveLocationAuthStatus(LocationAuthStatus.FAILED);
        return false;
      }
      const user: UserInfo | undefined = await Prefs.loadUser();
      if (user === undefined) {
        return false;
      }
      const provinceChanged: boolean = user.provinceCode.length > 0 && user.provinceCode !== resolved.provinceCode;
      user.provinceCode = resolved.provinceCode;
      user.provinceName = resolved.provinceName;
      user.locationEligible = true;
      if (user.provinceEligibleSince.length === 0 || provinceChanged) {
        user.provinceEligibleSince = LocationService.nowText();
      }
      if (provinceChanged) {
        user.provinceTodayCount = 0;
      }
      const savedUser: UserInfo = await Api.resolveProvince(resolved);
      user.provinceCode = savedUser.provinceCode;
      user.provinceName = savedUser.provinceName;
      user.locationEligible = savedUser.locationEligible;
      user.provinceEligibleSince = savedUser.provinceEligibleSince;
      user.provinceTodayCount = savedUser.provinceTodayCount;
      user.totalCount = savedUser.totalCount;
      user.todayCount = savedUser.todayCount;
      user.lastSyncAt = savedUser.lastSyncAt;
      await Prefs.saveUser(user);
      await Prefs.saveLocationAuthStatus(LocationAuthStatus.GRANTED);
      appState.locationAuthStatus = LocationAuthStatus.GRANTED;
      appState.provinceCode = user.provinceCode;
      appState.provinceName = user.provinceName;
      appState.locationEligible = user.locationEligible;
      appState.provinceEligibleSince = user.provinceEligibleSince;
      appState.provinceTodayCount = user.provinceTodayCount;
      appState.totalCount = user.totalCount;
      appState.todayCount = user.todayCount;
      appState.lastSyncAt = user.lastSyncAt;
      // 计数已变（省榜激活/服务端回填），bump 版本号让 HomeView 刷新展示快照
      AppStorage.setOrCreate('profileTick', Date.now());
      return true;
    } catch (_) {
      appState.locationEligible = false;
      appState.locationAuthStatus = LocationAuthStatus.FAILED;
      await Prefs.saveLocationAuthStatus(LocationAuthStatus.FAILED);
      return false;
    }
  }

  private static async requestPermission(context: common.UIAbilityContext, appState: AppState): Promise<LocationAuthStatus> {
    const atManager = abilityAccessCtrl.createAtManager();
    const result = await atManager.requestPermissionsFromUser(context, [LocationService.LOCATION_PERMISSION]);
    if (result.authResults.length > 0 && result.authResults[0] === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) {
      appState.locationAuthStatus = LocationAuthStatus.GRANTED;
      await Prefs.saveLocationAuthStatus(LocationAuthStatus.GRANTED);
      return LocationAuthStatus.GRANTED;
    }
    // 未授权且系统没弹框 = 用户此前已明确拒绝，此时才允许调 requestPermissionOnSetting（其前置条件）
    const shownList = result.dialogShownResults;
    const dialogShown: boolean = shownList !== undefined && shownList.length > 0 && shownList[0] === true;
    if (!dialogShown) {
      return LocationService.openPermissionSetting(context, appState);
    }
    appState.locationAuthStatus = LocationAuthStatus.DENIED;
    await Prefs.saveLocationAuthStatus(LocationAuthStatus.DENIED);
    return LocationAuthStatus.DENIED;
  }

  private static async openPermissionSetting(context: common.UIAbilityContext, appState: AppState): Promise<LocationAuthStatus> {
    const atManager = abilityAccessCtrl.createAtManager();
    try {
      const result = await atManager.requestPermissionOnSetting(context, [LocationService.LOCATION_PERMISSION]);
      if (result.length > 0 && result[0] === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) {
        appState.locationAuthStatus = LocationAuthStatus.GRANTED;
        await Prefs.saveLocationAuthStatus(LocationAuthStatus.GRANTED);
        return LocationAuthStatus.GRANTED;
      }
    } catch (_) {
    }
    appState.locationAuthStatus = LocationAuthStatus.DENIED;
    await Prefs.saveLocationAuthStatus(LocationAuthStatus.DENIED);
    return LocationAuthStatus.DENIED;
  }

  private static async resolveCurrentProvince(): Promise<ProvinceResolveResult> {
    const resolved: ProvinceResolveResult = new ProvinceResolveResult();
    const request: geoLocationManager.SingleLocationRequest = {
      locatingTimeoutMs: 8000,
      locatingPriority: geoLocationManager.LocatingPriority.PRIORITY_LOCATING_SPEED
    };
    const location = await geoLocationManager.getCurrentLocation(request);
    resolved.latitude = location.latitude;
    resolved.longitude = location.longitude;
    if (!geoLocationManager.isGeocoderAvailable()) {
      // 逆地理编码服务不可用（常见于模拟器）：省份留空，由调用方按 FAILED 处理
      return resolved;
    }
    const reverseRequest: geoLocationManager.ReverseGeoCodeRequest = {
      latitude: location.latitude,
      longitude: location.longitude,
      maxItems: 1
    };
    const addresses = await geoLocationManager.getAddressesFromLocation(reverseRequest);
    if (addresses.length > 0) {
      const area = addresses[0].administrativeArea;
      if (area !== undefined) {
        resolved.provinceName = area;
        resolved.provinceCode = LocationService.normalizeProvinceCode(area);
      }
    }
    return resolved;
  }

  private static normalizeProvinceCode(name: string): string {
    return name.trim().replace(new RegExp('\\s+', 'g'), '');
  }

  private static nowText(): string {
    const now = new Date();
    return `${now.getFullYear()}-${now.getMonth() + 1}-${now.getDate()} ${now.getHours()}:${now.getMinutes()}`;
  }
}
