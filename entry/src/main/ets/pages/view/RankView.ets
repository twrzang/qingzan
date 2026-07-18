import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import {
  Api, AppConstants, AppState, LeaderboardItem, LeaderboardKind, LeaderboardResponse, LocationAuthStatus, LocationService,
  ScoreSyncService
} from 'common';

/**
 * 排行榜：省份榜（上）+ 个人榜（下）上下平铺，不再用 Tab 切换。
 * - 省份榜：与登录无关，直接展示排名一二三的省份；
 * - 个人榜：未登录时提示去登录，登录后展示个人名次。
 */
@Component
export struct RankView {
  @Consume('navStack') navStack: NavPathStack;
  @Consume('appState') appState: AppState;
  @StorageProp('isLogin') isLogin: boolean = false;
  // 进入排名页版本号：Index 切到本 tab 时 bump，触发静默刷新（Tabs 子页常驻，aboutToAppear 只有首次会跑）
  @StorageProp('rankEnterTick') @Watch('onRankEnter') rankEnterTick: number = 0;
  @State personalData: LeaderboardResponse = new LeaderboardResponse();
  @State provinceData: LeaderboardResponse = new LeaderboardResponse();
  @State personalLoading: boolean = false;
  @State provinceLoading: boolean = false;
  @State refreshing: boolean = false;
  @State personalError: string = '';
  @State provinceError: string = '';
  @State provinceBusy: boolean = false;
  private personalPage: number = 1;
  private provincePage: number = 1;
  private lastAutoRefreshMs: number = 0;
  // 本轮刷新中是否有榜单请求失败（loadPage 对已有旧数据的失败静默保留，靠它把失败暴露给主动刷新）
  private refreshFailed: boolean = false;

  async aboutToAppear(): Promise<void> {
    await this.reloadAll();
  }

  onRankEnter(): void {
    const now = Date.now();
    // 1s 仅用于去重同一次进入的重复触发；同步在途时 autoRefresh 内部会等它落库后再拉榜
    if (now - this.lastAutoRefreshMs < 1000) {
      return;
    }
    this.lastAutoRefreshMs = now;
    this.autoRefresh();
  }

  // 进入排名页的静默刷新：先把待同步成绩推上去，再重拉两个榜；不拉起下拉刷新动画、失败不打扰
  private async autoRefresh(): Promise<void> {
    if (this.isLogin) {
      await ScoreSyncService.refreshProfile(this.appState);
    }
    await this.reloadAll();
  }

  // 省份榜与登录无关，始终加载；个人榜仅登录后加载
  private async reloadAll(): Promise<void> {
    const tasks: Promise<void>[] = [];
    tasks.push(this.loadPage(LeaderboardKind.PROVINCE, 1));
    if (this.isLogin) {
      tasks.push(this.loadPage(LeaderboardKind.PERSONAL, 1));
    }
    await Promise.all(tasks);
  }

  private async refreshAll(): Promise<void> {
    this.refreshing = true;
    this.refreshFailed = false;
    try {
      if (this.isLogin) {
        await ScoreSyncService.refreshProfile(this.appState);
      }
      await this.reloadAll();
      // 主动下拉刷新失败时明确提示，避免「数据没变」被误读为服务器没更新
      if (this.refreshFailed) {
        promptAction.showToast({ message: '刷新失败，请检查网络后重试' });
      }
    } finally {
      this.refreshing = false;
    }
  }

  private dataOf(kind: LeaderboardKind): LeaderboardResponse {
    return kind === LeaderboardKind.PERSONAL ? this.personalData : this.provinceData;
  }

  private loadingOf(kind: LeaderboardKind): boolean {
    return kind === LeaderboardKind.PERSONAL ? this.personalLoading : this.provinceLoading;
  }

  private errorOf(kind: LeaderboardKind): string {
    return kind === LeaderboardKind.PERSONAL ? this.personalError : this.provinceError;
  }

