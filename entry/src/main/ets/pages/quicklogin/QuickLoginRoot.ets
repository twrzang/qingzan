import { authentication } from '@kit.AccountKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { QuickLoginPage } from './QuickLoginPage';

enum QuickLoginPrefetchErrorCode {
  CERTIFICATE_ERROR = 1001500001,
  NOT_SUPPORTED = 1001500003,
  REQUEST_REFUSE = 1001500002,
  LOGIN_OUT = 1001502001,
  NETWORK_ERROR = 1001502005,
  INTERNAL_ERROR = 1001502009,
  USER_CANCEL = 1001502012,
  SCOPE_NOT_GRANTED = 1001502014,
  SYSTEM_SERVICE = 12300001
}

@Component
export struct QuickLoginRoot {
  @Consume('navStack') navStack: NavPathStack;
  @State anonymousPhone: string = '';
  @State isLoading: boolean = true;
  @State errorMessage: string = '';
  // 预取号失败原因是「设备未登录华为账号」时为 true：此时展示「登录华为账号」入口，
  // 在 App 内拉起系统账号登录页（可输账号密码），免去用户去系统设置的绕路
  @State needHuaweiLogin: boolean = false;
  private huaweiLoginBusy: boolean = false;
  private requestId: number = 0;
  private readonly logTag: string = 'QuickLoginRoot';
  private readonly domainId: number = 0x0000;

  aboutToAppear(): void {
    this.prefetchAnonymousPhone();
  }

  private prefetchAnonymousPhone(): void {
    this.requestId += 1;
    const currentRequestId: number = this.requestId;
    this.isLoading = true;
    this.errorMessage = '';
    this.needHuaweiLogin = false;

    setTimeout(() => {
      if (this.isLoading && currentRequestId === this.requestId) {
        this.requestId += 1;
        this.isLoading = false;
        this.errorMessage = '获取账号信息超时，请检查网络后重试';
      }
    }, 5000);

    const authRequest: authentication.AuthorizationWithHuaweiIDRequest =
      new authentication.HuaweiIDProvider().createAuthorizationWithHuaweiIDRequest();
    authRequest.scopes = ['quickLoginAnonymousPhone'];
    authRequest.state = util.generateRandomUUID();
    authRequest.forceAuthorization = false;
    const controller: authentication.AuthenticationController = new authentication.AuthenticationController();

    controller.executeRequest(authRequest)
      .then((response: authentication.AuthorizationWithHuaweiIDResponse) => {
        if (currentRequestId !== this.requestId) {
          return;
        }
        const phone: string = response.data?.extraInfo?.quickLoginAnonymousPhone as string;
        this.isLoading = false;
        if (phone && phone.length > 0) {
          this.anonymousPhone = phone;
        } else {
          this.errorMessage = '当前华为账号没有可用于一键登录的手机号';
        }
      })
      .catch((error: BusinessError) => {
        if (currentRequestId !== this.requestId) {
          return;
        }
        this.isLoading = false;
        this.errorMessage = this.friendlyErrorMessage(error);
        this.needHuaweiLogin = error.code === QuickLoginPrefetchErrorCode.LOGIN_OUT;
        hilog.error(this.domainId, this.logTag,
          `Prefetch failed. errCode is ${error.code}, errMessage is ${error.message}`);
      });
  }

  // 在 App 内拉起系统级华为账号登录页（输账号密码），登录成功后重新预取号继续一键登录
  private loginHuaweiAccount(): void {
    if (this.huaweiLoginBusy) {
      return;
    }
    this.huaweiLoginBusy = true;
    const loginRequest: authentication.LoginWithHuaweiIDRequest =
      new authentication.HuaweiIDProvider().createLoginWithHuaweiIDRequest();
    loginRequest.forceLogin = true;
    loginRequest.state = util.generateRandomUUID();
    // ★ 必须带上下文构造 controller，否则 forceLogin=true 无处绘制、拉不起系统登录页（静默预取号不需要）
    const controller: authentication.AuthenticationController =
      new authentication.AuthenticationController(this.getUIContext().getHostContext());
    controller.executeRequest(loginRequest)
      .then(() => {
        this.huaweiLoginBusy = false;
        this.prefetchAnonymousPhone();
      })
      .catch((error: BusinessError) => {
        this.huaweiLoginBusy = false;
        hilog.error(this.domainId, this.logTag,
          `Huawei ID login failed. errCode is ${error.code}, errMessage is ${error.message}`);
        // 用户主动取消登录页则保持现状，不刷错误文案
        if (error.code !== QuickLoginPrefetchErrorCode.USER_CANCEL) {
          this.errorMessage = this.friendlyErrorMessage(error);
        }
      });
  }

