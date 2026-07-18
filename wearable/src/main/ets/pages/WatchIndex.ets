import { router } from '@kit.ArkUI';
import {
  AppConstants, AppSettings, GestureDetector, Prefs, SoundService,
  VibratorHelper, weaponById, gestureById
} from 'common';

/** 超级玛丽连击：第 N 次动作播放结算音效 */
const MARIO_CLEAR_COUNT = 3;

/**
 * 手表触发灵敏度档：手腕戴着一直在动，基线运动远大于手持的手机，
 * 用 >1 放大触发门槛，抵消日常摆臂误触（手势集与判定逻辑与手机完全一致）。
 * 真机调优：仍然乱触发→调大（2.5/3.0）；正常挥动难触发→调小（1.5）；1.0=与手机完全相同。
 */
const WATCH_THRESHOLD_SCALE = 2.0;

/**
 * 手表首页（圆形表盘）：武器图标 + 当前手势名称 + 修改手势 / 修改武器。
 * 手表独立运行手势识别与音效，抬腕挥动即可触发。
 */
@Entry
@Component
struct WatchIndex {
  @State settings: AppSettings = new AppSettings();
  @State count: number = 0;
  @State flash: boolean = false;
  // 超级玛丽连击计数：第 MARIO_CLEAR_COUNT 次播放结算音效后归零，切换武器归零
  private marioStreak: number = 0;

  async aboutToAppear(): Promise<void> {
    this.settings = await Prefs.loadSettings();
    this.count = await Prefs.loadTodayCount();
    const detector = GestureDetector.getInstance();
    detector.setCallback((gestureId: string) => {
      if (gestureId === this.settings.gestureId) {
        this.onFire();
      }
    });
    detector.setPreferred(this.settings.gestureId);
    detector.setThresholdScale(WATCH_THRESHOLD_SCALE);
    detector.start();
  }

  aboutToDisappear(): void {
    GestureDetector.getInstance().stop();
  }

  onPageShow(): void {
    // 从选择页返回后刷新设置；切换武器重置超级玛丽连击计数
    Prefs.loadSettings().then((s: AppSettings) => {
      if (s.weaponId !== this.settings.weaponId) {
        this.marioStreak = 0;
      }
      this.settings = s;
      GestureDetector.getInstance().setPreferred(s.gestureId);
    });
  }

  private onFire(): void {
    const weapon = weaponById(this.settings.weaponId);
    const volume = this.settings.independentVolume ? this.settings.volume : 1.0;
    if (weapon.id === 'mario' && this.nextMarioIsClear()) {
      // 超级玛丽第 3 次动作：结算音效
      SoundService.getInstance().play('mario_clear', volume);
      if (this.settings.vibration) {
        VibratorHelper.fire(220);
      }
      this.flash = true;
      setTimeout(() => {
        this.flash = false;
      }, 600);
    } else {
      SoundService.getInstance().play(weapon.sound, volume);
      if (this.settings.vibration) {
        VibratorHelper.fire(60);
      }
      this.flash = true;
      setTimeout(() => {
        this.flash = false;
      }, 180);
    }
    this.count += 1;
    Prefs.saveTodayCount(this.count);
  }

  /** 超级玛丽计数：第 MARIO_CLEAR_COUNT 次返回 true 并归零 */
  private nextMarioIsClear(): boolean {
    this.marioStreak += 1;
    if (this.marioStreak >= MARIO_CLEAR_COUNT) {
      this.marioStreak = 0;
      return true;
    }
    return false;
  }

  build() {
    Column({ space: 8 }) {
      // 武器图标（PRD：中央武器图标区）
      Text(weaponById(this.settings.weaponId).icon)
        .fontSize(48)
        .width(88)
        .height(88)
        .textAlign(TextAlign.Center)
        .borderRadius(44)
        .backgroundColor(this.flash ? '#33FF6B35' : '#1AFFFFFF')

      Text(weaponById(this.settings.weaponId).name)
        .fontSize(14)
        .fontColor(Color.White)
      // 当前手势名称
      Text(gestureById(this.settings.gestureId).name)
        .fontSize(11)
        .fontColor('#AAAAAA')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(`今日 ${this.count} 次`)
        .fontSize(10)
        .fontColor('#777777')

      Row({ space: 10 }) {
        Button('修改手势')
          .fontSize(12)
          .height(34)
          .backgroundColor('#333333')
          .onClick(() => {
            router.pushUrl({ url: 'pages/WatchGesturePage' });
          })
        Button('修改武器')
          .fontSize(12)
          .height(34)
          .backgroundColor(AppConstants.BRAND_COLOR)
          .onClick(() => {
            router.pushUrl({ url: 'pages/WatchWeaponPage' });
          })
      }
      .margin({ top: 4 })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(Color.Black)
  }
}
