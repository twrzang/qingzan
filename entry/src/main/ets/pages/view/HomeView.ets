import { promptAction, window } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import {
  AppConstants, AppSettings, AppState, GestureDetector, LocationAuthStatus, LocationService, Prefs, ScoreSyncService,
  SoundService, SyncStatus,
  VibratorHelper, Weapon, gestureById, weaponById
} from 'common';
import { GestureSheet } from '../../components/GestureSheet';
import { WeaponSheet } from '../../components/WeaponSheet';

const MARIO_CLEAR_COUNT = 3;

@Component
export struct HomeView {
  @Consume('navStack') navStack: NavPathStack;
  @Consume('settings') @Watch('onSettingsChanged') settings: AppSettings;
  @Consume('appState') appState: AppState;
  @StorageProp('isLogin') isLogin: boolean = false;
  // 个人数据版本号：ScoreSyncService/LocationService 计数变更时 bump，驱动下方展示快照刷新
  @StorageProp('profileTick') @Watch('onProfileTick') profileTick: number = 0;
  @State showWeaponSheet: boolean = false;
  @State showGestureSheet: boolean = false;
  @State shakeX: number = 0;
  @State ringScale: number = 1;
  @State ringOpacity: number = 0;
  @State hailing: boolean = false;
  @State firedFlash: boolean = false;
  @State displayTodayCount: number = 0;
  @State displayTotalCount: number = 0;
  @State displayProvinceTodayCount: number = 0;
  private marioStreak: number = 0;
  private lastWeaponId: string = '';

  async aboutToAppear(): Promise<void> {
    const detector = GestureDetector.getInstance();
    detector.setCallback((gestureId: string) => {
      if (gestureId === this.settings.gestureId) {
        this.onFire();
      }
    });
    detector.setPreferred(this.settings.gestureId);
    detector.start();
    this.lastWeaponId = this.settings.weaponId;
    this.applyKeepScreenOn();
    this.syncMetricsFromState();
    if (this.isLogin && this.appState.pendingCount > 0) {
      ScoreSyncService.scheduleSync(this.appState);
    }
    if (this.isLogin) {
      await ScoreSyncService.refreshProfile(this.appState);
      this.syncMetricsFromState();
    }
  }

  aboutToDisappear(): void {
    GestureDetector.getInstance().stop();
  }

  onProfileTick(): void {
    this.syncMetricsFromState();
  }

  onSettingsChanged(): void {
    this.applyKeepScreenOn();
    GestureDetector.getInstance().setPreferred(this.settings.gestureId);
    if (this.settings.weaponId !== this.lastWeaponId) {
      this.lastWeaponId = this.settings.weaponId;
      this.marioStreak = 0;
    }
    Prefs.saveSettings(this.settings);
  }

  private applyKeepScreenOn(): void {
    const ctx = getContext(this) as common.UIAbilityContext;
    window.getLastWindow(ctx).then((w: window.Window) => {
      w.setWindowKeepScreenOn(this.settings.keepScreenOn);
    });
  }

  private async onFire(): Promise<void> {
    const weapon: Weapon = weaponById(this.settings.weaponId);
    const volume = this.settings.independentVolume ? this.settings.volume : 1.0;
    if (weapon.id === 'mario' && this.nextMarioIsClear()) {
      this.onMarioClear(volume);
    } else {
      SoundService.getInstance().play(weapon.sound, volume);
      if (this.settings.vibration) {
        VibratorHelper.fire(60);
      }
      this.playEffects();
    }
    const recordTask: Promise<void> = ScoreSyncService.recordHit(this.appState);
    this.syncMetricsFromState();
    await recordTask;
    this.syncMetricsFromState();
  }

  private async activateProvince(): Promise<void> {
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
    this.syncMetricsFromState();
    if (this.appState.syncStatus === SyncStatus.SYNCED) {
      promptAction.showToast({ message: '成绩已同步' });
    } else if (this.appState.syncStatus === SyncStatus.FAILED) {
      promptAction.showToast({ message: this.appState.syncMessage });
    }
  }

  private syncMetricsFromState(): void {
    this.displayTodayCount = this.appState.todayCount;
    this.displayTotalCount = this.appState.totalCount;
    this.displayProvinceTodayCount = this.appState.provinceTodayCount;
  }

  private nextMarioIsClear(): boolean {
    this.marioStreak += 1;
    if (this.marioStreak >= MARIO_CLEAR_COUNT) {
      this.marioStreak = 0;
      return true;
    }
    return false;
  }

