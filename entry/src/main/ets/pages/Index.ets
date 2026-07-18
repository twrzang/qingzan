import { common } from '@kit.AbilityKit';
import {
  AppConstants, AppSettings, AppState, BreakpointSystem, BreakpointTypeEnum, LocationService, Prefs, ScoreSyncService
} from 'common';
import { HomeView } from './view/HomeView';
import { RankView } from './view/RankView';
import { MineView } from './view/MineView';
import { AccountPage } from './AccountPage';
import { WebPage, WebParam } from './WebPage';
import { QuickLoginRoot } from './quicklogin/QuickLoginRoot';
import { ExitConfirmDialog, PrivacyConsentDialog } from '../components/Dialogs';
import { BannerAd } from '../components/BannerAd';

@Entry
@Component
struct Index {
  @Provide('navStack') navStack: NavPathStack = new NavPathStack();
  @Provide('settings') settings: AppSettings = new AppSettings();
  @Provide('appState') appState: AppState = new AppState();
  @StorageProp('isLogin') isLogin: boolean = false;
  @StorageProp('breakpoint') breakpoint: BreakpointTypeEnum = BreakpointTypeEnum.SM;
  @State currentTab: number = 0;
  @State privacyChecked: boolean = false;
  @State privacyAccepted: boolean = false;
  private lastHomeRefreshMs: number = 0;
  private hasHydratedApp: boolean = false;

  // 退出挽留弹窗：首页第一次返回手势弹出；弹出后再划一次（onWillDismiss PRESS_BACK）才退出
  private exitDialog: CustomDialogController = new CustomDialogController({
    builder: ExitConfirmDialog({ onExit: () => this.exitApp() }),
    customStyle: true,
    alignment: DialogAlignment.Center,
    autoCancel: true,
    onWillDismiss: (action: DismissDialogAction) => {
      if (action.reason === DismissReason.PRESS_BACK) {
        this.exitApp();
      } else {
        action.dismiss();
      }
    }
  });

  async aboutToAppear(): Promise<void> {
    BreakpointSystem.register(this.getUIContext());
    this.privacyAccepted = await Prefs.loadPrivacyConsentAccepted();
    if (this.privacyAccepted) {
      await this.hydrateApp();
    }
    this.privacyChecked = true;
  }

  aboutToDisappear(): void {
    BreakpointSystem.unregister();
  }

  private async hydrateApp(): Promise<void> {
    if (this.hasHydratedApp) {
      return;
    }
    this.settings = await Prefs.loadSettings();
    await ScoreSyncService.hydrate(this.appState);
    await LocationService.hydrate(this.appState);
    await LocationService.refreshPermissionStatus(this.appState);
    if (this.isLogin && this.appState.pendingCount > 0) {
      ScoreSyncService.scheduleSync(this.appState);
    }
    this.hasHydratedApp = true;
  }

  onBackPress(): boolean {
    // 账号 / H5 等 NavDestination 在栈上 → 交给 Navigation 正常出栈
    if (this.navStack.size() > 0) {
      return false;
    }
    if (!this.privacyAccepted) {
      this.exitApp();
      return true;
    }
    // 排名 / 我的 页：返回首页，不退出应用
    if (this.currentTab !== 0) {
      this.switchToHome();
      return true;
    }
    // 首页：第一次返回手势弹出挽留框；框内再划一次（onWillDismiss PRESS_BACK）才退出
    this.exitDialog.open();
    return true;
  }

  private exitApp(): void {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    ctx.terminateSelf();
  }

  private async acceptPrivacyConsent(): Promise<void> {
    await Prefs.savePrivacyConsentAccepted(true);
    await this.hydrateApp();
    this.privacyAccepted = true;
    this.privacyChecked = true;
  }

  private openPrivacyPolicy(): void {
    this.navStack.pushPathByName('web', new WebParam('隐私政策', 'privacy'));
  }

  private openUserAgreement(): void {
    this.navStack.pushPathByName('web', new WebParam('用户协议', 'agreement'));
  }

  // 排名/我的 页左滑返回首页
  private switchToHome(): void {
    if (this.currentTab !== 0) {
      this.currentTab = 0;
      this.refreshHomeOnEnter();
    }
  }

