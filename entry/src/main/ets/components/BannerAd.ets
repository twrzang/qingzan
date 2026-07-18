import { abilityAccessCtrl, common, PermissionRequestResult } from '@kit.AbilityKit';
import { advertising, AutoAdComponent, identifier } from '@kit.AdsKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

@Component
export struct BannerAd {
  @State visibilityState: Visibility = Visibility.None;

  // 华为官方测试广告位，正式发布前替换为鲸鸿动能平台申请的正式广告位ID。
  private adRequestParams: advertising.AdRequestParams = {
    adId: 'testw6vs28auh3',
    adType: 8,
    adWidth: 360,
    adHeight: 57
  };
  private adOptions: advertising.AdOptions = {};
  private adDisplayOptions: advertising.AdDisplayOptions = {
    refreshTime: 30000
  };
  private ratio: number = 360 / 57;
  private context: common.UIAbilityContext =
    this.getUIContext().getHostContext() as common.UIAbilityContext;

  async aboutToAppear(): Promise<void> {
    this.adRequestParams.oaid = await requestOAID(this.context);
    this.visibilityState = Visibility.Visible;
  }

  build() {
    Row() {
      AutoAdComponent({
        adParam: this.adRequestParams,
        adOptions: this.adOptions,
        displayOptions: this.adDisplayOptions,
        interactionListener: {
          onStatusChanged: (status: string, ad: advertising.Advertisement, data: string) => {
            switch (status) {
              case 'onAdOpen':
                hilog.info(0x0000, 'QingZan', 'Banner ad opened');
                break;
              case 'onAdClick':
                hilog.info(0x0000, 'QingZan', 'Banner ad clicked');
                break;
              case 'onAdClose':
                hilog.info(0x0000, 'QingZan', `Banner ad closed: ${data}`);
                this.visibilityState = Visibility.None;
                break;
              case 'onAdLoad':
                hilog.info(0x0000, 'QingZan', 'Banner ad loaded');
                break;
              case 'onAdFail':
                hilog.error(0x0000, 'QingZan', `Banner ad failed: ${data}`);
                this.visibilityState = Visibility.None;
                break;
            }
          }
        }
      })
    }
    .width('100%')
    .aspectRatio(this.ratio)
    .visibility(this.visibilityState);
  }
}

async function requestOAID(context: common.UIAbilityContext): Promise<string | undefined> {
  let isPermissionGranted: boolean = false;
  try {
    const atManager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
    const result: PermissionRequestResult = await atManager.requestPermissionsFromUser(
      context, ['ohos.permission.APP_TRACKING_CONSENT']);
    isPermissionGranted = result.authResults.length > 0 &&
      result.authResults[0] === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
  } catch (err) {
    hilog.error(0x0000, 'QingZan', `Failed to request ad tracking permission: ${err.code}, ${err.message}`);
  }

  if (!isPermissionGranted) {
    hilog.info(0x0000, 'QingZan', 'Ad tracking permission not granted; requesting a non-personalized ad');
    return undefined;
  }

  try {
    const oaid: string = await identifier.getOAID();
    return oaid;
  } catch (err) {
    hilog.error(0x0000, 'QingZan', `Failed to get OAID: ${err.code}, ${err.message}`);
    return undefined;
  }
}
