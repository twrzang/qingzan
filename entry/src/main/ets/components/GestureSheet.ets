import { AppConstants, AppSettings, GestureItem, GESTURES, gestureById } from 'common';

/**
 * 手势（弹窗设置）：手势列表 + 高级设置 + 特效设置。
 */
@Component
export struct GestureSheet {
  @Consume('settings') settings: AppSettings;

  aboutToAppear(): void {
    if (this.isHiddenGesture(this.settings.gestureId)) {
      this.settings.gestureId = 'swing_up';
    }
  }

  private visibleGestures(): GestureItem[] {
    return GESTURES.filter((gesture: GestureItem) => {
      return !this.isHiddenGesture(gesture.id);
    });
  }

  private isHiddenGesture(gestureId: string): boolean {
    return gestureId === 'swing_left' || gestureId === 'swing_right' ||
      gestureId === 'thrust_fwd' || gestureId === 'thrust_back';
  }

  build() {
    Scroll() {
      Column({ space: 16 }) {
        Text(`目前手势名称：${gestureById(this.settings.gestureId).name}`)
          .fontSize(14)
          .fontColor('#666666')
          .width('100%')

        // 手势列表
        Column() {
          ForEach(this.visibleGestures(), (gesture: GestureItem) => {
            Row({ space: 10 }) {
              Text(gesture.icon).fontSize(22)
              Text(gesture.name).fontSize(15).layoutWeight(1)
              if (this.settings.gestureId === gesture.id) {
                Text('✓')
                  .fontSize(18)
                  .fontColor(AppConstants.BRAND_COLOR)
                  .fontWeight(FontWeight.Bold)
              }
            }
            .width('100%')
            .height(52)
            .padding({ left: 14, right: 14 })
            .onClick(() => {
              this.settings.gestureId = gesture.id;
            })
            Divider().color('#F0F0F0')
          }, (gesture: GestureItem) => gesture.id)
        }
        .borderRadius(12)
        .backgroundColor('#FAFAFA')
        .clip(true)

        // 高级设置
        Text('高级设置').fontSize(16).fontWeight(FontWeight.Bold).width('100%')
        Column() {
          this.toggleRow('震动反馈', this.settings.vibration, (on: boolean) => {
            this.settings.vibration = on;
          })
          Divider().color('#F0F0F0')
          this.toggleRow('屏幕常亮', this.settings.keepScreenOn, (on: boolean) => {
            this.settings.keepScreenOn = on;
          })
          Divider().color('#F0F0F0')
          this.toggleRow('独立音量', this.settings.independentVolume, (on: boolean) => {
            this.settings.independentVolume = on;
          })
          if (this.settings.independentVolume) {
            Row({ space: 10 }) {
              Text('🔈').fontSize(16)
              Slider({ value: this.settings.volume * 100, min: 0, max: 100 })
                .layoutWeight(1)
                .selectedColor(AppConstants.BRAND_COLOR)
                .onChange((value: number) => {
                  this.settings.volume = value / 100;
                })
              Text('🔊').fontSize(16)
            }
            .padding({ left: 14, right: 14, bottom: 10 })
          }
        }
        .borderRadius(12)
        .backgroundColor('#FAFAFA')
        .clip(true)

        // 特效设置
        Text('特效设置').fontSize(16).fontWeight(FontWeight.Bold).width('100%')
        Column() {
          this.toggleRow('武器抖动', this.settings.fxShake, (on: boolean) => {
            this.settings.fxShake = on;
          })
          Divider().color('#F0F0F0')
          this.toggleRow('星环效果', this.settings.fxRing, (on: boolean) => {
            this.settings.fxRing = on;
          })
          Divider().color('#F0F0F0')
          this.toggleRow('北京冰雹', this.settings.fxHail, (on: boolean) => {
            this.settings.fxHail = on;
          })
        }
        .borderRadius(12)
        .backgroundColor('#FAFAFA')
        .clip(true)
      }
      .padding({ left: 16, right: 16, top: 16, bottom: 32 })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  toggleRow(label: string, isOn: boolean, onChange: (on: boolean) => void) {
    Row() {
      Text(label).fontSize(15).layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: isOn })
        .selectedColor(AppConstants.BRAND_COLOR)
        .onChange(onChange)
    }
    .width('100%')
    .height(52)
    .padding({ left: 14, right: 14 })
  }
}