  // 个人榜列表：前 100 名（第 1~100 名，平铺成列表，不再用领奖台）
  private topList(kind: LeaderboardKind): LeaderboardItem[] {
    return this.dataOf(kind).list.slice(0, 100);
  }

  private scoreText(score: number): string {
    return `${score} 次`;
  }

  private async loadPage(kind: LeaderboardKind, page: number): Promise<void> {
    if (kind === LeaderboardKind.PERSONAL) {
      this.personalLoading = true;
      this.personalError = '';
    } else {
      this.provinceLoading = true;
      this.provinceError = '';
    }
    try {
      const data = await Api.getLeaderboard(kind, page);
      if (kind === LeaderboardKind.PERSONAL) {
        this.personalData = page === 1 ? data : this.mergeData(this.personalData, data);
        this.personalPage = page;
      } else {
        this.provinceData = page === 1 ? data : this.mergeData(this.provinceData, data);
        this.provincePage = page;
      }
    } catch (_) {
      this.refreshFailed = true;
      // 已有榜单数据时（刷新/换定位等偶发失败）保留旧数据、不报错；仅在完全无数据时才提示失败
      if (kind === LeaderboardKind.PERSONAL) {
        this.personalError = this.personalData.list.length === 0 ? '个人榜加载失败，请稍后重试' : '';
      } else {
        this.provinceError = this.provinceData.list.length === 0 ? '省份榜加载失败，请稍后重试' : '';
      }
    } finally {
      if (kind === LeaderboardKind.PERSONAL) {
        this.personalLoading = false;
      } else {
        this.provinceLoading = false;
      }
    }
  }

  private mergeData(current: LeaderboardResponse, next: LeaderboardResponse): LeaderboardResponse {
    const merged = new LeaderboardResponse();
    merged.mine = next.mine;
    merged.list = current.list.concat(next.list);
    merged.hasMore = next.hasMore;
    merged.cursor = next.cursor;
    merged.updatedAt = next.updatedAt;
    return merged;
  }

  private loadMore(kind: LeaderboardKind): void {
    if (this.loadingOf(kind)) {
      return;
    }
    const nextPage = (kind === LeaderboardKind.PERSONAL ? this.personalPage : this.provincePage) + 1;
    this.loadPage(kind, nextPage);
  }

