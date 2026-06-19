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

  static async refreshPermissionStatus(appState: AppState): Promise<LocationAuthStatus> {
    try {
      const savedStatus = await Prefs.loadLocationAuthStatus();
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
      const atManager = abilityAccessCtrl.createAtManager();
      const grant = atManager.checkAccessTokenSync(info.appInfo.accessTokenId, LocationService.LOCATION_PERMISSION);
      let nextStatus: LocationAuthStatus = LocationAuthStatus.UNKNOWN;
      if (grant === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) {
        nextStatus = LocationAuthStatus.GRANTED;
      } else if (savedStatus === LocationAuthStatus.NOT_DETERMINED || savedStatus === LocationAuthStatus.UNKNOWN) {
        nextStatus = LocationAuthStatus.NOT_DETERMINED;
      } else {
        nextStatus = LocationAuthStatus.DENIED;
      }
      if (nextStatus === LocationAuthStatus.GRANTED && !geoLocationManager.isLocationEnabled()) {
        nextStatus = LocationAuthStatus.SWITCH_OFF;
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
    let status = await LocationService.refreshPermissionStatus(appState);
    if (status === LocationAuthStatus.NOT_DETERMINED || status === LocationAuthStatus.UNKNOWN) {
      status = await LocationService.requestPermission(context, appState);
    } else if (status === LocationAuthStatus.DENIED) {
      status = await LocationService.openPermissionSetting(context, appState);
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
    const validated: ProvinceResolveResult = await Api.resolveProvince(resolved);
    if (validated.provinceCode.length > 0) {
      user.provinceCode = validated.provinceCode;
      user.provinceName = validated.provinceName;
    }
    await Prefs.saveUser(user);
    await Prefs.saveLocationAuthStatus(LocationAuthStatus.GRANTED);
    appState.locationAuthStatus = LocationAuthStatus.GRANTED;
    appState.provinceCode = user.provinceCode;
    appState.provinceName = user.provinceName;
    appState.locationEligible = true;
    appState.provinceEligibleSince = user.provinceEligibleSince;
    if (provinceChanged) {
      appState.provinceTodayCount = 0;
    }
    return true;
  }

  private static async requestPermission(context: common.UIAbilityContext, appState: AppState): Promise<LocationAuthStatus> {
    const atManager = abilityAccessCtrl.createAtManager();
    const result = await atManager.requestPermissionsFromUser(context, [LocationService.LOCATION_PERMISSION]);
    if (result.authResults.length > 0 && result.authResults[0] === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) {
      appState.locationAuthStatus = LocationAuthStatus.GRANTED;
      await Prefs.saveLocationAuthStatus(LocationAuthStatus.GRANTED);
      return LocationAuthStatus.GRANTED;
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
    return name.trim().replace(/\s+/g, '');
  }

  private static nowText(): string {
    const now = new Date();
    return `${now.getFullYear()}-${now.getMonth() + 1}-${now.getDate()} ${now.getHours()}:${now.getMinutes()}`;
  }
}
