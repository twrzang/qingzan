import { common } from '@kit.AbilityKit';
import { loginComponentManager, LoginWithHuaweiIDButton } from '@kit.AccountKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { connection } from '@kit.NetworkKit';
import { promptAction } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  Api, AppConstants, AppState, LocationAuthStatus, LocationService, LoginResult, Prefs, ScoreSyncService
} from 'common';

@Component
export struct QuickLoginPage {
  @Consume('navStack') navStack: NavPathStack;
  @Consume('appState') appState: AppState;
  @State anonymousPhone: string = '';
  @State isSelected: boolean = false;
  private readonly logTag: string = 'QuickLoginPage';
  private readonly domainId: number = 0x0000;
  private static readonly USER_AUTHENTICATION_PROTOCOL: string =
    'https://privacy.consumer.huawei.com/legal/id/authentication-terms.htm?code=CN&language=zh-CN';
  private static readonly USER_SERVICE_TAG: string = '用户服务协议';
  private static readonly PRIVACY_TAG: string = '隐私协议';
  private static readonly USER_AUTHENTICATION_TAG: string = '华为账号用户认证协议';
  private privacyText: loginComponentManager.PrivacyText[] = [{
    text: '已阅读并同意',
    type: loginComponentManager.TextType.PLAIN_TEXT
  }, {
    text: '《用户服务协议》',
    tag: QuickLoginPage.USER_SERVICE_TAG,
    type: loginComponentManager.TextType.RICH_TEXT
  }, {
    text: '《隐私协议》',
    tag: QuickLoginPage.PRIVACY_TAG,
    type: loginComponentManager.TextType.RICH_TEXT
  }, {
    text: '和',
    type: loginComponentManager.TextType.PLAIN_TEXT
  }, {
    text: '《华为账号用户认证协议》',
    tag: QuickLoginPage.USER_AUTHENTICATION_TAG,
    type: loginComponentManager.TextType.RICH_TEXT
  }, {
    text: '。',
    type: loginComponentManager.TextType.PLAIN_TEXT
  }];
  private controller: loginComponentManager.LoginWithHuaweiIDButtonController =
    new loginComponentManager.LoginWithHuaweiIDButtonController()
      /**
       * 用户同意协议前设置为NOT_ACCEPTED，同意后设置为ACCEPTED，
       * 才可以使用华为账号一键登录功能。
       */
      .setAgreementStatus(loginComponentManager.AgreementStatus.NOT_ACCEPTED)
      .onClickLoginWithHuaweiIDButton((error: BusinessError | undefined,
        response: loginComponentManager.HuaweiIDCredential) => {
        this.handleLoginWithHuaweiIDButton(error, response);
      })
      .onClickEvent((error: BusinessError, clickEvent: loginComponentManager.ClickEvent) => {
        if (error) {
          hilog.error(this.domainId, this.logTag,
            `onClickEvent error. errCode is ${error.code}, errMessage is ${error.message}`);
          return;
        }
        hilog.info(this.domainId, this.logTag, `onClickEvent clickEvent: ${clickEvent}`);
        this.controller.setEnabled(false);
      });
  private agreementDialog: CustomDialogController = new CustomDialogController({
    builder: AgreementDialog({
      privacyText: this.privacyText,
      cancel: () => {
        this.agreementDialog.close();
        this.controller.setAgreementStatus(loginComponentManager.AgreementStatus.NOT_ACCEPTED);
        this.controller.setEnabled(true);
      },
      confirm: () => {
        this.agreementDialog.close();
        this.isSelected = true;
        this.controller.setAgreementStatus(loginComponentManager.AgreementStatus.ACCEPTED);
        this.controller.continueLogin((error: BusinessError) => {
          if (error) {
            this.controller.setEnabled(true);
            hilog.error(this.domainId, this.logTag,
              `Failed to continue login. errCode is ${error.code}, errMessage is ${error.message}`);
          }
        });
      },
      clickHyperlinkText: (tag: string) => {
        this.agreementDialog.close();
        this.jumpToPrivacyWebView(tag);
      }
    }),
    autoCancel: false,
    alignment: DialogAlignment.Center
  });