  // 进入首页时拉取最新个人数据（onChange 与手势/返回键路径可能先后触发，1s 内只拉一次）
  private refreshHomeOnEnter(): void {
    if (!this.isLogin) {
      return;
    }
    const now = Date.now();
    if (now - this.lastHomeRefreshMs < 1000) {
      return;
    }
    this.lastHomeRefreshMs = now;
    ScoreSyncService.refreshProfile(this.appState);
  }

  private isLargeScreen(): boolean {
    return this.breakpoint === BreakpointTypeEnum.LG;
  }

  @Builder
  pageMap(name: string, params: Object) {
    if (name === 'account') {
      if (this.isLogin) {
        AccountPage()
      } else {
        QuickLoginRoot()
      }
    } else if (name === 'web') {
      WebPage()
    }
  }

  @Builder
  tabBarItem(title: string, icon: string, index: number) {
    Column({ space: 3 }) {
      Text(icon)
        .fontSize(18)
        .opacity(this.currentTab === index ? 1 : 0.75)
      Text(title)
        .fontSize(11)
        .fontColor(this.currentTab === index ? AppConstants.BRAND_COLOR : AppConstants.TEXT_TERTIARY)
        .fontWeight(this.currentTab === index ? FontWeight.Medium : FontWeight.Regular)
        .maxLines(1)
    }
    .width('100%')
    .height(56)
    .justifyContent(FlexAlign.Center)
  }

  build() {
    Navigation(this.navStack) {
      if (!this.privacyChecked) {
        Column() {
        }
          .width('100%')
          .height('100%')
          .backgroundColor(AppConstants.BG_COLOR)
      } else if (!this.privacyAccepted) {
        PrivacyConsentDialog({
          onAgree: () => {
            this.acceptPrivacyConsent();
          },
          onExit: () => {
            this.exitApp();
          },
          onOpenPrivacy: () => {
            this.openPrivacyPolicy();
          },
          onOpenAgreement: () => {
            this.openUserAgreement();
          }
        })
      } else {
        Tabs({
          barPosition: this.isLargeScreen() ? BarPosition.Start : BarPosition.End,
          index: this.currentTab
        }) {
          TabContent() {
            Column() {
              HomeView()
                .layoutWeight(1)
              BannerAd()
            }
            .width('100%')
            .height('100%')
          }
          .tabBar(this.tabBarItem('首页', '🏠', 0))

          TabContent() {
            Column() {
              Column() {
                RankView()
              }
              .layoutWeight(1)
              BannerAd()
            }
            .width('100%')
            .height('100%')
            .gesture(PanGesture({ fingers: 1, direction: PanDirection.Left, distance: 60 })
              .onActionStart(() => {
                this.switchToHome();
              }))
          }
          .tabBar(this.tabBarItem('排名', '🏆', 1))

          TabContent() {
            Column() {
              Column() {
                MineView()
              }
              .layoutWeight(1)
              BannerAd()
            }
            .width('100%')
            .height('100%')
            .gesture(PanGesture({ fingers: 1, direction: PanDirection.Left, distance: 60 })
              .onActionStart(() => {
                this.switchToHome();
              }))
          }
          .tabBar(this.tabBarItem('我的', '👤', 2))
        }
        .onChange((index: number) => {
          this.currentTab = index;
          if (index === 0) {
            this.refreshHomeOnEnter();
          } else if (index === 1) {
            // 进入排名页：通知 RankView 自动刷新榜单（RankView 内部节流去重）
            AppStorage.setOrCreate('rankEnterTick', Date.now());
          }
        })
        .vertical(this.isLargeScreen())
        .barWidth(this.isLargeScreen() ? 96 : '100%')
        .barHeight(this.isLargeScreen() ? '100%' : 64)
        .barMode(this.isLargeScreen() ? BarMode.Scrollable : BarMode.Fixed,
          { nonScrollableLayoutStyle: LayoutStyle.ALWAYS_CENTER })
        .scrollable(false)
        .backgroundColor(AppConstants.BG_COLOR)
      }
    }
    .navDestination(this.pageMap)
    .hideTitleBar(true)
    .mode(NavigationMode.Stack)
  }
}
