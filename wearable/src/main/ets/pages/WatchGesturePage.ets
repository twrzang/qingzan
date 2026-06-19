import { router } from '@kit.ArkUI';
import { AppConstants, AppSettings, GestureItem, GESTURES, Prefs } from 'common';

/**
 * 手表-手势选择（PRD「手势-手表」）：手势列表 + 精简设置开关。
 */
@Entry
@Component
struct WatchGesturePage {
  @State settings: AppSettings = new AppSettings();

  async aboutToAppear(): Promise<void> {
    this.settings = await Prefs.loadSettings();
  }

  private async save(): Promise<void> {
    await Prefs.saveSettings(this.settings);
  }

  build() {
    List() {
      ListItem() {
        Text('自定义手势')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 24, bottom: 8 })
      }

      ForEach(GESTURES, (gesture: GestureItem) => {
        ListItem() {
          Row({ space: 8 }) {
            Text(gesture.icon).fontSize(18)
            Text(gesture.name)
              .fontSize(13)
              .fontColor(this.settings.gestureId === gesture.id ? Color.White : '#CCCCCC')
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.settings.gestureId === gesture.id) {
              Text('✓').fontSize(16).fontColor(AppConstants.BRAND_COLOR)
            }
          }
          .width('85%')
          .height(40)
          .padding({ left: 12, right: 12 })
          .borderRadius(20)
          .backgroundColor(this.settings.gestureId === gesture.id ? '#33FF6B35' : '#1AFFFFFF')
          .onClick(async () => {
            this.settings.gestureId = gesture.id;
            await this.save();
            router.back();
          })
        }
        .width('100%')
        .margin({ top: 3, bottom: 3 })
      }, (gesture: GestureItem) => gesture.id)

      ListItem() {
        Row() {
          Text('震动反馈').fontSize(13).fontColor('#CCCCCC').layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.settings.vibration })
            .selectedColor(AppConstants.BRAND_COLOR)
            .onChange((on: boolean) => {
              this.settings.vibration = on;
              this.save();
            })
        }
        .width('85%')
        .padding({ left: 12, right: 12, top: 10 })
      }

      ListItem() {
        Column().height(30)
      }
    }
    .width('100%')
    .height('100%')
    .alignListItem(ListItemAlign.Center)
    .backgroundColor(Color.Black)
    .scrollBar(BarState.Off)
  }
}