  private hostContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private showToast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({
        message: message,
        duration: 2000
      });
    } catch (error) {
      const businessError = error as BusinessError;
      hilog.error(this.domainId, this.logTag,
        `showToast failed. errCode is ${businessError.code}, errMessage is ${businessError.message}`);
    }
  }

  private protocolUrl(tag: string): string {
    if (tag === QuickLoginPage.USER_SERVICE_TAG) {
      return AppConstants.AGREEMENT_URL;
    }
    if (tag === QuickLoginPage.PRIVACY_TAG) {
      return AppConstants.PRIVACY_URL;
    }
    return QuickLoginPage.USER_AUTHENTICATION_PROTOCOL;
  }

  // 协议页必须使用Router跳转，且路径与main_pages.json保持一致。
  private jumpToPrivacyWebView(tag: string): void {
    try {
      if (!connection.hasDefaultNetSync()) {
        this.showToast('服务或网络异常，请稍后重试');
        return;
      }
    } catch (error) {
      const businessError = error as BusinessError;
      hilog.error(this.domainId, this.logTag,
        `hasDefaultNetSync failed. errCode is ${businessError.code}, errMessage is ${businessError.message}`);
    }
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/quicklogin/WebPage',
      params: {
        url: this.protocolUrl(tag)
      }
    }, (error: BusinessError) => {
      if (error) {
        hilog.error(this.domainId, this.logTag,
          `Failed to open protocol. errCode is ${error.code}, errMessage is ${error.message}`);
      }
    });
  }

  private handleLoginWithHuaweiIDButton(error: BusinessError | undefined,
    response: loginComponentManager.HuaweiIDCredential): void {
    if (error) {
      this.handleLoginError(error);
      this.controller.setEnabled(true);
      return;
    }
    if (!this.isSelected) {
      this.agreementDialog.open();
      return;
    }
    if (!response || response.authorizationCode.length === 0) {
      this.showToast('未获取到华为授权码，请重试');
      this.controller.setEnabled(true);
      return;
    }
    this.completeBusinessLogin(response);
  }

  private handleLoginError(error: BusinessError): void {
    hilog.error(this.domainId, this.logTag,
      `Login failed. errCode is ${error.code}, errMessage is ${error.message}`);
    if (error.code === ErrorCode.ERROR_CODE_AGREEMENT_STATUS_NOT_ACCEPTED) {
      this.agreementDialog.open();
    } else if (error.code === ErrorCode.ERROR_CODE_NETWORK_ERROR) {
      this.showToast('网络未连接，请检查网络设置');
    } else if (error.code === ErrorCode.ERROR_CODE_LOGIN_OUT) {
      this.showToast('华为账号未登录，请重试');
    } else if (error.code === ErrorCode.ERROR_CODE_NOT_SUPPORTED) {
      this.showToast('当前账号暂不支持一键登录');
    } else if (error.code === ErrorCode.ERROR_CODE_PARAMETER_ERROR ||
      error.code === ErrorCode.ERROR_CODE_CLIENTID_ERROR) {
      this.showToast('登录配置异常，请稍后重试');
    } else if (error.code !== ErrorCode.ERROR_CODE_USER_CANCEL) {
      this.showToast('服务或网络异常，请稍后重试');
    }
  }

  private async completeBusinessLogin(credential: loginComponentManager.HuaweiIDCredential): Promise<void> {
    // ⚠️ 时序关键：onLogin 内部会发布 isLogin=true，而 account 路由按 isLogin 分派组件——
    // 一旦翻转，本页（QuickLoginRoot/QuickLoginPage）会被立即换成 AccountPage 并销毁，
    // 之后再读 this.navStack / this.appState（@Consume 代理）就不可靠了。
    // 因此：① 先把后续要用的引用全部捕获成局部变量（底层对象由 Index 持有，组件销毁后依然有效）；
    //      ② 在 onLogin 之前先 pop 返回原页面（此时 isLogin 还是 false，不会触发路由切换，pop 绝对安全）；
    //      ③ pop 之后的一切只用局部引用 + 全局 promptAction，不再碰 this 上的状态。
    const stack: NavPathStack = this.navStack;
    const appState: AppState = this.appState;
    const ctx: common.UIAbilityContext = this.hostContext();
    const idToken: string = credential.idToken === undefined ? '' : credential.idToken;
    let result: LoginResult | undefined;
    try {
      result = await Api.loginWithHuawei(credential.authorizationCode, idToken, credential.unionID, credential.openID);
      await Prefs.saveToken(result.token);
    } catch (error) {
      // 登录失败：组件还活着（isLogin 未翻转），可以正常用 this 提示并恢复按钮
      hilog.error(this.domainId, this.logTag, `Business login failed: ${(error as Error).message}`);
      this.showToast('登录失败，请稍后重试');
      this.controller.setEnabled(true);
      return;
    }
    if (result === undefined) {
      return;
    }
    // 与原登录逻辑对齐：登录成功立即返回触发登录的原页面
    stack.pop();
    promptAction.showToast({ message: '华为账号登录成功，正在识别省份…' });
    // 登录态发布 + 省份识别在原页面上后台完成
    try {
      await ScoreSyncService.onLogin(appState, result.user);
      const located: boolean = await LocationService.ensureProvince(ctx, appState);
      this.showProvinceResultToast(located, appState);
    } catch (error) {
      hilog.error(this.domainId, this.logTag, `Post-login setup failed: ${(error as Error).message}`);
      promptAction.showToast({ message: '登录成功，个人数据稍后会自动同步' });
    }
  }

  // pop 之后本组件已销毁：只用入参 + 全局 promptAction，不读 this 上的任何状态
  private showProvinceResultToast(located: boolean, appState: AppState): void {
    if (located) {
      promptAction.showToast({ message: `已识别到 ${appState.provinceName}` });
    } else if (appState.locationAuthStatus === LocationAuthStatus.FAILED) {
      promptAction.showToast({ message: '登录成功，省份识别失败，可稍后在我的页重试' });
    } else {
      promptAction.showToast({ message: '登录成功，开启定位后可参与省榜' });
    }
  }

  build() {
    Scroll() {
      Column() {
        Column() {
          Column() {
            // 使用应用图标，保证登录页与应用品牌一致。
            Image($r('app.media.start_icon'))
              .width(48)
              .height(48)
              .draggable(false)
              .copyOption(CopyOptions.None)

            Text($r('app.string.app_name'))
              .fontFamily($r('sys.string.ohos_id_text_font_family_medium'))
              .fontWeight(FontWeight.Bold)
              .maxFontSize($r('sys.float.ohos_id_text_size_headline8'))
              .minFontSize($r('sys.float.ohos_id_text_size_body1'))
              .maxLines(1)
              .fontColor($r('sys.color.ohos_id_color_text_primary'))
              .constraintSize({ maxWidth: '100%' })
              .margin({ top: 12 })

            Text('让每一次挥动都有回应')
              .fontSize($r('sys.float.ohos_id_text_size_body2'))
              .fontColor($r('sys.color.ohos_id_color_text_secondary'))
              .fontFamily($r('sys.string.ohos_id_text_font_family_regular'))
              .fontWeight(FontWeight.Regular)
              .constraintSize({ maxWidth: '100%' })
              .margin({ top: 8 })
          }
          .margin({ top: 100 })

          Column() {
            Text(this.anonymousPhone)
              .fontSize(36)
              .fontColor($r('sys.color.ohos_id_color_text_primary'))
              .fontFamily($r('sys.string.ohos_id_text_font_family_medium'))
              .fontWeight(FontWeight.Bold)
              .lineHeight(48)
              .textAlign(TextAlign.Center)
              .maxLines(1)
              .constraintSize({ maxWidth: '100%', minHeight: 48 })

            Text('华为账号绑定号码')
              .fontSize($r('sys.float.ohos_id_text_size_body2'))
              .fontColor($r('sys.color.ohos_id_color_text_secondary'))
              .fontFamily($r('sys.string.ohos_id_text_font_family_regular'))
              .fontWeight(FontWeight.Regular)
              .lineHeight(19)
              .textAlign(TextAlign.Center)
              .maxLines(1)
              .constraintSize({ maxWidth: '100%' })
              .margin({ top: 8 })
          }
          .margin({ top: 64 })

          Column() {
            LoginWithHuaweiIDButton({
              params: {
                style: loginComponentManager.Style.BUTTON_RED,
                extraStyle: {
                  buttonStyle: new loginComponentManager.ButtonStyle().loadingStyle({
                    show: true
                  })
                },
                borderRadius: 24,
                loginType: loginComponentManager.LoginType.QUICK_LOGIN,
                supportDarkMode: true
              },
              controller: this.controller
            })
          }
          .height(40)
          .margin({ top: 56 })

        }
        .width('100%')

        Row() {
          Checkbox({ name: 'privacyCheckbox', group: 'privacyCheckboxGroup' })
            .width(24)
            .height(24)
            .focusable(true)
            .focusOnTouch(true)
            .select(this.isSelected)
            .onChange((value: boolean) => {
              this.isSelected = value;
              this.controller.setAgreementStatus(value
                ? loginComponentManager.AgreementStatus.ACCEPTED
                : loginComponentManager.AgreementStatus.NOT_ACCEPTED);
            })

          Text() {
            ForEach(this.privacyText, (item: loginComponentManager.PrivacyText) => {
              if (item.type === loginComponentManager.TextType.PLAIN_TEXT && item.text) {
                Span(item.text)
                  .fontColor($r('sys.color.ohos_id_color_text_secondary'))
                  .fontFamily($r('sys.string.ohos_id_text_font_family_regular'))
                  .fontWeight(FontWeight.Regular)
                  .fontSize($r('sys.float.ohos_id_text_size_body3'))
              } else if (item.type === loginComponentManager.TextType.RICH_TEXT && item.text) {
                Span(item.text)
                  .fontColor($r('sys.color.ohos_id_color_text_primary_activated'))
                  .fontFamily($r('sys.string.ohos_id_text_font_family_medium'))
                  .fontWeight(FontWeight.Medium)
                  .fontSize($r('sys.float.ohos_id_text_size_body3'))
                  .onClick(() => {
                    this.jumpToPrivacyWebView(item.tag ?? '');
                  })
              }
            }, (item: loginComponentManager.PrivacyText) => item.text.toString())
          }
          .margin({ left: 12 })
          .layoutWeight(1)
          .constraintSize({ minHeight: 24 })
        }
        .alignItems(VerticalAlign.Top)
        .margin({ top: 16, bottom: 16 })
      }
      .justifyContent(FlexAlign.SpaceBetween)
      .constraintSize({ minHeight: '100%' })
      .margin({ left: 16, right: 16 })
    }
    .width('100%')
    .height('100%')
  }
}

