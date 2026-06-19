import { common } from '@kit.AbilityKit';
import {
  Api, AppConstants, AppState, LeaderboardItem, LeaderboardKind, LeaderboardResponse, LocationAuthStatus, LocationService
} from 'common';

@Component
export struct RankView {
  @Consume('navStack') navStack: NavPathStack;
  @Consume('appState') appState: AppState;
  @State activeKind: LeaderboardKind = LeaderboardKind.PERSONAL;
  @State personalData: LeaderboardResponse = new LeaderboardResponse();
  @State provinceData: LeaderboardResponse = new LeaderboardResponse();
  @State loading: boolean = false;
  private personalPage: number = 1;
  private provincePage: number = 1;

  async aboutToAppear(): Promise<void> {
    await this.loadCurrent(true);
  }

  private currentData(): LeaderboardResponse {
    return this.activeKind === LeaderboardKind.PERSONAL ? this.personalData : this.provinceData;
  }

  private top3(data: LeaderboardResponse): LeaderboardItem[] {
    return data.list.slice(0, 3);
  }

  private rest(data: LeaderboardResponse): LeaderboardItem[] {
    return data.list.slice(3);
  }

  private async loadCurrent(forceReload: boolean): Promise<void> {
    if (!this.canShowCurrentBoard()) {
      return;
    }
    const hasLoaded = this.currentData().list.length > 0;
    if (hasLoaded && !forceReload) {
      return;
    }
    await this.loadPage(this.activeKind, 1);
  }

  private canShowCurrentBoard(): boolean {
    if (this.activeKind === LeaderboardKind.PERSONAL) {
      return this.appState.isLogin;
    }
    return this.appState.isLogin && this.appState.locationEligible;
  }

