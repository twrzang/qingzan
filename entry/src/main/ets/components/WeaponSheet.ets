import { AppConstants, AppSettings, SoundService, Weapon, WeaponCategory, WEAPONS, weaponById } from 'common';

/**
 * 武器（弹窗设置）：热武器 / 冷兵器 / 二次元 三类，点击即选中并试听。
 */
@Component
export struct WeaponSheet {
  @Consume('settings') settings: AppSettings;

  private categories: WeaponCategory[] = [WeaponCategory.HOT, WeaponCategory.COLD, WeaponCategory.ACG];

  private weaponsOf(category: WeaponCategory): Weapon[] {
    return WEAPONS.filter((w: Weapon) => w.category === category);
  }

  build() {
    Scroll() {
      Column({ space: 16 }) {
        Text(`目前武器名称：${weaponById(this.settings.weaponId).name}`)
          .fontSize(14)
          .fontColor('#666666')
          .width('100%')

        ForEach(this.categories, (category: WeaponCategory) => {
          Column({ space: 10 }) {
            Text(category)
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              ForEach(this.weaponsOf(category), (weapon: Weapon) => {
                Column({ space: 4 }) {
                  Text(weapon.icon).fontSize(28)
                  Text(weapon.name)
                    .fontSize(12)
                    .fontColor(this.settings.weaponId === weapon.id ? Color.White : '#333333')
                }
                .width('22%')
                .padding({ top: 10, bottom: 10 })
                .margin({ right: '4%', bottom: 10 })
                .borderRadius(12)
                .backgroundColor(this.settings.weaponId === weapon.id ? AppConstants.BRAND_COLOR : '#F5F6F7')
                .onClick(() => {
                  this.settings.weaponId = weapon.id;
                  const volume = this.settings.independentVolume ? this.settings.volume : 1.0;
                  SoundService.getInstance().play(weapon.sound, volume);
                })
              }, (weapon: Weapon) => weapon.id)
            }
          }
        }, (category: WeaponCategory) => category)
      }
      .padding(16)
    }
    .width('100%')
    .height('100%')
  }
}