@CustomDialog
export struct AgreementDialog {
  private readonly logTag: string = 'AgreementDialog';
  private readonly domainId: number = 0x0000;
  dialogController?: CustomDialogController;
  cancel: () => void = () => {
  };
  confirm: () => void = () => {
  };
  clickHyperlinkText: (tag: string) => void = (tag: string) => {
  };
  privacyText: loginComponentManager.PrivacyText[] = [];

  build() {
    Column() {
      Row() {
        Text('用户协议与隐私条款')
          .id('loginPanel_agreement_dialog_privacy_title')
          .maxFontSize($r('sys.float.ohos_id_text_size_headline8'))
          .minFontSize($r('sys.float.ohos_id_text_size_body1'))
          .fontColor($r('sys.color.ohos_id_color_text_primary'))
          .fontFamily($r('sys.string.ohos_id_text_font_family_medium'))
          .fontWeight(FontWeight.Bold)
          .textAlign(TextAlign.Center)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .maxLines(2)
      }
      .alignItems(VerticalAlign.Center)
      .constraintSize({ minHeight: 56, maxWidth: 400 })
      .margin({
        left: $r('sys.float.ohos_id_max_padding_start'),
        right: $r('sys.float.ohos_id_max_padding_start')
      })

      Row() {
        Text() {
          ForEach(this.privacyText, (item: loginComponentManager.PrivacyText) => {
            if (item.type === loginComponentManager.TextType.PLAIN_TEXT && item.text) {
              Span(item.text)
                .fontSize($r('sys.float.ohos_id_text_size_body1'))
                .fontColor($r('sys.color.ohos_id_color_text_primary'))
                .fontFamily($r('sys.string.ohos_id_text_font_family_regular'))
                .fontWeight(FontWeight.Regular)
            } else if (item.type === loginComponentManager.TextType.RICH_TEXT && item.text) {
              Span(item.text)
                .fontSize($r('sys.float.ohos_id_text_size_body1'))
                .fontColor('#CE0E2D')
                .fontFamily($r('sys.string.ohos_id_text_font_family_medium'))
                .fontWeight(FontWeight.Medium)
                .onClick(() => {
                  this.clickHyperlinkText(item.tag ?? '');
                })
            }
          }, (item: loginComponentManager.PrivacyText) => item.text.toString())
        }
        .width('100%')
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .maxLines(10)
        .textAlign(TextAlign.Start)
        .focusable(true)
        .focusOnTouch(true)
        .padding({ left: 24, right: 24 })
      }
      .width('100%')

      Flex({ direction: FlexDirection.Row }) {
        Button('取消', { type: ButtonType.Capsule, stateEffect: true })
          .id('loginPanel_agreement_cancel_btn')
          .fontColor($r('sys.color.ohos_id_color_text_primary'))
          .fontSize($r('sys.float.ohos_id_text_size_button1'))
          .fontFamily($r('sys.string.ohos_id_text_font_family_medium'))
          .backgroundColor(Color.Transparent)
          .fontWeight(FontWeight.Medium)
          .constraintSize({ minHeight: 40, maxWidth: 400 })
          .width('50%')
          .onClick(() => {
            hilog.info(this.domainId, this.logTag, 'AgreementDialog cancel.');
            this.cancel();
          })

        Button('同意并登录', { type: ButtonType.Capsule, stateEffect: true })
          .id('loginPanel_agreement_dialog_huawei_id_login_btn')
          .fontColor(Color.White)
          .backgroundColor('#CE0E2D')
          .fontSize($r('sys.float.ohos_id_text_size_button1'))
          .fontFamily($r('sys.string.ohos_id_text_font_family_medium'))
          .fontWeight(FontWeight.Medium)
          .constraintSize({ minHeight: 40, maxWidth: 400 })
          .width('50%')
          .onClick(() => {
            hilog.info(this.domainId, this.logTag, 'AgreementDialog confirm.');
            this.confirm();
          })
      }
      .margin({
        top: 8,
        left: $r('sys.float.ohos_id_elements_margin_horizontal_l'),
        right: $r('sys.float.ohos_id_elements_margin_horizontal_l'),
        bottom: 16
      })
    }
    .backgroundColor($r('sys.color.ohos_id_color_dialog_default_bg'))
    .padding({ left: 16, right: 16 })
  }
}

export enum ErrorCode {
  ERROR_CODE_LOGIN_OUT = 1001502001,
  ERROR_CODE_NOT_SUPPORTED = 1001500003,
  ERROR_CODE_NETWORK_ERROR = 1001502005,
  ERROR_CODE_INTERNAL_ERROR = 1001502009,
  ERROR_CODE_USER_CANCEL = 1001502012,
  ERROR_CODE_SYSTEM_SERVICE = 12300001,
  ERROR_CODE_AGREEMENT_STATUS_NOT_ACCEPTED = 1005300001,
  ERROR_CODE_PARAMETER_ERROR = 401,
  ERROR_CODE_REQUEST_REFUSE = 1001500002,
  ERROR_CODE_CLIENTID_ERROR = 1001502003
}
