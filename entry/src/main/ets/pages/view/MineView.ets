import { common } from '@kit.AbilityKit';
import { AppConstants, AppState, LocationAuthStatus, LocationService } from 'common';
import { WebParam } from '../WebPage';
import { ContactDialog, FeedbackDialog } from '../../components/Dialogs';

@Component
export struct MineView {
  @Consume('navStack') navStack: NavPathStack;
  @Consume('appState') appState: AppState;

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

  private locationText(): string {
    if (!this.appState.isLogin) {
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
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    await LocationService.ensureProvince(ctx, this.appState);
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
      Column({ space: 10 }) {
        Text(this.appState.isLogin ? '😎' : '👤')
          .fontSize(48)
          .width(80)
          .height(80)
          .textAlign(TextAlign.Center)
          .borderRadius(40)
          .backgroundColor('#22FFFFFF')
        Text(this.appState.isLogin ? this.appState.nickname : '登录后保存个人成绩')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
        Text(this.appState.isLogin ? this.appState.syncMessage : '先体验动作和音效，登录后保存成绩并解锁个人榜')
          .fontSize(12)
          .fontColor('#FFE2D5')
          .textAlign(TextAlign.Center)
        if (!this.appState.isLogin) {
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
      .padding({ top: 28, bottom: 24, left: 16, right: 16 })
      .linearGradient({
        angle: 135,
        colors: [[AppConstants.BRAND_DEEP_COLOR, 0], [AppConstants.BRAND_COLOR, 0.55], ['#FF9C6A', 1]]
      })

      Row({ space: 10 }) {
        this.statCard('今日轻赞', `${this.appState.todayCount}`, '本机实时记录')
        this.statCard('累计保存', `${this.appState.totalCount}`, this.appState.isLogin ? '已绑定当前账号' : '登录后可保存')
        this.statCard('省榜计入', `${this.appState.provinceTodayCount}`, this.appState.locationEligible ? '新增成绩已计入' : '授权后开始计入')
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      Column({ space: 10 }) {
        Row() {
          Column({ space: 4 }) {
            Text('定位与省份归属')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
            Text(this.locationText())
              .fontSize(12)
              .fontColor(AppConstants.TEXT_SECONDARY)
            Text('定位仅用于判定省份归属，不做持续追踪。')
              .fontSize(11)
              .fontColor(AppConstants.TEXT_TERTIARY)
          }
          Blank()
          if (this.appState.isLogin && !this.appState.locationEligible) {
            Button('开启')
              .fontSize(13)
              .height(34)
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
            Text(this.appState.lastSyncAt.length > 0
              ? `${this.appState.syncMessage} · ${this.appState.lastSyncAt}`
              : this.appState.syncMessage)
              .fontSize(12)
              .fontColor(AppConstants.TEXT_SECONDARY)
            if (!this.appState.isLogin) {
              Text('游客阶段成绩只保存在当前设备。')
                .fontSize(11)
                .fontColor(AppConstants.TEXT_TERTIARY)
            }
          }
          Blank()
          Text(this.appState.pendingCount > 0 ? `待同步 ${this.appState.pendingCount}` : '已同步')
            .fontSize(12)
            .fontColor(AppConstants.BRAND_COLOR)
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

      Text(AppConstants.ICP_NO)
        .fontSize(11)
        .fontColor(AppConstants.TEXT_TERTIARY)
        .padding({ bottom: 4 })
    }
    .width('100%')
    .padding({ bottom: 96 })
    }
    .scrollBar(BarState.Off)
    .width('100%')
    .height('100%')
    .backgroundColor(AppConstants.BG_COLOR)
  }

  @Builder
  statCard(label: string, value: string, hint: string) {
    Column({ space: 6 }) {
      Text(label)
        .fontSize(12)
        .fontColor(AppConstants.TEXT_TERTIARY)
      Text(value)
        .fontSize(21)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppConstants.TEXT_PRIMARY)
      Text(hint)
        .fontSize(11)
        .fontColor(AppConstants.TEXT_SECONDARY)
        .textAlign(TextAlign.Center)
    }
    .layoutWeight(1)
    .padding({ top: 14, bottom: 14, left: 8, right: 8 })
    .borderRadius(18)
    .backgroundColor(Color.White)
  }

  @Builder
  menuRow(title: string, onTap: () => void) {
    Row() {
      Text(title).fontSize(15).layoutWeight(1)
      Text('›').fontSize(20).fontColor('#CCCCCC')
    }
    .width('100%')
    .height(54)
    .padding({ left: 16, right: 16 })
    .onClick(onTap)
  }
}