  private friendlyErrorMessage(error: BusinessError): string {
    if (error.code === QuickLoginPrefetchErrorCode.LOGIN_OUT) {
      return '请先在系统设置中登录华为账号';
    }
    if (error.code === QuickLoginPrefetchErrorCode.NETWORK_ERROR) {
      return '网络连接异常，请检查网络后重试';
    }
    if (error.code === QuickLoginPrefetchErrorCode.NOT_SUPPORTED) {
      return '当前华为账号暂不支持一键登录';
    }
    if (error.code === QuickLoginPrefetchErrorCode.REQUEST_REFUSE) {
      return '请求过于频繁，请稍后重试';
    }
    if (error.code === QuickLoginPrefetchErrorCode.SCOPE_NOT_GRANTED ||
      error.code === QuickLoginPrefetchErrorCode.CERTIFICATE_ERROR) {
      return '一键登录服务暂不可用，请稍后重试';
    }
    if (error.code === QuickLoginPrefetchErrorCode.SYSTEM_SERVICE ||
      error.code === QuickLoginPrefetchErrorCode.INTERNAL_ERROR) {
      return '华为账号服务暂不可用，请稍后重试';
    }
    return '暂时无法获取华为账号信息，请稍后重试';
  }

  build() {
    NavDestination() {
      if (this.anonymousPhone.length > 0) {
        QuickLoginPage({
          anonymousPhone: this.anonymousPhone
        })
      } else {
        Column() {
          Image($r('app.media.start_icon'))
            .width(56)
            .height(56)
            .draggable(false)

          Text($r('app.string.app_name'))
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('sys.color.ohos_id_color_text_primary'))
            .margin({ top: 16 })

          if (this.isLoading) {
            LoadingProgress()
              .width(32)
              .height(32)
              .color('#CE0E2D')
              .margin({ top: 56 })
            Text('正在获取华为账号信息…')
              .fontSize(14)
              .fontColor($r('sys.color.ohos_id_color_text_secondary'))
              .margin({ top: 16 })
          } else {
            Text(this.errorMessage)
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('sys.color.ohos_id_color_text_primary'))
              .textAlign(TextAlign.Center)
              .margin({ top: 56, left: 24, right: 24 })

            Text(this.needHuaweiLogin
              ? '可直接在本页登录华为账号，登录后自动继续一键登录'
              : '请确认设备已登录华为账号，并保持网络连接正常')
              .fontSize(13)
              .fontColor($r('sys.color.ohos_id_color_text_secondary'))
              .textAlign(TextAlign.Center)
              .margin({ top: 10, left: 24, right: 24 })

            if (this.needHuaweiLogin) {
              Button('登录华为账号')
                .width('100%')
                .height(48)
                .fontColor(Color.White)
                .backgroundColor('#CE0E2D')
                .margin({ top: 40 })
                .onClick(() => {
                  this.loginHuaweiAccount();
                })
              Button('重新获取')
                .width('100%')
                .height(48)
                .fontColor($r('sys.color.ohos_id_color_text_primary'))
                .backgroundColor(Color.Transparent)
                .margin({ top: 12 })
                .onClick(() => {
                  this.prefetchAnonymousPhone();
                })
            } else {
              Button('重新获取')
                .width('100%')
                .height(48)
                .fontColor(Color.White)
                .backgroundColor('#CE0E2D')
                .margin({ top: 40 })
                .onClick(() => {
                  this.prefetchAnonymousPhone();
                })
            }
          }
        }
        .width('100%')
        .height('100%')
        .padding({ left: 24, right: 24, top: 112, bottom: 32 })
        .alignItems(HorizontalAlign.Center)
        .backgroundColor($r('sys.color.ohos_id_color_background'))
      }
    }
    .hideTitleBar(true)
    .onBackPressed(() => {
      this.navStack.pop();
      return true;
    })
  }
}
