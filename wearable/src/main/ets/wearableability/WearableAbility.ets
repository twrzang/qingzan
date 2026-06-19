import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Prefs, SoundService } from 'common';

export default class WearableAbility extends UIAbility {
  async onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): Promise<void> {
    await Prefs.init(this.context);
    await SoundService.getInstance().init(this.context);
  }

  onDestroy(): void {
    SoundService.getInstance().release();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/WatchIndex', (err) => {
      if (err.code) {
        hilog.error(0x0001, 'QingZan', `loadContent failed: ${err.message}`);
      }
    });
  }
}