  private async loadPage(kind: LeaderboardKind, page: number): Promise<void> {
    this.loading = true;
    try {
      const data = await Api.getLeaderboard(kind, page, this.appState.provinceName);
      if (kind === LeaderboardKind.PERSONAL) {
        if (page === 1) {
          this.personalData = data;
        } else {
          this.personalData = this.mergeData(this.personalData, data);
        }
        this.personalPage = page;
      } else {
        if (page === 1) {
          this.provinceData = data;
        } else {
          this.provinceData = this.mergeData(this.provinceData, data);
        }
        this.provincePage = page;
      }
    } finally {
      this.loading = false;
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

  private async activateProvinceBoard(): Promise<void> {
    if (!this.appState.isLogin) {
      this.activeKind = LeaderboardKind.PROVINCE;
      return;
    }
    if (!this.appState.locationEligible) {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const ok = await LocationService.ensureProvince(ctx, this.appState);
      if (!ok) {
        this.activeKind = LeaderboardKind.PROVINCE;
        return;
      }
    }
    this.activeKind = LeaderboardKind.PROVINCE;
    await this.loadCurrent(true);
  }

  private switchKind(kind: LeaderboardKind): void {
    if (kind === LeaderboardKind.PROVINCE) {
      this.activateProvinceBoard();
      return;
    }
    this.activeKind = LeaderboardKind.PERSONAL;
    this.loadCurrent(false);
  }

  private requestProvinceAccess(): void {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    LocationService.ensureProvince(ctx, this.appState).then((ok: boolean) => {
      if (ok) {
        this.loadCurrent(true);
      }
    });
  }

  build() {
    Column({ space: 14 }) {
      Column({ space: 12 }) {
        Text('排行榜')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppConstants.TEXT_PRIMARY)
          .width('100%')
        Row({ space: 10 }) {
          this.switchTab('个人榜', LeaderboardKind.PERSONAL)
          this.switchTab('省份榜', LeaderboardKind.PROVINCE)
        }
        .width('100%')
      }
      .padding({ left: 16, right: 16, top: 14 })

      if (!this.appState.isLogin) {
        this.permissionCard(
          '登录后保存个人成绩',
          '现在先玩游客模式，登录后可进入个人榜并保留累计成绩。',
          '去登录',
          () => {
            this.navStack.pushPathByName('account', undefined);
          }
        )
      } else if (this.activeKind === LeaderboardKind.PROVINCE && !this.appState.locationEligible) {
        this.permissionCard(
          '开启定位后参与省份榜',
          '不开定位也能继续玩和看个人成绩；授权成功后，只有之后新增的成绩才会计入省份榜。',
          this.appState.locationAuthStatus === LocationAuthStatus.DENIED ? '重新授权定位' : '开启省榜',
          () => {
            this.requestProvinceAccess();
          }
        )
      } else {
        Scroll() {
          Column({ space: 12 }) {
            this.mineCard()
            if (this.currentData().list.length >= 3) {
              Row({ space: 8 }) {
                this.podium(this.top3(this.currentData())[1], 90, '🥈')
                this.podium(this.top3(this.currentData())[0], 122, '🥇')
                this.podium(this.top3(this.currentData())[2], 76, '🥉')
              }
              .width('100%')
              .alignItems(VerticalAlign.Bottom)
              .justifyContent(FlexAlign.Center)
              .padding({ top: 10 })
            }

            Column() {
              ForEach(this.rest(this.currentData()), (item: LeaderboardItem) => {
                Row({ space: 12 }) {
                  Text(`${item.rank}`)
                    .fontSize(15)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(AppConstants.TEXT_TERTIARY)
                    .width(32)
                  Text(item.avatar.length > 0 ? item.avatar : '⭐')
                    .fontSize(18)
                  Column({ space: 3 }) {
                    Text(item.displayName)
                      .fontSize(15)
                      .fontColor(AppConstants.TEXT_PRIMARY)
                    if (this.activeKind === LeaderboardKind.PROVINCE) {
                      Text('省份战队')
                        .fontSize(11)
                        .fontColor(AppConstants.TEXT_TERTIARY)
                    }
                  }
                  .layoutWeight(1)
                  Text(`${item.score} 次`)
                    .fontSize(14)
                    .fontColor(AppConstants.TEXT_SECONDARY)
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 14, bottom: 14 })
                Divider().color('#F2F4F7')
              }, (item: LeaderboardItem) => `${item.rank}_${item.displayName}`)

              if (this.currentData().hasMore) {
                Text(this.loading ? '加载中…' : '查看更多')
                  .fontSize(14)
                  .fontColor(AppConstants.BRAND_COLOR)
                  .padding(16)
                  .onClick(() => {
                    if (!this.loading) {
                      const nextPage = this.activeKind === LeaderboardKind.PERSONAL ? this.personalPage + 1 : this.provincePage + 1;
                      this.loadPage(this.activeKind, nextPage);
                    }
                  })
              } else if (this.currentData().updatedAt.length > 0) {
                Text(`最近更新 ${this.currentData().updatedAt}`)
                  .fontSize(11)
                  .fontColor(AppConstants.TEXT_TERTIARY)
                  .padding({ top: 8, bottom: 16 })
              }
            }
            .borderRadius(18)
            .backgroundColor(Color.White)
            .clip(true)
          }
          .padding({ left: 16, right: 16, bottom: 96 })
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppConstants.BG_COLOR)
  }

  @Builder
  switchTab(title: string, kind: LeaderboardKind) {
    Text(title)
      .fontSize(14)
      .fontWeight(this.activeKind === kind ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.activeKind === kind ? Color.White : AppConstants.TEXT_SECONDARY)
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      .borderRadius(16)
      .backgroundColor(this.activeKind === kind ? AppConstants.BRAND_COLOR : Color.White)
      .onClick(() => {
        this.switchKind(kind);
      })
  }

  @Builder
  mineCard() {
    Row() {
      Column({ space: 5 }) {
        Text(this.activeKind === LeaderboardKind.PERSONAL ? '我的个人榜成绩' : '我的省份榜成绩')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppConstants.TEXT_PRIMARY)
        Text(this.activeKind === LeaderboardKind.PERSONAL
          ? '登录后你的累计成绩会自动保存'
          : `当前归属 ${this.appState.provinceName}，只统计激活资格后的新增成绩`)
          .fontSize(12)
          .fontColor(AppConstants.TEXT_TERTIARY)
      }
      Blank()
      Column({ space: 4 }) {
        Text(this.currentData().mine.rank > 0 ? `第 ${this.currentData().mine.rank} 名` : '--')
          .fontSize(20)
          .fontColor(AppConstants.BRAND_COLOR)
          .fontWeight(FontWeight.Bold)
        Text(`${this.currentData().mine.score} 次`)
          .fontSize(12)
          .fontColor(AppConstants.TEXT_SECONDARY)
      }
      .alignItems(HorizontalAlign.End)
    }
    .width('100%')
    .padding(16)
    .borderRadius(18)
    .backgroundColor(Color.White)
  }

  @Builder
  permissionCard(title: string, desc: string, buttonText: string, onTap: () => void) {
    Column({ space: 12 }) {
      Text(title)
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppConstants.TEXT_PRIMARY)
      Text(desc)
        .fontSize(13)
        .fontColor(AppConstants.TEXT_SECONDARY)
        .textAlign(TextAlign.Center)
      Button(buttonText)
        .height(42)
        .backgroundColor(AppConstants.BRAND_COLOR)
        .onClick(onTap)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .padding({ left: 28, right: 28, bottom: 88 })
  }

  @Builder
  podium(item: LeaderboardItem, height: number, medal: string) {
    Column({ space: 6 }) {
      Text(medal).fontSize(28)
      Text(item.avatar.length > 0 ? item.avatar : '⭐').fontSize(22)
      Text(item.displayName)
        .fontSize(12)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(`${item.score} 次`)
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
    .width(98)
    .alignItems(HorizontalAlign.Center)
  }
}
