# 轻赞 QingZan — HarmonyOS NEXT 应用

手势体感互动应用：挥动手机/手表触发武器音效与特效，参与区域战队排名。
本工程依据 Axure 原型（`轻赞.rp`）生成，目标 **HarmonyOS NEXT / API 12**，DevEco Studio 5.x 打开即可构建。

## 当前版本说明

- 当前主线优先推进手机端体验，多设备适配暂不作为本阶段主任务。
- V1 已冻结为 `游客玩法 + 个人榜 + 省份榜 + 自动定位归属省份`。
- 华为账号正式登录仍依赖服务端接入，客户端当前以入口预留和状态机准备为主。
- 更完整的产品与交互方案见 [docs/轻赞-App-PRD-UX-V3.md](/Users/ethannnnn/Desktop/qingzan/QingZan/docs/轻赞-App-PRD-UX-V3.md)。
- 服务端应用与华为账号接入方案见 [docs/轻赞-服务端-华为账号接入方案.md](/Users/ethannnnn/Desktop/qingzan/QingZan/docs/轻赞-服务端-华为账号接入方案.md)。

## 工程结构

```
QingZan/
├── AppScope/                 应用级配置（bundleName: com.qingzan.app）
├── common/                   HAR 共享模块（手机/手表复用）
│   └── src/main/ets/
│       ├── constants/        AppConstants：Mock 开关、BASE_URL、品牌色等
│       ├── model/            Models：武器/手势/排名/用户/设置 模型与静态配置
│       ├── api/              HttpClient + Api（Mock 可切换）
│       ├── service/          GestureDetector（传感器手势识别）
│       │                     SoundService（SoundPool 音效）
│       │                     VibratorHelper（振动反馈）
│       └── utils/            Prefs（preferences 持久化）
├── entry/                    手机端（phone/tablet）
│   └── src/main/ets/
│       ├── pages/Index.ets       底部 Tab（首页/排名/我的）+ Navigation
│       ├── pages/view/           HomeView / RankView / MineView
│       ├── pages/AccountPage.ets 登录 / 退出登录 / 注销账号
│       ├── pages/WebPage.ets     隐私政策、用户协议 H5 容器
│       └── components/           WeaponSheet / GestureSheet / Dialogs
└── wearable/                 手表端（wearable）
    └── src/main/ets/pages/   WatchIndex / WatchWeaponPage / WatchGesturePage
```

服务端工程位于仓库根目录 [qingzan-api](/Users/ethannnnn/Desktop/qingzan/qingzan-api)，后续用于部署到 Ubuntu 服务器。

## 核心实现

### 手势识别（common/service/GestureDetector.ets）
加速度计 + 陀螺仪 20ms 采样 → 低通滤波分离重力 → 线性加速度按重力方向分解为
**世界垂直分量 / 水平分量**（与持机朝向解耦）→ 结合角速度区分旋转类/平移类动作：

| 手势 | 物理动作 | 传感器特征 |
|---|---|---|
| 向上挥舞 | 持枪姿势，小臂 90° 抬起 | 垂直向上为主 |
| 向下挥舞 | 小臂与大臂 90° 弯曲后向下伸平 | 垂直向下为主 |
| 上下拍击 | 快速下拍 | 垂直向下、短促高峰 |
| 左右挥舞 | 横向甩剑 | 水平 + 高角速度或方向反转 |
| 张开双臂 | 手机从胸前水平向体侧打开 | 水平 + 低角速度 + 持续 ≥240ms |
| 向前挥拳 | 手机从胸前直线向前推出 | 水平 + 低角速度 + 短促 |

同族手势（向下挥舞/拍击、张开双臂/挥拳）特征接近，按用户当前选择的手势做倾向消歧
（`setPreferred`）。窗口早停 + 500ms 触发冷却，阈值常量集中在类顶部，真机调优只改常量。

**超级玛丽连击**（武器级逻辑，HomeView / WatchIndex 实现）：选中「超级玛丽」武器后，
前两次动作播放 `mario.mp3`，第三次播放结算音效 `mario_clear.mp3` 并将计数归零；
切换到其他武器时计数也会归零。

### 音效（common/service/SoundService.ets）
SoundPool（STREAM_USAGE_GAME）按需加载 `rawfile/sounds/*.wav` 并缓存。
当前 15 个音效为脚本生成的合成占位音，正式上线前替换为录音棚素材（同名覆盖即可）。

### 数据层（common/api/）
`AppConstants.USE_MOCK = true` 时全部走本地 Mock；后端就绪后置 false 并替换 `BASE_URL`。

## API 契约（与后端约定）

统一返回 `{ code: 0, msg: "", data: {...} }`，鉴权 `Authorization: Bearer <token>`。

| 方法 | 路径 | 说明 |
|---|---|---|
| POST | /api/v1/auth/sms | 开发调试验证码 `{phone}` |
| POST | /api/v1/auth/login | 开发调试登录 `{phone, code}` → `{token, user}` |
| POST | /api/v1/auth/huawei/login | 华为账号登录 `{authCode}` → `{token, user}` |
| POST | /api/v1/auth/logout | 退出登录 |
| DELETE | /api/v1/account | 注销账号 |
| GET | /api/v1/user/profile | 用户信息 |
| POST | /api/v1/user/location/resolve | 定位省份归属 |
| POST | /api/v1/score/sync | 批量同步点赞增量 `{batches}` |
| GET | /api/v1/leaderboard/personal?page= | 个人榜 |
| GET | /api/v1/leaderboard/province?page= | 省份榜 |
| POST | /api/v1/feedback | 意见反馈 `{content, contact}` |

## 权限

| 权限 | 用途 |
|---|---|
| ohos.permission.ACCELEROMETER / GYROSCOPE | 手势识别（normal 级，声明即用） |
| ohos.permission.VIBRATE | 振动反馈 |
| ohos.permission.INTERNET | API 请求、线上 H5（仅手机端） |
| ohos.permission.APPROXIMATELY_LOCATION | 自动判定省份榜归属，不支持手动选省 |

## 上线前待办

- [ ] 音效已替换为正式 mp3（SoundService 优先加载 mp3、回退 wav）；
      注意超级玛丽两条音效（mario.mp3 / mario_clear.mp3）的版权授权
- [ ] `AppConstants`：替换 BASE_URL / ICP 备案号 / 客服与反馈邮箱
- [ ] 隐私政策、用户协议改为线上 URL（`WebPage.ets`）
- [ ] 应用图标替换占位纯色图（`AppScope/resources/base/media/app_icon.png` 等）
- [ ] 真机调优 `GestureDetector` 阈值（手机与手表量级不同，必要时按 deviceType 分组）
- [ ] 配置签名（build-profile.json5 signingConfigs，DevEco「Signing Configs」自动生成）
- [ ] 华为账号登录按 `客户端 auth code -> 业务服务端 -> 华为账号服务器 token / unionId / openId` 链路接入