  private async requestProvinceAccess(): Promise<void> {
    if (!this.isLogin) {
      this.navStack.pushPathByName('account', undefined);
      return;
    }
    if (this.provinceBusy) {
      return;
    }
    this.provinceBusy = true;
    promptAction.showToast({ message: '正在申请定位权限…' });
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const ok = await LocationService.ensureProvince(ctx, this.appState);
      if (ok) {
        promptAction.showToast({ message: `已识别到 ${this.appState.provinceName}` });
        await this.loadPage(LeaderboardKind.PROVINCE, 1);
      } else {
        promptAction.showToast({ message: this.provinceAccessMessage() });
      }
    } catch (_) {
      promptAction.showToast({ message: '定位失败，请稍后重试' });
    } finally {
      this.provinceBusy = false;
    }
  }

  private provinceAccessMessage(): string {
    if (this.appState.locationAuthStatus === LocationAuthStatus.SWITCH_OFF) {
      return '请先开启系统定位开关';
    }
    if (this.appState.locationAuthStatus === LocationAuthStatus.DENIED) {
      return '定位未授权，省榜资格暂未激活';
    }
    if (this.appState.locationAuthStatus === LocationAuthStatus.FAILED) {
      return '省份识别失败，请稍后重试';
    }
    return '省榜资格暂未激活';
  }

  build() {
    Column() {
      Text('排行榜')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppConstants.TEXT_PRIMARY)
        .width('100%')
        .maxLines(1)
        .padding({ left: 16, right: 16, top: 14, bottom: 4 })

      Refresh({ refreshing: $$this.refreshing }) {
        Scroll() {
          Column({ space: 16 }) {
            // ===== 省份榜（与登录无关，直接展示一二三）=====
            this.sectionHeader('🏆 省份榜', '看看哪个省最能赞')
            this.boardCard(LeaderboardKind.PROVINCE)

            // ===== 个人榜（未登录提示去登录）=====
            Column({ space: 2 }) {
              Text('👤 个人榜')
                .fontSize(17)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppConstants.TEXT_PRIMARY)
                .maxLines(1)
              if (!this.isLogin) {
                Text('登录后保存并查看你的累计成绩')
                  .fontSize(12)
                  .fontColor(AppConstants.TEXT_TERTIARY)
                  .maxLines(1)
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding({ left: 6, top: 4 })
            if (this.isLogin) {
              Column() {
                this.boardCard(LeaderboardKind.PERSONAL)
              }
              .width('100%')
              .onAppear(() => {
                // 登录后首次进入个人榜（含「去登录」返回本页）自动拉取一次
                if (this.personalData.list.length === 0 && !this.personalLoading) {
                  this.loadPage(LeaderboardKind.PERSONAL, 1);
                }
              })
            } else {
              this.loginPromptCard()
            }
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 4, bottom: 96 })
        }
        .scrollBar(BarState.Off)
        .width('100%')
        .height('100%')
      }
      .layoutWeight(1)
      .pullToRefresh(true)
      .onRefreshing(() => {
        this.refreshAll();
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppConstants.BG_COLOR)
  }

  @Builder
  sectionHeader(title: string, subtitle: string) {
    Column({ space: 2 }) {
      Text(title)
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppConstants.TEXT_PRIMARY)
        .maxLines(1)
      Text(subtitle)
        .fontSize(12)
        .fontColor(AppConstants.TEXT_TERTIARY)
        .maxLines(1)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 6, top: 4 })
  }

  @Builder
  boardCard(kind: LeaderboardKind) {
    Column({ space: 12 }) {
      // 个人榜显示「我的成绩」卡；省份榜只展示前三名，不显示
      if (kind === LeaderboardKind.PERSONAL) {
        this.mineCard(kind)
      }
      // 领奖台（前三名）：仅省份榜（不足三名用占位）；个人榜改为下方完整列表
      if (kind === LeaderboardKind.PROVINCE) {
        Row({ space: 8 }) {
          this.podiumSlot(kind, 1, 88, '🥈')
          this.podiumSlot(kind, 0, 118, '🥇')
          this.podiumSlot(kind, 2, 74, '🥉')
        }
        .width('100%')
        .alignItems(VerticalAlign.Bottom)
        .justifyContent(FlexAlign.Center)
        .padding({ top: 4 })
      }
      // 个人榜：「我的个人榜成绩」下方列出前 100 名（无数据用 -- 表示）
      if (kind === LeaderboardKind.PERSONAL) {
        Column() {
          this.tableHeader(kind)
          if (this.dataOf(kind).list.length === 0) {
            Row() {
              Text(this.loadingOf(kind) ? '加载中…' : '--')
                .fontSize(15)
                .fontColor(AppConstants.TEXT_TERTIARY)
                .layoutWeight(1)
                .textAlign(TextAlign.Center)
                .maxLines(1)
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 18, bottom: 18 })
            Divider().color('#F2F4F7')
          }
          ForEach(this.topList(kind), (item: LeaderboardItem) => {
            Row({ space: 12 }) {
              Text(`${item.rank}`)
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppConstants.TEXT_TERTIARY)
                .width(52)
              Text(item.displayName)
                .fontSize(15)
                .fontColor(AppConstants.TEXT_PRIMARY)
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.scoreText(item.score))
                .fontSize(14)
                .fontColor(AppConstants.TEXT_SECONDARY)
                .width(72)
                .textAlign(TextAlign.End)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 14, bottom: 14 })
            Divider().color('#F2F4F7')
            // key 必须含 score：否则名次+昵称不变而次数变化时，ForEach 判为同一项、复用旧行不刷新次数
          }, (item: LeaderboardItem) => `${kind}_${item.rank}_${item.displayName}_${item.score}`)

          // 只展示前 100 名：已满 100 则不再「查看更多」
          if (this.dataOf(kind).hasMore && this.dataOf(kind).list.length < 100) {
            Text(this.loadingOf(kind) ? '加载中…' : '查看更多')
              .fontSize(14)
              .fontColor(AppConstants.BRAND_COLOR)
              .padding(16)
              .onClick(() => {
                this.loadMore(kind);
              })
          } else if (this.dataOf(kind).updatedAt.length > 0) {
            Text(`最近更新 ${this.dataOf(kind).updatedAt}`)
              .fontSize(11)
              .fontColor(AppConstants.TEXT_TERTIARY)
              .padding({ top: 8, bottom: 16 })
          }
        }
        .borderRadius(18)
        .backgroundColor(Color.White)
        .clip(true)
      }

      // 仅在「没有任何榜单数据」时才提示加载失败；已经有榜单（如前三名已出来）就不再显示错误，
      // 避免后续刷新/切换定位偶发失败时，榜单已展示却仍叠加「加载失败」的矛盾提示
      if (this.errorOf(kind).length > 0 && this.dataOf(kind).list.length === 0) {
        this.errorRow(kind)
      }
      // 省份榜：未激活定位资格时给个轻提示（参与省榜），不影响前三名展示
      if (kind === LeaderboardKind.PROVINCE && !this.appState.locationEligible) {
        this.provinceHint()
      }
    }
    .width('100%')
  }

  @Builder
  tableHeader(kind: LeaderboardKind) {
    Row({ space: 12 }) {
      Text('名次')
        .fontSize(12)
        .fontColor(AppConstants.TEXT_TERTIARY)
        .width(52)
      Text(kind === LeaderboardKind.PERSONAL ? '昵称' : '省份')
        .fontSize(12)
        .fontColor(AppConstants.TEXT_TERTIARY)
        .layoutWeight(1)
        .maxLines(1)
      Text('次数')
        .fontSize(12)
        .fontColor(AppConstants.TEXT_TERTIARY)
        .width(72)
        .textAlign(TextAlign.End)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 10 })
    .backgroundColor('#FFF8F5')
  }

  @Builder
  mineCard(kind: LeaderboardKind) {
    Row() {
      Column({ space: 5 }) {
        Text(kind === LeaderboardKind.PERSONAL ? '我的个人榜成绩' : '我的省份榜成绩')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppConstants.TEXT_PRIMARY)
          .maxLines(1)
        // 本卡片仅登录后可见（boardCard(PERSONAL) 在 isLogin 分支内），文案按登录态口径展示
        Text(this.appState.locationEligible
          ? `当前归属 ${this.appState.provinceName}，累计成绩已自动保存`
          : '你的累计成绩已自动保存')
          .fontSize(12)
          .fontColor(AppConstants.TEXT_TERTIARY)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

      }
      .layoutWeight(1)
      Column({ space: 4 }) {
        Text(this.dataOf(kind).mine.rank > 0 ? `第 ${this.dataOf(kind).mine.rank} 名` : '--')
          .fontSize(20)
          .fontColor(AppConstants.BRAND_COLOR)
          .fontWeight(FontWeight.Bold)
          .maxLines(1)
        Text(this.dataOf(kind).mine.rank > 0 ? this.scoreText(this.dataOf(kind).mine.score) : '--')
          .fontSize(12)
          .fontColor(AppConstants.TEXT_SECONDARY)
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.End)
      .constraintSize({ minWidth: 72 })
    }
    .width('100%')
    .padding(16)
    .borderRadius(18)
    .backgroundColor(Color.White)
  }

  @Builder
  errorRow(kind: LeaderboardKind) {
    Row({ space: 10 }) {
      Text(this.errorOf(kind))
        .fontSize(13)
        .fontColor(AppConstants.TEXT_SECONDARY)
        .layoutWeight(1)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Button('重试')
        .height(34)
        .fontSize(13)
        .backgroundColor(AppConstants.BRAND_COLOR)
        .onClick(() => {
          this.loadPage(kind, 1);
        })
    }
    .width('100%')
    .padding(14)
    .borderRadius(16)
    .backgroundColor(Color.White)
  }

  @Builder
  provinceHint() {
    Row({ space: 10 }) {
      Text('开启定位即可参与省份榜，为你所在的省助力')
        .fontSize(12)
        .fontColor(AppConstants.TEXT_SECONDARY)
        .layoutWeight(1)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Button(this.provinceBusy ? '申请中…' : '开启')
        .height(32)
        .fontSize(13)
        .backgroundColor(AppConstants.BRAND_COLOR)
        .onClick(() => {
          this.requestProvinceAccess();
        })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    .borderRadius(14)
    .backgroundColor('#FFF8F5')
  }

  @Builder
  loginPromptCard() {
    Column({ space: 12 }) {
      Text('登录后查看个人榜')
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppConstants.TEXT_PRIMARY)
        .textAlign(TextAlign.Center)
        .maxLines(2)
      Text('现在先玩游客模式，登录后可进入个人榜并保留累计成绩。')
        .fontSize(13)
        .fontColor(AppConstants.TEXT_SECONDARY)
        .textAlign(TextAlign.Center)
        .maxLines(3)
      Button('去登录')
        .height(42)
        .width('60%')
        .backgroundColor(AppConstants.BRAND_COLOR)
        .onClick(() => {
          this.navStack.pushPathByName('account', undefined);
        })
    }
    .width('100%')
    .padding(24)
    .borderRadius(18)
    .backgroundColor(Color.White)
  }

  @Builder
  podiumSlot(kind: LeaderboardKind, index: number, height: number, medal: string) {
    if (this.dataOf(kind).list.length > index) {
      this.podium(kind, index, height, medal)
    } else {
      this.podiumPlaceholder(height, medal)
    }
  }

  @Builder
  podiumPlaceholder(height: number, medal: string) {
    Column({ space: 6 }) {
      Text(medal)
        .fontSize(28)
        .opacity(0.28)
      Text('待上榜')
        .fontSize(12)
        .fontColor(AppConstants.TEXT_TERTIARY)
        .maxLines(1)
      Text('--')
        .fontSize(11)
        .fontColor(AppConstants.TEXT_TERTIARY)
      Column()
        .width('100%')
        .height(height)
        .borderRadius({ topLeft: 10, topRight: 10 })
        .backgroundColor('#F1F3F5')
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  podium(kind: LeaderboardKind, index: number, height: number, medal: string) {
    // 直接读 this.dataOf(kind).list[index]（组件 @State），不把 item 作为值参传入——
    // @Builder 值参不建立响应依赖，次数变化时领奖台不会刷新（与个人榜 mineCard 直接读状态一致）
    Column({ space: 6 }) {
      Text(medal).fontSize(28)
      Text(this.dataOf(kind).list[index].avatar.length > 0 ? this.dataOf(kind).list[index].avatar : '⭐').fontSize(22)
      Text(this.dataOf(kind).list[index].displayName)
        .fontSize(12)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(this.scoreText(this.dataOf(kind).list[index].score))
        .fontSize(11)
        .fontColor(AppConstants.TEXT_TERTIARY)
      Column()
        .width('100%')
        .height(height)
        .borderRadius({ topLeft: 10, topRight: 10 })
        .linearGradient({
          angle: 180,
          colors: [[AppConstants.BRAND_COLOR, 0], ['#FFD6C4', 1]]
        })
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
  }
}
