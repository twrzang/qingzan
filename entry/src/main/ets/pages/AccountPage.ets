import { promptAction } from '@kit.ArkUI';
import {
  Api, AppConstants, AppState, Prefs, ScoreSyncService, UserInfo
} from 'common';

@Component
export struct AccountPage {
  @Consume('navStack') navStack: NavPathStack;
  @Consume('appState') appState: AppState;
  @State busy: boolean = false;
  @State nicknameDraft: string = '';

  aboutToAppear(): void {
    this.nicknameDraft = this.appState.nickname;
  }

  private async doLogout(): Promise<void> {
    // ① 立即同步 pop 回「我的」页，放在所有 await 之前：
    //    退出对用户即时生效，服务端登出是尽力而为；避免网络慢/不可达把 pop 拖住，
    //    也避免 onLogout 发布 isLogin=false 把 account 路由换成 QuickLoginRoot 后再 pop 落空。
    const appState: AppState = this.appState;
    this.navStack.pop();
    promptAction.showToast({ message: '已退出登录' });
    // ② 后台做登出清理（本组件已在返回途中，只用局部 appState、不再依赖 this 上的 @Consume）
    try {
      await Api.logout();
    } catch (_) {
    }
    await Prefs.saveToken('');
    await Prefs.saveUser(undefined);
    await ScoreSyncService.onLogout(appState);
  }

  private async saveNickname(): Promise<void> {
    const nickname: string = this.nicknameDraft.trim();
    if (nickname.length === 0) {
      promptAction.showToast({ message: '请输入昵称' });
      return;
    }
    if (nickname.length > 20) {
      promptAction.showToast({ message: '昵称最多 20 个字' });
      return;
    }
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      const user: UserInfo = await Api.updateNickname(nickname);
      await ScoreSyncService.applyUserProfile(this.appState, user);
      this.nicknameDraft = user.nickname;
      promptAction.showToast({ message: '昵称已保存' });
    } catch (_) {
      promptAction.showToast({ message: '昵称保存失败，请稍后重试' });
    } finally {
      this.busy = false;
    }
  }

  private confirmDeleteAccount(): void {
    const stack: NavPathStack = this.navStack;
    const appState: AppState = this.appState;
    promptAction.showDialog({
      title: '注销账号',
      message: '注销后当前账号的已保存成绩将不可恢复，确定继续吗？',
      buttons: [
        { text: '取消', color: '#666666' },
        { text: '确认注销', color: '#E53935' }
      ]
    }).then(async (result) => {
      if (result.index === 1) {
        try {
          await Api.deleteAccount();
          await Prefs.saveToken('');
          await Prefs.saveUser(undefined);
          // 同 doLogout：先 pop 回原页面，再发布登出态
          stack.pop();
          promptAction.showToast({ message: '轻赞账号已注销' });
          await ScoreSyncService.onLogout(appState);
        } catch (_) {
          promptAction.showToast({ message: '注销失败，请稍后重试' });
        }
      }
    });
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 18 }) {
          Column({ space: 12 }) {
            Text('😎')
              .fontSize(56)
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

          Column({ space: 10 }) {
            Text('昵称')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppConstants.TEXT_PRIMARY)
              .width('100%')
            Row({ space: 10 }) {
              TextInput({ placeholder: '请输入昵称', text: this.nicknameDraft })
                .height(46)
                .maxLength(20)
                .backgroundColor('#F8FAFC')
                .layoutWeight(1)
                .onChange((value: string) => {
                  this.nicknameDraft = value;
                })
              Button(this.busy ? '保存中' : '保存')
                .height(46)
                .constraintSize({ minWidth: 72 })
                .backgroundColor(AppConstants.BRAND_COLOR)
                .enabled(!this.busy)
                .onClick(() => {
                  this.saveNickname();
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(16)
          .borderRadius(18)
          .backgroundColor(Color.White)

          Button('退出登录')
            .width('100%')
            .height(48)
            .backgroundColor(Color.White)
            .fontColor(AppConstants.TEXT_PRIMARY)
            .onClick(() => {
              this.doLogout();
            })

          Button('注销轻赞账号')
            .width('100%')
            .height(48)
            .backgroundColor(Color.White)
            .fontColor('#E53935')
            .margin({ bottom: 24 })
            .onClick(() => {
              this.confirmDeleteAccount();
            })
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
}
