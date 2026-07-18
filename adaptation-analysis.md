# 工程适配分析

生成时间：2026-07-15

## 任务范围

目标是为手机端主页面 `entry/src/main/ets/pages/Index.ets` 的底部 Tabs 栏上方增加华为鲸鸿动能横幅广告。实际工程根目录为 `QingZan/`；`wearable` 模块没有与手机端相同的 Tabs 主页面，因此本次广告接入范围限定为 `entry` 模块。

## EntryAbility 现状

- 已在 `onCreate` 使用 AppStorage 保存登录态和昵称。
- `onWindowStageCreate` 直接调用 `loadContent('pages/Index')`。
- 缺少 `AppStorage.setOrCreate('windowStage', windowStage)`。
- 缺少窗口级 `KeyboardAvoidMode.RESIZE` 默认值设置及默认值存储。
- 缺少 `avoidAreaChange` 监听及系统导航/状态栏避让数据存储。
- 缺少入口页断点监听初始化；当前 Index 的 Tabs 没有响应式属性联动。

## module.json5 现状

- `entry/src/main/module.json5` 的设备类型为 `phone`、`wearable`。
- 未声明 `orientation`、`supportWindowMode`、`minWindowWidth`、`minWindowHeight`、`preferMultiWindowOrientation`。
- 已声明 `ohos.permission.INTERNET`。
- 未声明 Ads Kit 获取 OAID 所需的 `ohos.permission.APP_TRACKING_CONSENT`，也没有对应的 `reason` 字符串资源。
- 产品目标 SDK 为 `5.0.0(12)`。

## 布局树

### `entry/src/main/ets/pages/Index.ets`（@Entry / @Component）

```text
Navigation [NavigationMode.Stack]
└── privacy conditional
    └── Tabs [barPosition=End, barHeight=64, scrollable=false, ← tabs]
        ├── TabContent：首页 → HomeView
        ├── TabContent：排名 → Column [100%] → RankView
        └── TabContent：我的 → Column [100%] → MineView
```

当前 Tab 栏为底部固定栏；需要增加广告时，三个 Tab 内容区均需改为 `内容 layoutWeight=1 + BannerAd`，使广告位于内容区底部并紧贴 Tabs 栏。Tabs 存在 M-1 强制项：lg 断点下五个属性必须同步切换为侧边导航。

### `entry/src/main/ets/pages/view/HomeView.ets`（@Component）

```text
Column [width=100%]
├── Stack [h=278vp] → 224vp 圆形动作区 [fixed size]
├── Row → 状态/同步操作
├── Row → 今日/累计/省份统计卡片
└── Row → 动作库/武器库卡片 + BindSheet [dialog/sheet]
```

### `entry/src/main/ets/pages/view/RankView.ets`（@Component）

```text
Column [width/height=100%]
├── Text 标题 [fixed padding]
└── Refresh [layoutWeight=1]
    └── Scroll [width/height=100%]
        └── Column → 省榜/个人榜/登录提示
```

### `entry/src/main/ets/pages/view/MineView.ets`（@Component）

```text
Scroll [width/height=100%]
└── Column [width=100%]
    ├── Column → 个人信息卡
    ├── Column → 定位与同步状态
    └── Column → 设置菜单
```

### 其他 UI 文件

- `entry/src/main/ets/pages/AccountPage.ets`：`Column → Scroll → Column`，包含 `TextInput` 和底部操作按钮；命中键盘触发器。
- `entry/src/main/ets/pages/WebPage.ets`：`NavDestination → Web`，全屏宽高。
- `entry/src/main/ets/pages/quicklogin/QuickLoginRoot.ets`：`NavDestination → Column`，固定图标/加载进度/按钮。
- `entry/src/main/ets/pages/quicklogin/QuickLoginPage.ets`：`Scroll → Column`，包含登录组件、Checkbox 和自定义协议弹窗；包含 `@CustomDialog`。
- `entry/src/main/ets/pages/quicklogin/WebPage.ets`：`Column → 标题 Row + Web`。
- `entry/src/main/ets/components/Dialogs.ets`：多个 `@Component` / `@CustomDialog`，以 Column/Row 组成按钮区和 TextArea；包含固定高度输入区。
- `entry/src/main/ets/components/GestureSheet.ets`：`Scroll → Column`，设置项 Row，BindSheet 内容。
- `entry/src/main/ets/components/WeaponSheet.ets`：`Scroll → Column → Grid-like Row`，BindSheet 内容。
- `wearable/src/main/ets/pages/WatchIndex.ets`：手表端 `Column` 主页面，无 Tabs。
- `wearable/src/main/ets/pages/WatchGesturePage.ets`：手表端 `List` 设置页，无 Tabs。
- `wearable/src/main/ets/pages/WatchWeaponPage.ets`：手表端 `List` 设置页，无 Tabs。

## 强制实现清单命中

- M-1 Tabs 侧边导航：命中 `entry/src/main/ets/pages/Index.ets`，需在 lg 断点同步更新 `barPosition`、`vertical`、`barWidth`、`barHeight`、`barMode`。
- M-2 EntryAbility 基础设施：始终命中，需补充窗口存储、键盘默认避让和 `avoidAreaChange` 监听。
- M-3 Navigation 分栏：当前已明确使用 `NavigationMode.Stack`，本次不新增分栏设计。
- M-4 布局修改：广告插入位置需使用弹性内容区，避免固定高度页面被广告挤出。
- M-5 开合连续：广告和 Tabs 不能通过重建改变当前 Tab；断点状态需由响应式状态驱动。

## Ads Kit 接入依据

- 使用 `@kit.AdsKit` 的 `AutoAdComponent`。
- 请求参数：`adType=8`，测试广告位使用华为文档提供的测试 ID；正式发布前替换为鲸鸿动能平台申请的正式广告位 ID。
- 广告尺寸：使用文档支持的 `360×57`，通过 `aspectRatio` 保持比例。
- 加载成功后显示，`onAdFail` / `onAdClose` 时隐藏。
- 申请 `ohos.permission.APP_TRACKING_CONSENT` 后获取 OAID；用户拒绝时仍可继续请求非个性化广告。

## 已知 UX 问题预检结果

- #5 底部导航栏遮挡风险：命中。现有 Tabs 有固定高度，EntryAbility 没有 `avoidAreaChange` 监听；将按 M-2 补齐窗口级监听。
- #7/#22 软键盘避让风险：命中。工程存在 `TextInput` / `TextArea`，但 EntryAbility 未设置 `KeyboardAvoidMode`；将设置全局 `RESIZE` 默认值。
- #24 px/lpx 尺寸风险：未检测到非零 `px` 或 `lpx` 字符串。
- #16 图片拉伸风险：未检测到 `ImageFit.Fill`。
- #19/#20/#21 摄像头风险：未检测到摄像头 API 调用。
- #30 Swiper 宽屏风险：未检测到 Swiper。
- 其他已知高风险信号：未检测到。

