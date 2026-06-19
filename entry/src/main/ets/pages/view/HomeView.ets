import { promptAction, window } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import {
  AppConstants, AppSettings, AppState, GestureDetector, Prefs, ScoreSyncService, SoundService,
  VibratorHelper, Weapon, gestureById, weaponById
} from 'common';
import { GestureSheet } from '../../components/GestureSheet';
import { WeaponSheet } from '../../components/WeaponSheet';

const MARIO_CLEAR_COUNT = 3;

@Component
export struct HomeView {
  @Consume('settings') @Watch('onSettingsChanged') settings: AppSettings;
  @Consume('appState') appState: AppState;
  @State showWeaponSheet: boolean = false;
  @State showGestureSheet: boolean = false;
  @State shakeX: number = 0;
  @State ringScale: number = 1;
  @State ringOpacity: number = 0;
  @State hailing: boolean = false;
  @State firedFlash: boolean = false;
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
    if (this.appState.isLogin && this.appState.pendingCount > 0) {
      ScoreSyncService.scheduleSync(this.appState);
    }
  }

  aboutToDisappear(): void {
    GestureDetector.getInstance().stop();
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

  private onFire(): void {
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
    ScoreSyncService.recordHit(this.appState);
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
    if (!this.appState.isLogin) {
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
    Scroll() {
      Column({ space: 14 }) {
      Column({ space: 10 }) {
        Row() {
          Column({ space: 6 }) {
            Text('轻赞作战台')
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .fontColor(Color.White)
            Text(this.appState.isLogin
              ? (this.appState.locationEligible
                ? '挥一下，个人成绩自动保存，省榜同步冲刺'
                : '挥一下先保存个人成绩，开启定位后新增成绩再计入省榜')
              : '先尽情挥动，登录后保存成绩并参与排行榜')
              .fontSize(13)
              .fontColor('#FFEDE6')
          }
          Blank()
          Text(this.appState.locationEligible
            ? `${this.appState.provinceName} 省榜中`
            : (this.appState.isLogin ? '待激活省榜' : '游客模式'))
            .fontSize(12)
            .fontColor(Color.White)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(12)
            .backgroundColor('#29FFFFFF')
        }
        .width('100%')

        Row({ space: 12 }) {
          this.metricChip('今日轻赞', `${this.appState.todayCount}`)
          this.metricChip('账号累计', `${this.appState.totalCount}`)
          this.metricChip('省榜新增', `${this.appState.provinceTodayCount}`)
        }
        .width('100%')
      }
      .padding(18)
      .margin({ left: 16, right: 16, top: 12 })
      .borderRadius(24)
      .linearGradient({
        angle: 135,
        colors: [[AppConstants.BRAND_DEEP_COLOR, 0], [AppConstants.BRAND_COLOR, 0.55], ['#FF9C6A', 1]]
      })

      Stack({ alignContent: Alignment.Center }) {
        if (this.settings.fxHail) {
          this.hailLayer()
        }
        Circle({ width: 250, height: 250 })
          .fill(Color.Transparent)
          .stroke('#FFD7C5')
          .strokeWidth(4)
          .scale({ x: this.ringScale, y: this.ringScale })
          .opacity(this.ringOpacity)

        Column({ space: 10 }) {
          Text(weaponById(this.settings.weaponId).icon)
            .fontSize(76)
            .translate({ x: this.shakeX })
          Text(weaponById(this.settings.weaponId).name)
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppConstants.TEXT_PRIMARY)
          Text(`当前动作：${gestureById(this.settings.gestureId).name}`)
            .fontSize(13)
            .fontColor(AppConstants.TEXT_SECONDARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text('挥动手机，马上来一发轻赞')
            .fontSize(12)
            .fontColor(AppConstants.TEXT_TERTIARY)
        }
        .width(250)
        .height(250)
        .justifyContent(FlexAlign.Center)
        .borderRadius(125)
        .backgroundColor(this.firedFlash ? '#FFF0E8' : Color.White)
        .shadow({ radius: 22, color: '#24000000' })
      }
      .height(318)
      .width('100%')

      Row({ space: 8 }) {
        Text('⏺').fontSize(12).fontColor(AppConstants.BRAND_COLOR)
        Text(this.syncCaption())
          .fontSize(12)
          .fontColor(AppConstants.TEXT_SECONDARY)
          .layoutWeight(1)
      }
      .padding({ left: 14, right: 14, top: 12, bottom: 12 })
      .margin({ left: 16, right: 16 })
      .borderRadius(16)
      .backgroundColor(Color.White)

      Row({ space: 12 }) {
        Column() {
          this.actionCard(
            '动作库',
            gestureById(this.settings.gestureId).icon,
            gestureById(this.settings.gestureId).name,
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
            weaponById(this.settings.weaponId).icon,
            weaponById(this.settings.weaponId).name,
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
    .padding({ bottom: 96 })
    }
    .scrollBar(BarState.Off)
    .width('100%')
    .height('100%')
    .backgroundColor(AppConstants.BG_COLOR)
  }

  @Builder
  metricChip(label: string, value: string) {
    Column({ space: 4 }) {
      Text(label)
        .fontSize(11)
        .fontColor('#FFE2D5')
      Text(value)
        .fontSize(19)
        .fontColor(Color.White)
        .fontWeight(FontWeight.Bold)
    }
    .layoutWeight(1)
    .padding({ top: 10, bottom: 10 })
    .borderRadius(16)
    .backgroundColor('#1CFFFFFF')
  }

  @Builder
  actionCard(label: string, icon: string, name: string, buttonText: string, onTap: () => void) {
    Column({ space: 10 }) {
      Text(label)
        .fontSize(12)
        .fontColor(AppConstants.TEXT_TERTIARY)
      Text(icon)
        .fontSize(28)
      Text(name)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppConstants.TEXT_PRIMARY)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Button(buttonText)
        .fontSize(13)
        .height(34)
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
  }

  @Builder
  gestureSheetBuilder() {
    GestureSheet()
  }
}
