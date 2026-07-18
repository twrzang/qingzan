import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { AppConstants, AppState, LocationAuthStatus, LocationService, ScoreSyncService, SyncStatus } from 'common';
import { WebParam } from '../WebPage';
import { ContactDialog, FeedbackDialog } from '../../components/Dialogs';

@Component
export struct MineView {
  @Consume('navStack') navStack: NavPathStack;
  @Consume('appState') appState: AppState;
  @StorageProp('isLogin') isLogin: boolean = false;
  @StorageProp('nickname') nickname: string = '游客';

  private feedbackDialog: CustomDialogController = new CustomDialogController({
    builder: FeedbackDialog(),
    customStyle: true,
    alignment: DialogAlignment.Center
  });
  private contactDialog: CustomDialogController = new CustomDialogController({
    builder: ContactDialog(),
    customStyle: true,
    alignment: DialogAlignment.Center
  });

  async aboutToAppear(): Promise<void> {
    await ScoreSyncService.refreshProfile(this.appState);
  }

  private locationText(): string {
    if (!this.isLogin) {
      return '登录后可自动识别当前省份，授权成功后新增成绩才会计入省榜';
    }
    if (this.appState.locationEligible) {
      return `当前归属 ${this.appState.provinceName}`;
    }
    if (this.appState.locationAuthStatus === LocationAuthStatus.DENIED) {
      return '定位权限已拒绝，重新授权成功后，之后新增成绩才会计入省榜';
    }
    if (this.appState.locationAuthStatus === LocationAuthStatus.SWITCH_OFF) {
      return '系统定位开关已关闭，开启后可恢复省份归属判定';
    }
    return '开启定位后可参与省份榜，不支持手动选省';
  }

  private async enableProvince(): Promise<void> {
    if (!this.isLogin) {
      this.navStack.pushPathByName('account', undefined);
      return;
    }
    promptAction.showToast({ message: '正在申请定位权限…' });
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const ok = await LocationService.ensureProvince(ctx, this.appState);
    if (ok) {
      promptAction.showToast({ message: `已识别到 ${this.appState.provinceName}` });
      return;
    }
    if (this.appState.locationAuthStatus === LocationAuthStatus.SWITCH_OFF) {
      promptAction.showToast({ message: '请先开启系统定位开关' });
      return;
    }
    if (this.appState.locationAuthStatus === LocationAuthStatus.DENIED) {
      promptAction.showToast({ message: '定位未授权，省榜资格暂未激活' });
      return;
    }
    promptAction.showToast({ message: '省份识别失败，请稍后重试' });
  }

  private async syncNow(): Promise<void> {
    if (!this.isLogin) {
      this.navStack.pushPathByName('account', undefined);
      return;
    }
    await ScoreSyncService.syncPending(this.appState);
    if (this.appState.syncStatus === SyncStatus.SYNCED) {
      promptAction.showToast({ message: '成绩已同步' });
    } else if (this.appState.syncStatus === SyncStatus.FAILED) {
      promptAction.showToast({ message: this.appState.syncMessage });
    }
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
      Column({ space: 10 }) {
        Text(this.isLogin ? '😎' : '👤')
          .fontSize(42)
          .width(72)
          .height(72)
          .textAlign(TextAlign.Center)
          .borderRadius(36)
          .backgroundColor('#22FFFFFF')
        Text(this.isLogin ? this.nickname : '登录后保存个人成绩')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.isLogin ? this.appState.syncMessage : '先体验动作和音效，登录后保存成绩并解锁个人榜')
          .fontSize(12)
          .fontColor('#FFE2D5')
          .textAlign(TextAlign.Center)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (!this.isLogin) {
          Button('去登录')
            .height(40)
            .backgroundColor(Color.White)
            .fontColor(AppConstants.BRAND_COLOR)
            .onClick(() => {
              this.navStack.pushPathByName('account', undefined);
            })
        }
      }
      .width('100%')
      .padding({ top: 24, bottom: 22, left: 16, right: 16 })
      .linearGradient({
        angle: 135,
        colors: [[AppConstants.BRAND_DEEP_COLOR, 0], [AppConstants.BRAND_COLOR, 0.55], ['#FF9C6A', 1]]
      })

