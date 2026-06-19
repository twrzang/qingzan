import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Prefs, SoundService, HttpClient, WEAPONS } from 'common';

export default class EntryAbility extends UIAbility {
  async onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): Promise<void> {
    await Prefs.init(this.context);
    await SoundService.getInstance().init(this.context);
    // 后台预加载所有武器音效，消除首次触发延迟（不 await，不阻塞启动）
    const allSounds = [...WEAPONS.map((w) => w.sound), 'mario_clear'];
    SoundService.getInstance().preloadAll(allSounds);
    // 恢复登录态
    const token = await Prefs.loadToken();
    if (token.length > 0) {
      HttpClient.setToken(token);
    }
  }

  onDestroy(): void {
    SoundService.getInstance().release();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(0x0001, 'QingZan', `loadContent failed: ${err.message}`);
      }
    });
  }
}
