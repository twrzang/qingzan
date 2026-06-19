import { AppConstants, AppSettings, AppState, LocationService, Prefs, ScoreSyncService } from 'common';
import { HomeView } from './view/HomeView';
import { RankView } from './view/RankView';
import { MineView } from './view/MineView';
import { AccountPage } from './AccountPage';
import { WebPage } from './WebPage';

@Entry
@Component
struct Index {
  @Provide('navStack') navStack: NavPathStack = new NavPathStack();
  @Provide('settings') settings: AppSettings = new AppSettings();
  @Provide('appState') appState: AppState = new AppState();
  @State currentTab: number = 0;

  async aboutToAppear(): Promise<void> {
    this.settings = await Prefs.loadSettings();
    await ScoreSyncService.hydrate(this.appState);
    await LocationService.hydrate(this.appState);
    await LocationService.refreshPermissionStatus(this.appState);
    if (this.appState.isLogin && this.appState.pendingCount > 0) {
      ScoreSyncService.scheduleSync(this.appState);
    }
  }

  @Builder
  pageMap(name: string) {
    if (name === 'account') {
      AccountPage()
    } else if (name === 'web') {
      WebPage()
    }
  }

  @Builder
  tabBarItem(title: string, icon: string, index: number) {
    Column({ space: 3 }) {
      Text(icon)
        .fontSize(20)
        .opacity(this.currentTab === index ? 1 : 0.75)
      Text(title)
        .fontSize(11)
        .fontColor(this.currentTab === index ? AppConstants.BRAND_COLOR : AppConstants.TEXT_TERTIARY)
        .fontWeight(this.currentTab === index ? FontWeight.Medium : FontWeight.Regular)
    }
    .width('100%')
    .padding({ top: 6, bottom: 4 })
  }

  build() {
    Navigation(this.navStack) {
      Tabs({ barPosition: BarPosition.End, index: this.currentTab }) {
        TabContent() {
          HomeView()
        }
        .tabBar(this.tabBarItem('首页', '🏠', 0))

        TabContent() {
          RankView()
        }
        .tabBar(this.tabBarItem('排名', '🏆', 1))

        TabContent() {
          MineView()
        }
        .tabBar(this.tabBarItem('我的', '👤', 2))
      }
      .onChange((index: number) => {
        this.currentTab = index;
      })
      .barHeight(60)
      .scrollable(false)
      .backgroundColor(AppConstants.BG_COLOR)
    }
    .navDestination(this.pageMap)
    .hideTitleBar(true)
    .mode(NavigationMode.Stack)
  }
}
