import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { KeyboardAvoidMode, window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Prefs, SoundService, HttpClient, WEAPONS } from 'common';

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | undefined = undefined;

  async onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): Promise<void> {
    await Prefs.init(this.context);
    await SoundService.getInstance().init(this.context);
    // 后台预加载所有武器音效，消除首次触发延迟（不 await，不阻塞启动）
    const allSounds = [...WEAPONS.map((w) => w.sound), 'mario_clear'];
    SoundService.getInstance().preloadAll(allSounds);
    // 恢复登录态：种入全局 AppStorage（UI 用 @StorageProp('isLogin') 读取，跨 Tab/Navigation 可靠传播）
    const token = await Prefs.loadToken();
    if (token.length > 0) {
      HttpClient.setToken(token);
    }
    const cachedUser = await Prefs.loadUser();
    const loggedIn = token.length > 0 && cachedUser !== undefined;
    AppStorage.setOrCreate('isLogin', loggedIn);
    AppStorage.setOrCreate('nickname',
      loggedIn && cachedUser !== undefined && cachedUser.nickname.length > 0 ? cachedUser.nickname : '游客');
  }

  onDestroy(): void {
    if (this.mainWindow !== undefined) {
      this.mainWindow.off('windowStatusChange');
      this.mainWindow.off('windowSizeChange');
      this.mainWindow.off('avoidAreaChange');
      const defaultKeyboardAvoidMode = AppStorage.get<KeyboardAvoidMode>('defaultKeyboardAvoidMode');
      if (defaultKeyboardAvoidMode !== undefined) {
        this.mainWindow.getUIContext().setKeyboardAvoidMode(defaultKeyboardAvoidMode);
      }
    }
    SoundService.getInstance().release();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    AppStorage.setOrCreate('windowStage', windowStage);

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(0x0001, 'QingZan', `loadContent failed: ${err.message}`);
        return;
      }

      // UIContent 在 loadContent 成功后才可用，不能在此之前调用 getUIContext。
      const currentStage = AppStorage.get<window.WindowStage>('windowStage');
      if (currentStage === undefined) {
        hilog.error(0x0001, 'QingZan', 'windowStage is unavailable after loadContent');
        return;
      }
      this.mainWindow = currentStage.getMainWindowSync();
      const uiContext = this.mainWindow.getUIContext();
      const defaultKeyboardAvoidMode = uiContext.getKeyboardAvoidMode();
      AppStorage.setOrCreate('defaultKeyboardAvoidMode', defaultKeyboardAvoidMode);
      uiContext.setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
      this.updateWindowState(this.mainWindow);
      this.updateAvoidArea(window.AvoidAreaType.TYPE_SYSTEM,
        this.mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM));
      this.updateAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR,
        this.mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR));
      this.registerWindowListeners(this.mainWindow);
    });
  }

  private updateWindowState(mainWindow: window.Window): void {
    const uiContext = mainWindow.getUIContext();
    const windowRect = mainWindow.getWindowProperties().windowRect;
    AppStorage.setOrCreate('windowStatus', mainWindow.getWindowStatus());
    AppStorage.setOrCreate('winWidth', uiContext.px2vp(windowRect.width));
    AppStorage.setOrCreate('winHeight', uiContext.px2vp(windowRect.height));
  }

  private updateAvoidArea(type: window.AvoidAreaType, area: window.AvoidArea): void {
    if (type === window.AvoidAreaType.TYPE_SYSTEM) {
      AppStorage.setOrCreate('avoidTopPx', area.topRect.height);
      AppStorage.setOrCreate('avoidBottomPx', area.bottomRect.height);
    } else if (type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
      AppStorage.setOrCreate('navigationIndicatorBottomPx', area.bottomRect.height);
    }
  }

  private registerWindowListeners(mainWindow: window.Window): void {
    mainWindow.on('windowStatusChange', (status: window.WindowStatusType) => {
      AppStorage.setOrCreate('windowStatus', status);
    });
    mainWindow.on('windowSizeChange', (size: window.Size) => {
      const uiContext = mainWindow.getUIContext();
      AppStorage.setOrCreate('winWidth', uiContext.px2vp(size.width));
      AppStorage.setOrCreate('winHeight', uiContext.px2vp(size.height));
    });
    mainWindow.on('avoidAreaChange', (opts) => {
      this.updateAvoidArea(opts.type, opts.area);
    });
  }
}