      Column({ space: 10 }) {
        Row() {
          Column({ space: 4 }) {
            Text('定位与省份归属')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .width('100%')
              .textAlign(TextAlign.Start)
            Text(this.locationText())
              .fontSize(12)
              .fontColor(AppConstants.TEXT_SECONDARY)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('定位仅用于判定省份归属，不做持续追踪。')
              .fontSize(11)
              .fontColor(AppConstants.TEXT_TERTIARY)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          if (this.isLogin && !this.appState.locationEligible) {
            Button('开启')
              .fontSize(13)
              .height(34)
              .constraintSize({ minWidth: 58 })
              .backgroundColor(AppConstants.BRAND_COLOR)
              .onClick(() => {
                this.enableProvince();
              })
          }
        }
        .width('100%')

        Row() {
          Column({ space: 4 }) {
            Text('同步状态')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .width('100%')
              .textAlign(TextAlign.Start)
            Text(this.appState.lastSyncAt.length > 0
              ? `${this.appState.syncMessage} · ${this.appState.lastSyncAt}`
              : this.appState.syncMessage)
              .fontSize(12)
              .fontColor(AppConstants.TEXT_SECONDARY)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (!this.isLogin) {
              Text('游客阶段成绩只保存在当前设备。')
                .fontSize(11)
                .fontColor(AppConstants.TEXT_TERTIARY)
                .maxLines(1)
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          Column({ space: 6 }) {
            Text(this.appState.pendingCount > 0 ? `待同步 ${this.appState.pendingCount} 次` : '已同步')
              .fontSize(12)
              .fontColor(AppConstants.BRAND_COLOR)
              .maxLines(1)
            if (this.isLogin && this.appState.pendingCount > 0) {
              Button(this.appState.syncStatus === SyncStatus.SYNCING ? '同步中' : '同步')
                .fontSize(12)
                .height(32)
                .constraintSize({ minWidth: 62 })
                .backgroundColor(AppConstants.BRAND_COLOR)
                .onClick(() => {
                  this.syncNow();
                })
            } else if (!this.isLogin && this.appState.pendingCount > 0) {
              Button('去登录')
                .fontSize(12)
                .height(32)
                .constraintSize({ minWidth: 62 })
                .backgroundColor(AppConstants.BRAND_COLOR)
                .onClick(() => {
                  this.navStack.pushPathByName('account', undefined);
                })
            }
          }
          .alignItems(HorizontalAlign.End)
        }
        .width('100%')
      }
      .padding(16)
      .margin({ left: 16, right: 16 })
      .borderRadius(18)
      .backgroundColor(Color.White)

      Column() {
        this.menuRow('隐私政策', () => {
          this.navStack.pushPathByName('web', new WebParam('隐私政策', 'privacy'));
        })
        Divider().color('#F2F4F7')
        this.menuRow('用户协议', () => {
          this.navStack.pushPathByName('web', new WebParam('用户协议', 'agreement'));
        })
        Divider().color('#F2F4F7')
        this.menuRow('意见反馈', () => {
          this.feedbackDialog.open();
        })
        Divider().color('#F2F4F7')
        this.menuRow('账号设置', () => {
          this.navStack.pushPathByName('account', undefined);
        })
        Divider().color('#F2F4F7')
        this.menuRow('联系客服', () => {
          this.contactDialog.open();
        })
      }
      .margin({ left: 16, right: 16 })
      .borderRadius(18)
      .backgroundColor(Color.White)
      .clip(true)

      // Text(AppConstants.ICP_NO)
      //   .fontSize(11)
      //   .fontColor(AppConstants.TEXT_TERTIARY)
      //   .textAlign(TextAlign.Center)
      //   .padding({ bottom: 4 })
    }
    .width('100%')
    .padding({ bottom: 88 })
    }
    .scrollBar(BarState.Off)
    .width('100%')
    .height('100%')
    .backgroundColor(AppConstants.BG_COLOR)
  }

  @Builder
  menuRow(title: string, onTap: () => void) {
    Row() {
      Text(title)
        .fontSize(15)
        .layoutWeight(1)
        .maxLines(1)
      Text('›').fontSize(20).fontColor('#CCCCCC')
    }
    .width('100%')
    .height(54)
    .padding({ left: 16, right: 16 })
    .onClick(onTap)
  }
}
