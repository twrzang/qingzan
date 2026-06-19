import { router } from '@kit.ArkUI';
import {
  AppConstants, AppSettings, Prefs, SoundService, Weapon, WeaponCategory, WEAPONS
} from 'common';

/**
 * 手表-武器选择（PRD「武器-手表」）：分类列表，点击选中并返回。
 */
@Entry
@Component
struct WatchWeaponPage {
  @State settings: AppSettings = new AppSettings();

  private categories: WeaponCategory[] = [WeaponCategory.HOT, WeaponCategory.COLD, WeaponCategory.ACG];

  async aboutToAppear(): Promise<void> {
    this.settings = await Prefs.loadSettings();
  }

  private weaponsOf(category: WeaponCategory): Weapon[] {
    return WEAPONS.filter((w: Weapon) => w.category === category);
  }

  build() {
    List() {
      ListItem() {
        Text('自定义武器')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 24, bottom: 8 })
      }

      ForEach(this.categories, (category: WeaponCategory) => {
        ListItem() {
          Text(category)
            .fontSize(13)
            .fontColor('#888888')
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: 10, bottom: 4 })
        }

        ForEach(this.weaponsOf(category), (weapon: Weapon) => {
          ListItem() {
            Row({ space: 8 }) {
              Text(weapon.icon).fontSize(20)
              Text(weapon.name)
                .fontSize(14)
                .fontColor(this.settings.weaponId === weapon.id ? Color.White : '#CCCCCC')
                .layoutWeight(1)
              if (this.settings.weaponId === weapon.id) {
                Text('✓').fontSize(16).fontColor(AppConstants.BRAND_COLOR)
              }
            }
            .width('80%')
            .height(40)
            .padding({ left: 12, right: 12 })
            .borderRadius(20)
            .backgroundColor(this.settings.weaponId === weapon.id ? '#33FF6B35' : '#1AFFFFFF')
            .onClick(async () => {
              this.settings.weaponId = weapon.id;
              await Prefs.saveSettings(this.settings);
              SoundService.getInstance().play(weapon.sound,
                this.settings.independentVolume ? this.settings.volume : 1.0);
              router.back();
            })
          }
          .width('100%')
          .margin({ top: 3, bottom: 3 })
        }, (weapon: Weapon) => weapon.id)
      }, (category: WeaponCategory) => category)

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
