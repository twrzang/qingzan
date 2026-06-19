import { promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { LoginWithHuaweiIDButton, loginComponentManager } from '@kit.AccountKit';
import {
  Api, AppConstants, AppState, LocationService, LoginResult, Prefs, ScoreSyncService
} from 'common';

enum HuaweiLoginErrorCode {
  LOGIN_OUT = 1001502001,
  NETWORK_ERROR = 1001502005,
  INTERNAL_ERROR = 1001502009,
  USER_CANCEL = 1001502012,
  SYSTEM_SERVICE = 12300001,
  REQUEST_REFUSE = 1001500002,
  AGREEMENT_STATUS_NOT_ACCEPTED = 1005300001
}

@Component
export struct AccountPage {
  @Consume('navStack') navStack: NavPathStack;
  @Consume('appState') appState: AppState;
  @State phone: string = '';
  @State code: string = '';
  @State busy: boolean = false;
  @State countdown: number = 0;
  private huaweiLoginController: loginComponentManager.LoginWithHuaweiIDButtonController =
    new loginComponentManager.LoginWithHuaweiIDButtonController()
      .setAgreementStatus(loginComponentManager.AgreementStatus.ACCEPTED)
      .onClickLoginWithHuaweiIDButton((error: BusinessError, response: loginComponentManager.HuaweiIDCredential) => {
        if (error) {
          this.handleHuaweiLoginError(error);
          return;
        }
        const idToken: string = response.idToken === undefined ? '' : response.idToken;
        this.doHuaweiLogin(response.authorizationCode, idToken);
      });

  private hostContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private async sendCode(): Promise<void> {
    if (!/^1\d{10}$/.test(this.phone)) {
      promptAction.showToast({ message: '请输入正确的手机号' });
      return;
    }
    await Api.sendSmsCode(this.phone);
    promptAction.showToast({ message: '验证码已发送' });
    this.countdown = 60;
    const timer = setInterval(() => {
      this.countdown -= 1;
      if (this.countdown <= 0) {
        clearInterval(timer);
      }
    }, 1000);
  }

  private async doDebugLogin(): Promise<void> {
    if (!/^1\d{10}$/.test(this.phone) || this.code.length < 4) {
      promptAction.showToast({ message: '请填写手机号和验证码' });
      return;
    }
    this.busy = true;
    try {
      const result: LoginResult = await Api.login(this.phone, this.code);
      await Prefs.saveToken(result.token);
      await ScoreSyncService.onLogin(this.appState, result.user);
      promptAction.showToast({ message: '登录成功，正在识别省份…' });
      const located = await LocationService.ensureProvince(this.hostContext(), this.appState);
      if (located) {
        promptAction.showToast({ message: `已识别到 ${this.appState.provinceName}` });
      } else {
        promptAction.showToast({ message: '登录成功，开启定位后可参与省榜' });
      }
      this.navStack.pop();
    } catch (_) {
      promptAction.showToast({ message: '登录失败，请稍后重试' });
    } finally {
      this.busy = false;
    }
  }

  private async doHuaweiLogin(authCode: string, idToken: string): Promise<void> {
    if (authCode.length === 0) {
      promptAction.showToast({ message: '未获取到华为授权码，请重试' });
      return;
    }
    this.busy = true;
    try {
      const result: LoginResult = await Api.loginWithHuawei(authCode, idToken);
      await Prefs.saveToken(result.token);
      await ScoreSyncService.onLogin(this.appState, result.user);
      promptAction.showToast({ message: '华为账号登录成功，正在识别省份…' });
      const located: boolean = await LocationService.ensureProvince(this.hostContext(), this.appState);
      if (located) {
        promptAction.showToast({ message: `已识别到 ${this.appState.provinceName}` });
      } else {
        promptAction.showToast({ message: '登录成功，开启定位后可参与省榜' });
      }
      this.navStack.pop();
    } catch (_) {
      promptAction.showToast({ message: '登录失败，请稍后重试' });
    } finally {
      this.busy = false;
    }
  }

  private handleHuaweiLoginError(error: BusinessError): void {
    if (error.code === HuaweiLoginErrorCode.USER_CANCEL) {
      promptAction.showToast({ message: '已取消华为账号授权' });
    } else if (error.code === HuaweiLoginErrorCode.NETWORK_ERROR) {
      promptAction.showToast({ message: '网络异常，请检查网络后重试' });
    } else if (error.code === HuaweiLoginErrorCode.LOGIN_OUT) {
      promptAction.showToast({ message: '请先登录华为账号后再试' });
    } else if (error.code === HuaweiLoginErrorCode.REQUEST_REFUSE) {
      promptAction.showToast({ message: '请求过于频繁，请稍后再试' });
    } else if (error.code === HuaweiLoginErrorCode.AGREEMENT_STATUS_NOT_ACCEPTED) {
      promptAction.showToast({ message: '请先同意用户协议和隐私政策' });
    } else if (error.code === HuaweiLoginErrorCode.SYSTEM_SERVICE || error.code === HuaweiLoginErrorCode.INTERNAL_ERROR) {
      promptAction.showToast({ message: '华为账号服务异常，请稍后重试' });
    } else {
      promptAction.showToast({ message: '华为账号登录失败，请稍后重试' });
    }
  }

  private async doLogout(): Promise<void> {
    await Api.logout();
    await Prefs.saveToken('');
    await Prefs.saveUser(undefined);
    await ScoreSyncService.onLogout(this.appState);
    promptAction.showToast({ message: '已退出登录' });
    this.navStack.pop();
  }

  private confirmDeleteAccount(): void {
    promptAction.showDialog({
      title: '注销账号',
      message: '注销后当前账号的已保存成绩将不可恢复，确定继续吗？',
      buttons: [
        { text: '取消', color: '#666666' },
        { text: '确认注销', color: '#E53935' }
      ]
    }).then(async (result) => {
      if (result.index === 1) {
        await Api.deleteAccount();
        await Prefs.saveToken('');
        await Prefs.saveUser(undefined);
        await ScoreSyncService.onLogout(this.appState);
        promptAction.showToast({ message: '账号已注销' });
        this.navStack.pop();
      }
    });
  }

  private loginButtonText(): string {
    return AppConstants.HUAWEI_AUTH_SERVER_READY ? '华为账号登录' : '华为账号登录（联调中）';
  }

  private loginStatusTitle(): string {
    if (AppConstants.USE_HUAWEI_SERVER_MOCK) {
      return '华为账号服务端 Mock 已开放';
    }
    return AppConstants.HUAWEI_AUTH_SERVER_READY ? '华为账号真实授权已开启' : '华为账号服务端未接入';
  }

  private loginStatusDesc(): string {
    if (AppConstants.USE_HUAWEI_SERVER_MOCK) {
      return `当前连接 ${AppConstants.BASE_URL}，使用服务端 Mock authCode 联调账号、榜单和同步链路。`;
    }
    if (AppConstants.HUAWEI_AUTH_SERVER_READY) {
      return `当前连接 ${AppConstants.BASE_URL}，点击按钮后会通过华为 Account Kit 获取授权码，再交给调试服务器完成登录。`;
    }
    return '当前未开放正式登录，因为服务端还需要接收 auth code 并向华为账号服务器换取 token、unionId、openId。';
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 18 }) {
        if (!this.appState.isLogin) {
          Column({ space: 10 }) {
            Text('账号与成绩')
              .fontSize(26)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppConstants.TEXT_PRIMARY)
            Text('登录后自动保存个人成绩；定位授权成功后，后续新增成绩才会计入省份榜。')
              .fontSize(13)
              .fontColor(AppConstants.TEXT_SECONDARY)
            Text('定位仅用于判定当前省份，不做持续追踪，也不支持手动选省。')
              .fontSize(12)
              .fontColor(AppConstants.TEXT_TERTIARY)
          }
          .width('100%')
          .margin({ top: 24 })

          if (!AppConstants.HUAWEI_AUTH_SERVER_READY) {
            Button(this.loginButtonText())
              .width('100%')
              .height(50)
              .backgroundColor('#E7EAEE')
              .fontColor(AppConstants.TEXT_SECONDARY)
              .enabled(false)
          } else if (AppConstants.USE_HUAWEI_SERVER_MOCK) {
            Button(this.loginButtonText())
              .width('100%')
              .height(50)
              .backgroundColor(AppConstants.BRAND_COLOR)
              .fontColor(Color.White)
              .onClick(() => {
                if (!this.busy) {
                  this.doHuaweiLogin(AppConstants.HUAWEI_MOCK_AUTH_CODE, '');
                }
              })
          } else {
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
                  loginType: loginComponentManager.LoginType.ID,
                  supportDarkMode: true
                },
                controller: this.huaweiLoginController
              })
            }
            .width('100%')
            .height(50)
          }

          Column({ space: 10 }) {
            Row({ space: 8 }) {
              Text('登录状态')
                .fontSize(12)
                .fontColor(AppConstants.TEXT_TERTIARY)
              Text(this.loginStatusTitle())
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppConstants.BRAND_COLOR)
            }
            .width('100%')

            Text(this.loginStatusDesc())
              .fontSize(12)
              .fontColor(AppConstants.TEXT_SECONDARY)
              .width('100%')

            this.benefitRow('保存个人成绩', '游客模式只保存在当前设备，登录后可绑定到个人账号。')
            this.benefitRow('进入个人榜', '登录后可看到自己的个人成绩和排名。')
            this.benefitRow('参与省份榜', '完成定位授权和省份归属后，新增成绩自动计入省榜。')
          }
          .width('100%')
          .padding(16)
          .borderRadius(18)
          .backgroundColor(Color.White)

          if (AppConstants.DEBUG_PHONE_LOGIN) {
            Column({ space: 12 }) {
              Row() {
                Divider().color('#E5E7EB').layoutWeight(1)
                Text('开发调试登录')
                  .fontSize(12)
                  .fontColor(AppConstants.TEXT_TERTIARY)
                  .margin({ left: 10, right: 10 })
                Divider().color('#E5E7EB').layoutWeight(1)
              }
              .width('100%')
              TextInput({ placeholder: '手机号', text: this.phone })
                .type(InputType.PhoneNumber)
                .maxLength(11)
                .height(48)
                .backgroundColor('#F8FAFC')
                .onChange((value: string) => {
                  this.phone = value;
                })
              Row({ space: 10 }) {
                TextInput({ placeholder: '验证码', text: this.code })
                  .type(InputType.Number)
                  .maxLength(6)
                  .height(48)
                  .backgroundColor('#F8FAFC')
                  .layoutWeight(1)
                  .onChange((value: string) => {
                    this.code = value;
                  })
                Button(this.countdown > 0 ? `${this.countdown}s` : '发送验证码')
                  .height(48)
                  .fontSize(13)
                  .backgroundColor(this.countdown > 0 ? '#D0D5DD' : AppConstants.BRAND_COLOR)
                  .onClick(() => {
                    if (this.countdown === 0) {
                      this.sendCode();
                    }
                  })
              }
              Button(this.busy ? '登录中…' : '调试登录')
                .width('100%')
                .height(48)
                .backgroundColor(AppConstants.BRAND_COLOR)
                .onClick(() => {
                  if (!this.busy) {
                    this.doDebugLogin();
                  }
                })
              Text('该入口仅用于当前阶段调试与联调，不作为正式主登录方式。')
                .fontSize(12)
                .fontColor(AppConstants.TEXT_TERTIARY)
            }
            .width('100%')
            .padding(16)
            .borderRadius(18)
            .backgroundColor(Color.White)
          }
        } else {
          Column({ space: 12 }) {
            Text('😎').fontSize(56)
            Text(this.appState.nickname)
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
            Text(this.appState.locationEligible
              ? `当前归属 ${this.appState.provinceName}，新增成绩会计入省榜`
              : '已登录，先保存个人成绩；开启定位后再激活省榜资格')
              .fontSize(13)
              .fontColor(AppConstants.TEXT_SECONDARY)
          }
          .width('100%')
          .margin({ top: 32 })

          Button('退出登录')
            .width('100%')
            .height(48)
            .backgroundColor(Color.White)
            .fontColor(AppConstants.TEXT_PRIMARY)
            .onClick(() => {
              this.doLogout();
            })

          Button('注销账号')
            .width('100%')
            .height(48)
            .backgroundColor(Color.White)
            .fontColor('#E53935')
            .margin({ bottom: 24 })
            .onClick(() => {
              this.confirmDeleteAccount();
            })
        }
      }
      .width('100%')
      .padding({ left: 24, right: 24, bottom: 40 })
      }
      .scrollBar(BarState.Off)
      .width('100%')
      .height('100%')
      .backgroundColor(AppConstants.BG_COLOR)
    }
    .title('账号设置')
  }

  @Builder
  benefitRow(title: string, desc: string) {
    Row({ space: 10 }) {
      Text('•')
        .fontSize(16)
        .fontColor(AppConstants.BRAND_COLOR)
      Column({ space: 4 }) {
        Text(title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppConstants.TEXT_PRIMARY)
        Text(desc)
          .fontSize(12)
          .fontColor(AppConstants.TEXT_SECONDARY)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }
}