  private onMarioClear(volume: number): void {
    SoundService.getInstance().play('mario_clear', volume);
    if (this.settings.vibration) {
      VibratorHelper.fire(220);
    }
    this.ringScale = 1;
    this.ringOpacity = 1;
    animateTo({ duration: 900, curve: Curve.EaseOut }, () => {
      this.ringScale = 3.0;
      this.ringOpacity = 0;
    });
    promptAction.showToast({ message: '超级玛丽三连击完成' });
  }

  private playEffects(): void {
    this.firedFlash = true;
    setTimeout(() => {
      this.firedFlash = false;
    }, 180);
    if (this.settings.fxShake) {
      animateTo({ duration: 50 }, () => {
        this.shakeX = 10;
      });
      setTimeout(() => {
        animateTo({ duration: 60 }, () => {
          this.shakeX = -8;
        });
      }, 55);
      setTimeout(() => {
        animateTo({ duration: 80, curve: Curve.Smooth }, () => {
          this.shakeX = 0;
        });
      }, 120);
    }
    if (this.settings.fxRing) {
      this.ringScale = 1;
      this.ringOpacity = 0.82;
      animateTo({ duration: 600, curve: Curve.EaseOut }, () => {
        this.ringScale = 2.25;
        this.ringOpacity = 0;
      });
    }
    if (this.settings.fxHail && !this.hailing) {
      this.hailing = true;
      setTimeout(() => {
        this.hailing = false;
      }, 900);
    }
  }

  private syncCaption(): string {
    if (!this.isLogin) {
      return '游客模式：成绩仅保存在当前设备，登录后可进入个人榜并保存累计成绩';
    }
    if (!this.appState.locationEligible) {
      return `${this.appState.syncMessage}，定位授权成功后，之后新增成绩才会计入省榜`;
    }
    return `${this.appState.syncMessage}，当前归属 ${this.appState.provinceName}`;
  }

  @Builder
  hailLayer() {
    ForEach([10, 28, 46, 64, 82], (x: number) => {
      Text('🧊')
        .fontSize(24)
        .position({ x: `${x}%`, y: this.hailing ? '84%' : '-10%' })
        .opacity(this.hailing ? 1 : 0)
        .animation({ duration: 760, curve: Curve.EaseIn })
    }, (x: number) => x.toString())
  }

  build() {
      Column({ space: 14 }) {
        Stack({ alignContent: Alignment.Center }) {
          if (this.settings.fxHail) {
            this.hailLayer()
          }
          Circle({ width: 224, height: 224 })
            .fill(Color.Transparent)
            .stroke('#FFD7C5')
            .strokeWidth(4)
            .scale({ x: this.ringScale, y: this.ringScale })
            .opacity(this.ringOpacity)

          Column({ space: 10 }) {
            Text(weaponById(this.settings.weaponId).icon)
              .fontSize(70)
              .translate({ x: this.shakeX })
            Text(weaponById(this.settings.weaponId).name)
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppConstants.TEXT_PRIMARY)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(`当前动作：${gestureById(this.settings.gestureId).name}`)
              .fontSize(13)
              .fontColor(AppConstants.TEXT_SECONDARY)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('挥动手机，马上来一发轻赞')
              .fontSize(12)
              .fontColor(AppConstants.TEXT_TERTIARY)
              .maxLines(1)
          }
          .width(224)
          .height(224)
          .justifyContent(FlexAlign.Center)
          .borderRadius(112)
          .backgroundColor(this.firedFlash ? '#FFF0E8' : Color.White)
          .shadow({ radius: 20, color: '#24000000' })
          .onClick(() => {
            this.onFire();
          })
        }
        .height(278)
        .width('100%')
        .margin({ top: 10 })

        Row({ space: 8 }) {
          Text(this.appState.locationEligible ? '已计入' : (this.isLogin ? '待激活' : '游客'))
            .fontSize(11)
            .fontColor(AppConstants.BRAND_COLOR)
            .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            .borderRadius(10)
            .backgroundColor(AppConstants.BRAND_SOFT_COLOR)
          Text(this.syncCaption())
            .fontSize(12)
            .fontColor(AppConstants.TEXT_SECONDARY)
            .layoutWeight(1)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (!this.isLogin) {
            Button('去登录')
              .fontSize(12)
              .height(32)
              .constraintSize({ minWidth: 62 })
              .backgroundColor(AppConstants.BRAND_COLOR)
              .onClick(() => {
                this.navStack.pushPathByName('account', undefined);
              })
          } else if (this.appState.pendingCount > 0) {
            Button(this.appState.syncStatus === SyncStatus.SYNCING ? '同步中' : '同步')
              .fontSize(12)
              .height(32)
              .constraintSize({ minWidth: 62 })
              .backgroundColor(AppConstants.BRAND_COLOR)
              .onClick(() => {
                this.syncNow();
              })
          } else if (!this.appState.locationEligible) {
            Button('开启省榜')
              .fontSize(12)
              .height(32)
              .constraintSize({ minWidth: 74 })
              .backgroundColor(AppConstants.BRAND_COLOR)
              .onClick(() => {
                this.activateProvince();
              })
          }
        }
        .padding({ left: 14, right: 14, top: 12, bottom: 12 })
        .margin({ left: 16, right: 16 })
        .borderRadius(16)
        .backgroundColor(Color.White)

        Row({ space: 10 }) {
          Column({ space: 4 }) {
            Text('今日轻赞')
              .fontSize(11)
              .fontColor(AppConstants.TEXT_TERTIARY)
              .maxLines(1)
            Text(`${this.displayTodayCount}`)
              .fontSize(19)
              .fontColor(AppConstants.TEXT_PRIMARY)
              .fontWeight(FontWeight.Bold)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .padding({ top: 12, bottom: 12, left: 6, right: 6 })
          .borderRadius(16)
          .backgroundColor(Color.White)
          .alignItems(HorizontalAlign.Center)

          Column({ space: 4 }) {
            Text('账号累计')
              .fontSize(11)
              .fontColor(AppConstants.TEXT_TERTIARY)
              .maxLines(1)
            Text(`${this.displayTotalCount}`)
              .fontSize(19)
              .fontColor(AppConstants.TEXT_PRIMARY)
              .fontWeight(FontWeight.Bold)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .padding({ top: 12, bottom: 12, left: 6, right: 6 })
          .borderRadius(16)
          .backgroundColor(Color.White)
          .alignItems(HorizontalAlign.Center)

          Column({ space: 4 }) {
            Text('省份贡献')
              .fontSize(11)
              .fontColor(AppConstants.TEXT_TERTIARY)
              .maxLines(1)
            Text(`${this.displayProvinceTodayCount}`)
              .fontSize(19)
              .fontColor(AppConstants.TEXT_PRIMARY)
              .fontWeight(FontWeight.Bold)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .padding({ top: 12, bottom: 12, left: 6, right: 6 })
          .borderRadius(16)
          .backgroundColor(Color.White)
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .padding({ left: 16, right: 16 })



        Row({ space: 12 }) {
          Column() {
            this.actionCard(
              '动作库',
              false,
              '更换手势',
              () => { this.showGestureSheet = true; }
            )
          }
          .layoutWeight(1)
          .bindSheet($$this.showGestureSheet, this.gestureSheetBuilder(), {
            height: SheetSize.LARGE,
            title: { title: '自定义手势' },
            backgroundColor: Color.White
          })

          Column() {
            this.actionCard(
              '武器库',
              true,
              '更换武器',
              () => { this.showWeaponSheet = true; }
            )
          }
          .layoutWeight(1)
          .bindSheet($$this.showWeaponSheet, this.weaponSheetBuilder(), {
            height: SheetSize.LARGE,
            title: { title: '自定义武器' },
            backgroundColor: Color.White
          })
        }
        .padding({ left: 16, right: 16 })
      }
      .width('100%')
      .padding({ bottom: 88 })
  }

  @Builder
  actionCard(label: string, isWeapon: boolean, buttonText: string, onTap: () => void) {
    Column({ space: 10 }) {
      Text(label)
        .fontSize(12)
        .fontColor(AppConstants.TEXT_TERTIARY)
      // 直接读 this.settings（@Consume）而非用值参传 icon/name——@Builder 值参不建立响应依赖，
      // 换手势/武器后卡片内容不会刷新（与上方圆圈内直接读 this.settings 的写法保持一致）
      Text(isWeapon ? weaponById(this.settings.weaponId).icon : gestureById(this.settings.gestureId).icon)
        .fontSize(28)
      Text(isWeapon ? weaponById(this.settings.weaponId).name : gestureById(this.settings.gestureId).name)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppConstants.TEXT_PRIMARY)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Button(buttonText)
        .fontSize(13)
        .height(34)
        .width('100%')
        .backgroundColor(AppConstants.BRAND_COLOR)
        .onClick(onTap)
    }
    .width('100%')
    .padding(16)
    .borderRadius(18)
    .backgroundColor(Color.White)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  weaponSheetBuilder() {
    WeaponSheet()
      .height('100%')
  }

  @Builder
  gestureSheetBuilder() {
    GestureSheet()
      .height('100%')
  }
}
