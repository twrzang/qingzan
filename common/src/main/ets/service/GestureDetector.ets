import { sensor } from '@kit.SensorServiceKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../constants/AppConstants';

export type GestureCallback = (gestureId: string) => void;

/**
 * 基于加速度计 + 陀螺仪的挥动手势识别（世界坐标系分解，与持机朝向解耦）。
 *
 * 信号处理（共享，与具体手势无关）：
 * 1. 重力分离：优先用融合 GRAVITY 传感器取实时重力（陀螺融合，挥动中持续跟随朝向、几乎不漂移），
 *    不可用时退回低通滤波估计；线性加速度 = 原始加速度 − 重力；
 * 2. 线性加速度按重力方向分解为「世界垂直分量 v」（正=向上）与「水平分量 h」；
 *    分解始终用「当前」重力，不再冻结——融合重力本身跟随朝向，冻结反而引入误差；
 * 3. 模值超过 START_THRESHOLD 进入采样窗口，回落到 END_THRESHOLD 以下 70ms 早停，最长 WINDOW_MS；
 * 4. 窗口内记录峰值（vUp/vDown/h）、陀螺仪峰值角速度、水平方向是否反转、持续时长；
 * 5. 触发后冷却 TRIGGER_COOLDOWN_MS。
 *
 * ★ 识别架构：单手势匹配，而非 6 选 1 通用分类。
 *   用户一次只选一个手势（setPreferred）。窗口结束时只问一个是非题：
 *   「这次挥动，算不算用户选定的那个手势？」——见 matchGesture()。
 *   各手势判据相互独立、可单独放宽，互不抢占（旧版决策树会让 open_arms 被 swing_lr 抢走）。
 *
 * ★ 可稳健区分的特征：运动轴（垂直/水平）、持续时长（长/短）、猛烈度（峰值）、旋转/反转、
 *   垂直方向（上/下）——通过「起步波瓣符号」(onsetDirV)判定：加速度 v 连续两帧同号且超阈值时锁定，
 *   即取挥动起手第一推的方向（不积分，免疫急停反推过冲）；融合重力让 v 干净后才可靠。
 *   峰值速度 peakVelV 作兜底确认。水平方向（左右/前后）——yaw 跟踪水平坐标系 + 起步波瓣锁定，见 getHorizontalDir()。
 *
 * ★ 水平方向检测：进入窗口时用当前重力建立水平世界坐标系——
 *   "前向轴"(fwd) = 设备Z轴投影到水平面（屏幕朝向用户的水平分量）；
 *   "右向轴"(right) = ĝ × fwd（重力与前向的叉积）。
 *   窗口内用陀螺角速度按 yaw 实时旋转该坐标系（trackHorizontalFrame），使 right/fwd 持续指向同一身体方向，
 *   消除持机偏航导致的轴漂移/互换；只跟踪 right，fwd = right × ĝ 实时导出。水平加速度按两轴分解并积分。
 *   方向判定以起步波瓣锁定 hOnsetDir 为主（免疫急停反推翻向）、峰值速度兜底。
 *   注意：无陀螺设备退化为冻结帧（旋转运动有误差，纯平移仍准确）。
 *
 * 手势 -> 匹配判据（matchGesture）：
 * - swing_up              垂直向上挥动（vMax >= h + 起步向上 + 强度/速度门槛）
 * - swing_down            垂直向下挥动（vMax >= h + 起步向下 + 强度/速度门槛）
 * - slap                   垂直 + 有真实速度 + 有真实位移(距离，排除原地点击) + 时长<=SLAP_MAX_MS
 * - swing_lr  挥剑          水平(h>=vMax*HORIZ_RATIO) + (方向反转 或 高角速度)
 * - open_arms 张开双臂      水平 + 持续 >= OPEN_ARMS_MS
 * - punch_fwd 向前挥拳      水平 + 持续 < OPEN_ARMS_MS
 * - swing_left   〔暂停用〕水平左挥（右向轴速度<0主导 + 强度门槛）
 * - swing_right  〔暂停用〕水平右挥（右向轴速度>0主导 + 强度门槛）
 * - thrust_fwd   〔暂停用〕向前推（前向轴速度<0主导 + 强度门槛）
 * - thrust_back  〔暂停用〕向后拉（前向轴速度>0主导 + 强度门槛）
 *
 * 水平方向约定（设备竖屏屏朝用户时）：
 *   fwd = 设备Z水平投影，指向屏幕外 → 正速度=拉近用户(back)，负速度=向外推(fwd)
 *   right = ĝ × fwd → 正速度=向用户右侧，负速度=向用户左侧
 *
 * 阈值基于手机典型挥动量级（约 10~40 m/s²）设定，真机调优入口集中在常量区。
 */
export class GestureDetector {
  private static readonly START_THRESHOLD = 4;          // m/s²，进入采样窗口（↓5→4，覆盖 open_arms 缓慢启动）
  private static readonly END_THRESHOLD = 3;            // m/s²，模值低于此值时早停
  private static readonly MIN_STRENGTH = 5;             // m/s²，窗口内峰值低于此值忽略（全局灵敏度旋钮，越大越钝；须 > START_THRESHOLD）
  private static readonly WINDOW_MS = 400;              // 最长采样窗口（↑350→400，给 open_arms 更多时间）
  private static readonly MIN_WINDOW_MS = 60;           // 最短采样窗口（防误触）
  private static readonly OPEN_ARMS_MS = 260;           // open_arms / punch_fwd 的时长分界：<此值=punch_fwd，>=此值=open_arms（含早停 70ms 静默，故放宽）
  private static readonly SLAP_MIN_VEL = 0.7;           // m/s，拍击的垂直速度峰值下限。区分「真实下拍运动」与「静态按压尖峰」——按压加速度可达阈值但无位移，速度≈0
  private static readonly SLAP_MIN_DISP = 0.04;         // m，拍击的垂直位移(距离)下限。对速度再积分得位移=手机真实移动距离：点击屏幕净位移≈0，真实拍击下移十几 cm
  private static readonly SLAP_VERT_RATIO = 0.55;       // 拍击垂直判定（比标准 isVertical 宽）：撞桌姿态突变会把冲量分到水平，故放宽容忍
  private static readonly SLAP_MAX_MS = 300;            // 拍击最长持续时长（须 > 动作期 + 早停 70ms 静默，否则 slap 永不满足）
  private static readonly GYRO_ROTATE = 3.5;            // rad/s，高于此判为旋转类（挥剑甩动）
  private static readonly H_DIR_MIN = 3;                // m/s²，初始化水平方向向量的下限
  private static readonly H_DIR_REVERSE_MIN = 5;        // m/s²，判方向反转的幅度下限（高于初始化门槛，防 open_arms 减速误触）
  private static readonly HORIZ_RATIO = 0.5;            // 水平类手势判据：h >= vMax*此比例 即认定水平轴主导（0.5=只要水平分量达垂直一半即可，容忍出拳/张臂的垂直弧线）
  private static readonly SWING_MIN_VEL = 0.5;            // m/s，垂直挥动的速度峰值下限。按压速度 0.3~0.4（VEL_DECAY 后）；轻挥 0.6~1.2，真实挥动 1.5~5。从 0.7→0.5 补偿 VEL_DECAY 压缩 + 向下挥动加速度量级天然偏低（重力辅助，净线性加速度较小）
  private static readonly SWING_MIN_STRENGTH = 7;         // m/s²，垂直挥动峰值加速度下限。排除极弱的抖动；按压的排除主要靠速度门槛
  private static readonly ONSET_VERT_ACCEL = 4;           // m/s²，起步波瓣方向锁定阈值：垂直加速度 |v| 连续两帧同号且超此值即锁定上/下方向（取挥动第一推方向，不积分→免疫急停反推翻向）。调大更抗起手抖动但更易漏锁
  private static readonly ONSET_HORIZ_ACCEL = 3;          // m/s²，水平起步波瓣方向锁定阈值：水平合加速度连续两帧主导方向一致且超此值即锁定 left/right/fwd/back（同垂直 onset 原理）
  private static readonly VEL_DECAY = 0.975;             // 速度积分漂移抑制（高通滤波衰减系数，每采样）。防急停减速阶段速度过冲——纯积分 velV 在剧烈减速时反向过冲，|velV| 可超主运动峰值导致按压误触与方向反判。100Hz 下取 0.975（时间常数 ~395ms，与旧 50Hz×0.95 等效；衰减系数是每采样量，提采样率必须同步上调否则信号被过度衰减）
  private static readonly DISP_DECAY = 0.985;             // 位移积分漂移抑制（每采样，比速度衰减温和，因双积分误差累积更严重）。100Hz 下取 0.985（时间常数 ~660ms，与旧 50Hz×0.97 等效）
  private static readonly MIN_ACCEL_IMPULSE = 4;          // 有效加速度脉冲最少采样数（|v|≥2 m/s²）。100Hz 下 ↑2→4 保持时间语义（~40ms 持续加速）：按压仅 2~3 个采样，真实挥动持续 6+ 个（计数随采样率翻倍，必须同步上调）
  private static readonly SLAP_MAX_VEL = 2.0;             // m/s，拍击速度上限——超过此值判为挥动而非拍击。真实挥动速度 2.5~5+，拍击速度 0.7~1.5（拍击移动距离短，速度不会太高）
  private static readonly SLAP_MAX_DISP = 0.3;            // m，拍击位移上限——超过此值判为挥动。拍击移动十几 cm，挥动移动 30cm+
  private static readonly HORIZ_MIN_VEL = 0.5;            // m/s，水平方向手势的速度峰值下限（排除非挥动性的水平抖动/转身）
  private static readonly SAMPLE_INTERVAL_NS = 10000000; // 10ms（100Hz，↑50→100Hz：加速段采样翻倍，积分/峰值/方向更稳）
  private static readonly SAMPLE_DT_S = 0.01;            // 采样间隔（秒），用于速度/位移积分（= SAMPLE_INTERVAL_NS / 1e9）。固定 dt：设备实际下发率若明显低于请求值会致积分偏小

  private static instance: GestureDetector | undefined = undefined;

  static getInstance(): GestureDetector {
    if (GestureDetector.instance === undefined) {
      GestureDetector.instance = new GestureDetector();
    }
    return GestureDetector.instance;
  }

  private callback: GestureCallback | undefined = undefined;
  private preferred: string = '';
  private running: boolean = false;
  private thresholdScale: number = 1.0;   // 触发阈值缩放（设备灵敏度档）：手机=1.0；手表>1（手腕基线运动大）
  private gyroAvailable: boolean = false;
  private gravityAvailable: boolean = false;   // 是否有融合 GRAVITY 传感器
  // 当前重力估计：有 GRAVITY 传感器时由其回调实时写入（融合、跟随朝向）；否则在 onSample 用低通滤波估计
  private gx: number = 0;
  private gy: number = 0;
  private gz: number = 9.8;
  // 采样窗口状态
  private capturing: boolean = false;
  private captureStart: number = 0;
  private peakVUp: number = 0;     // 世界垂直向上峰值
  private peakVDown: number = 0;   // 世界垂直向下峰值（取正）
  private peakH: number = 0;       // 水平分量峰值
  private peakGyro: number = 0;    // 窗口内角速度峰值
  // 最新角速度（设备系，rad/s，陀螺回调持续写入）：用于窗口内 yaw 跟踪水平坐标系
  private gyroX: number = 0;
  private gyroY: number = 0;
  private gyroZ: number = 0;
  // 垂直速度/位移积分：对 v 积分得速度、再积分得位移（=真实移动距离），区分「真实运动」与「静态按压/点击」
  private velV: number = 0;            // 当前垂直速度（窗口内累积，进窗口时归零）
  private peakAbsVelV: number = 0;     // 窗口内 |垂直速度| 峰值（用于强度判定）
  private peakVelV: number = 0;        // 窗口内垂直速度峰值（有符号：取|值|最大时刻的带符号值，作方向兜底确认）
  // 起步波瓣方向锁定（上/下方向主判据）：加速度 v 连续两帧同号且超阈值时锁定运动方向
  private onsetDirV: number = 0;       // 0=未锁定，1=向上，-1=向下
  private onsetPrevSign: number = 0;   // 上一超阈值采样的符号（用于「连续两帧同号」判定）
  private onsetSameCount: number = 0;  // 连续同号超阈值采样计数
  private dispV: number = 0;           // 当前垂直位移（对速度再积分；点击净位移≈0，真实拍击位移大）
  private peakAbsDispV: number = 0;    // 窗口内 |垂直位移| 峰值
  private hReversed: boolean = false;
  // 初始水平方向单位向量（设备系近似），用于检测左右反转
  private hDirSet: boolean = false;
  private hDirX: number = 0;
  private hDirY: number = 0;
  private hDirZ: number = 0;
  private lastTrigger: number = 0;
  // 早停：记录模值已回落的持续时长
  private lowSince: number = 0;
  private lowDuration: number = 0;
  // 有效加速度脉冲计数（按压仅 1~2 个高峰值采样，真实挥动持续多个采样）
  private accelImpulseCount: number = 0;
  // ★ 水平世界坐标系（进窗口建立，窗口内随陀螺 yaw 实时旋转跟踪——无陀螺时退化为冻结帧；设备坐标系下表示）
  // fwd = 设备Z轴投影到水平面（垂直于重力的平面），指向屏幕外水平方向
  // right = ĝ × fwd，指向用户右侧（竖屏屏朝用户时）。窗口内只跟踪 right，fwd 由 right × ĝ 实时导出（保证正交+在水平面）
  private frameFwdX: number = 0;
  private frameFwdY: number = 0;
  private frameFwdZ: number = 0;
  private frameRightX: number = 0;
  private frameRightY: number = 0;
  private frameRightZ: number = 0;
  // 水平双轴速度积分（带高通漂移抑制）
  private velHRight: number = 0;        // 右向速度（正=右，负=左）
  private velHFwd: number = 0;          // 前向速度（正=向用户，负=远离用户）
  private peakVelHRight: number = 0;    // 右向峰值速度（有符号，取|值|最大时刻）
  private peakVelHFwd: number = 0;      // 前向峰值速度（有符号）
  // 水平双轴位移积分
  private dispHRight: number = 0;
  private dispHFwd: number = 0;
  private peakDispHRight: number = 0;
  private peakDispHFwd: number = 0;
  private peakAbsVelH: number = 0;      // 窗口内水平合速度峰值 sqrt(velHRight²+velHFwd²)
  // 水平起步波瓣方向锁定（left/right/fwd/back 主判据，同垂直 onsetDirV 原理）：水平加速度连续两帧主导方向一致时锁定
  private hOnsetDir: string = '';       // ''=未锁定，'left'/'right'/'fwd'/'back'
  private hOnsetPrev: string = '';      // 上一超阈值采样的候选方向（用于「连续两帧一致」判定）
  private hOnsetSameCount: number = 0;  // 连续同向超阈值采样计数

  setCallback(cb: GestureCallback): void {
    this.callback = cb;
  }

  /** 传入用户当前选择的手势，用于同族手势消歧 */
  setPreferred(gestureId: string): void {
    this.preferred = gestureId;
  }

  /**
   * 触发阈值缩放（设备灵敏度档）。scale>1 → 更钝（需更强动作）；<1 → 更灵敏；手机默认 1.0。
   * 手表戴在手腕上基线运动大，用 >1 抵消日常摆臂误触——算法、手势集、判定逻辑与手机完全一致，只缩放强度/速度门槛。
   * 仅缩放「触发门槛」（START/END/MIN_STRENGTH/挥动强度·速度门槛），不动方向判定/时长/比例，故手势语义不变。
   */
  setThresholdScale(scale: number): void {
    this.thresholdScale = Math.max(0.5, Math.min(3.0, scale));
  }

  start(): void {
    if (this.running) {
      return;
    }
    this.running = true;
    sensor.on(sensor.SensorId.ACCELEROMETER, (data: sensor.AccelerometerResponse) => {
      this.onSample(data.x, data.y, data.z);
    }, { interval: GestureDetector.SAMPLE_INTERVAL_NS });
    // 融合重力（陀螺融合，实时跟随朝向）：方向识别的关键输入，替代低通滤波估计
    try {
      sensor.on(sensor.SensorId.GRAVITY, (data: sensor.GravityResponse) => {
        this.gx = data.x;
        this.gy = data.y;
        this.gz = data.z;
      }, { interval: GestureDetector.SAMPLE_INTERVAL_NS });
      this.gravityAvailable = true;
    } catch (e) {
      // 无 GRAVITY 传感器（部分手表）降级：退回低通滤波估重力，行为同旧版
      this.gravityAvailable = false;
      hilog.warn(0x0001, 'QingZan', 'gravity sensor unavailable, fallback to low-pass filter');
    }
    try {
      sensor.on(sensor.SensorId.GYROSCOPE, (data: sensor.GyroscopeResponse) => {
        // 持续记录最新角速度，供窗口内 yaw 跟踪水平坐标系使用
        this.gyroX = data.x;
        this.gyroY = data.y;
        this.gyroZ = data.z;
        if (this.capturing) {
          const w = Math.sqrt(data.x * data.x + data.y * data.y + data.z * data.z);
          if (w > this.peakGyro) {
            this.peakGyro = w;
          }
        }
      }, { interval: GestureDetector.SAMPLE_INTERVAL_NS });
      this.gyroAvailable = true;
    } catch (e) {
      // 无陀螺仪设备降级：旋转/平移判定退化，挥剑依赖方向反转检测
      this.gyroAvailable = false;
      hilog.warn(0x0001, 'QingZan', 'gyroscope unavailable, degrade to accel-only');
    }
  }

  stop(): void {
    if (!this.running) {
      return;
    }
    this.running = false;
    sensor.off(sensor.SensorId.ACCELEROMETER);
    if (this.gravityAvailable) {
      sensor.off(sensor.SensorId.GRAVITY);
    }
    if (this.gyroAvailable) {
      sensor.off(sensor.SensorId.GYROSCOPE);
    }
  }

  private onSample(x: number, y: number, z: number): void {
    // 重力估计：有融合 GRAVITY 传感器时由其回调实时写入 gx/gy/gz；否则在此用低通滤波估计
    if (!this.gravityAvailable) {
      const alpha = 0.85;
      this.gx = alpha * this.gx + (1 - alpha) * x;
      this.gy = alpha * this.gy + (1 - alpha) * y;
      this.gz = alpha * this.gz + (1 - alpha) * z;
    }
    const lx = x - this.gx;
    const ly = y - this.gy;
    const lz = z - this.gz;
    const mag = Math.sqrt(lx * lx + ly * ly + lz * lz);

    // 世界坐标分解：始终用「当前」重力（融合传感器实时跟随朝向，不再冻结快照）
    const gMag = Math.max(1, Math.sqrt(this.gx * this.gx + this.gy * this.gy + this.gz * this.gz));
    const gux = this.gx / gMag;
    const guy = this.gy / gMag;
    const guz = this.gz / gMag;
    const v = lx * gux + ly * guy + lz * guz;
    const hx = lx - v * gux;
    const hy = ly - v * guy;
    const hz = lz - v * guz;
    const h = Math.sqrt(hx * hx + hy * hy + hz * hz);

    const now = Date.now();
    if (now - this.lastTrigger < AppConstants.TRIGGER_COOLDOWN_MS) {
      this.capturing = false;
      return;
    }

    if (!this.capturing) {
      if (mag >= GestureDetector.START_THRESHOLD * this.thresholdScale) {
        this.capturing = true;
        this.captureStart = now;
        this.lowSince = now;
        this.lowDuration = 0;
        this.peakVUp = Math.max(0, v);
        this.peakVDown = Math.max(0, -v);
        this.peakH = h;
        this.peakGyro = 0;
        // 速度/位移积分从静止起步（进窗口前假定手机静止），首笔即累积
        this.velV = v * GestureDetector.SAMPLE_DT_S;
        this.peakAbsVelV = Math.abs(this.velV);
        this.peakVelV = this.velV;
        // 起步波瓣方向锁定初始化：首笔即按阈值尝试锁定
        this.onsetDirV = 0;
        this.onsetPrevSign = 0;
        this.onsetSameCount = 0;
        this.tryLockOnsetDir(v);
        this.dispV = 0;
        this.peakAbsDispV = 0;
        this.accelImpulseCount = Math.abs(v) >= 2 ? 1 : 0;
        this.hReversed = false;
        this.hDirSet = false;
        // ★ 建立水平世界坐标系：用进窗口时的重力 + 设备Z轴投影
        this.initHorizontalFrame(gux, guy, guz);
        // 水平双轴积分初始化（首笔从静止起步）
        const aRight0 = hx * this.frameRightX + hy * this.frameRightY + hz * this.frameRightZ;
        const aFwd0 = hx * this.frameFwdX + hy * this.frameFwdY + hz * this.frameFwdZ;
        this.velHRight = aRight0 * GestureDetector.SAMPLE_DT_S;
        this.velHFwd = aFwd0 * GestureDetector.SAMPLE_DT_S;
        this.peakVelHRight = this.velHRight;
        this.peakVelHFwd = this.velHFwd;
        this.dispHRight = 0;
        this.dispHFwd = 0;
        this.peakDispHRight = 0;
        this.peakDispHFwd = 0;
        this.peakAbsVelH = Math.sqrt(this.velHRight * this.velHRight + this.velHFwd * this.velHFwd);
        // 水平起步波瓣方向锁定初始化：首笔即按阈值尝试锁定
        this.hOnsetDir = '';
        this.hOnsetPrev = '';
        this.hOnsetSameCount = 0;
        this.tryLockHOnset(aRight0, aFwd0);
        if (h >= GestureDetector.H_DIR_MIN) {
          this.setHDir(hx, hy, hz, h);
        }
      }
      return;
    }

    // 窗口内更新峰值
    if (v > this.peakVUp) {
      this.peakVUp = v;
    }
    if (-v > this.peakVDown) {
      this.peakVDown = -v;
    }
    if (h > this.peakH) {
      this.peakH = h;
    }

    // 有效加速度脉冲计数：|垂直加速度| ≥ 2 m/s² 的采样数。按压仅 1~2 个高峰值采样，真实挥动持续多个
    if (Math.abs(v) >= 2) {
      this.accelImpulseCount++;
    }
    // 垂直速度积分（高通漂移抑制）：指数衰减防急停减速阶段速度过冲。
    // 纯积分 velV 在剧烈减速时反向过冲，|velV| 可超主运动峰值 → 按压误触 & 方向反判。
    // VEL_DECAY=0.975(100Hz) → 时间常数 ~395ms（与旧 50Hz×0.95 等效），对 100~200ms 挥动信号衰减有限，但令残余漂移快速归零
    this.velV = this.velV * GestureDetector.VEL_DECAY + v * GestureDetector.SAMPLE_DT_S;
    const absVelV = Math.abs(this.velV);
    if (absVelV > this.peakAbsVelV) {
      this.peakAbsVelV = absVelV;
    }
    // 峰值速度跟踪（有符号：取|值|最大时刻的带符号值）——作起步锁定的兜底确认（verticalDir）
    // 峰值一定出现在主推力阶段，方向正确；VEL_DECAY 已压制减速过冲，不会产生反向假峰
    if (absVelV > Math.abs(this.peakVelV)) {
      this.peakVelV = this.velV;
    }
    // 起步波瓣方向锁定：加速度 v 连续两帧同号且 |v| 超阈值时锁定运动方向。
    // 取挥动起手第一推的方向，不积分 → 免疫急停反推过冲（旧版用积分速度峰值符号，急停反推更猛时会翻向）。
    this.tryLockOnsetDir(v);
    // 垂直位移积分（高通漂移抑制）：对速度再积分得真实移动距离。
    // 双积分误差累积更严重，故用更温和的衰减系数 0.97
    this.dispV = this.dispV * GestureDetector.DISP_DECAY + this.velV * GestureDetector.SAMPLE_DT_S;
    const absDispV = Math.abs(this.dispV);
    if (absDispV > this.peakAbsDispV) {
      this.peakAbsDispV = absDispV;
    }

    // ★ 陀螺 yaw 跟踪：把水平坐标系随设备旋转更新，使 right/fwd 持续指向同一身体方向，
    // 消除挥动中持机偏航(yaw)导致的 left/right、fwd/back 轴漂移/互换。无陀螺则保持冻结帧（退化为旧行为）。
    if (this.gyroAvailable) {
      this.trackHorizontalFrame(gux, guy, guz);
    }
    // ★ 水平双轴速度/位移积分（方向检测核心）
    // 将水平加速度分解到（yaw 跟踪后的）right/fwd 轴，积分得各轴速度和位移
    const aRight = hx * this.frameRightX + hy * this.frameRightY + hz * this.frameRightZ;
    const aFwd = hx * this.frameFwdX + hy * this.frameFwdY + hz * this.frameFwdZ;
    this.velHRight = this.velHRight * GestureDetector.VEL_DECAY + aRight * GestureDetector.SAMPLE_DT_S;
    this.velHFwd = this.velHFwd * GestureDetector.VEL_DECAY + aFwd * GestureDetector.SAMPLE_DT_S;
    // 峰值速度跟踪（有符号：取|值|最大时刻的带符号值，用于方向判定）
    if (Math.abs(this.velHRight) > Math.abs(this.peakVelHRight)) {
      this.peakVelHRight = this.velHRight;
    }
    if (Math.abs(this.velHFwd) > Math.abs(this.peakVelHFwd)) {
      this.peakVelHFwd = this.velHFwd;
    }
    this.dispHRight = this.dispHRight * GestureDetector.DISP_DECAY + this.velHRight * GestureDetector.SAMPLE_DT_S;
    this.dispHFwd = this.dispHFwd * GestureDetector.DISP_DECAY + this.velHFwd * GestureDetector.SAMPLE_DT_S;
    if (Math.abs(this.dispHRight) > Math.abs(this.peakDispHRight)) {
      this.peakDispHRight = this.dispHRight;
    }
    if (Math.abs(this.dispHFwd) > Math.abs(this.peakDispHFwd)) {
      this.peakDispHFwd = this.dispHFwd;
    }
    // 水平合速度峰值跟踪（用于 open_arms/punch_fwd/方向手势的速度门槛）
    const velHMag = Math.sqrt(this.velHRight * this.velHRight + this.velHFwd * this.velHFwd);
    if (velHMag > this.peakAbsVelH) {
      this.peakAbsVelH = velHMag;
    }
    // ★ 水平起步波瓣方向锁定：水平加速度连续两帧主导方向一致时锁定（同垂直 onset 原理）。
    // 取挥动起手第一推的方向，不积分 → 免疫急停反推过冲（旧 getHorizontalDir 用峰值速度，急停反推更猛时会翻向）。
    this.tryLockHOnset(aRight, aFwd);

    // 水平方向反转检测（挥剑回甩）
    // 初始方向向量用低门槛（H_DIR_MIN=3）尽早确定，但反转判定用更高门槛（H_DIR_REVERSE_MIN=5）
    // 且角度要求更严（cos < -0.5 即 >120°），防止 open_arms 末段制动减速被误判为反转
    if (h >= GestureDetector.H_DIR_MIN) {
      if (!this.hDirSet) {
        this.setHDir(hx, hy, hz, h);
      } else if (h >= GestureDetector.H_DIR_REVERSE_MIN) {
        const dot = (hx * this.hDirX + hy * this.hDirY + hz * this.hDirZ) / h;
        if (dot < -0.5) {
          this.hReversed = true;
        }
      }
    }

    // 早停机制：模值回落到 END_THRESHOLD 以下持续 70ms 即提前结束
    if (mag < GestureDetector.END_THRESHOLD * this.thresholdScale) {
      if (this.lowSince === this.captureStart) {
        this.lowSince = now;
      }
      this.lowDuration = now - this.lowSince;
    } else {
      this.lowSince = now;
      this.lowDuration = 0;
    }

    const elapsed = now - this.captureStart;
    const earlyStop = this.lowDuration >= 70 && elapsed >= GestureDetector.MIN_WINDOW_MS;

    if (elapsed >= GestureDetector.WINDOW_MS || earlyStop) {
      this.classify(now, elapsed);
      this.capturing = false;
    }
  }

  /**
   * 建立水平世界坐标系（进窗口时调用一次；窗口内由 trackHorizontalFrame 随 yaw 旋转跟踪）。
   * fwd = 设备Z轴(0,0,1)投影到水平面(⊥重力)，指向屏幕外水平方向
   * right = ĝ × fwd，指向用户右侧（竖屏屏朝用户时）
   * 若设备Z轴与重力近乎平行（手机平放），回退到设备Y轴
   */
  private initHorizontalFrame(gux: number, guy: number, guz: number): void {
    // 尝试设备Z轴
    let fX = -gux * guz;
    let fY = -guy * guz;
    let fZ = 1 - guz * guz;
    let fLen = Math.sqrt(fX * fX + fY * fY + fZ * fZ);
    if (fLen < 0.3) {
      // 设备Z轴与重力近乎平行（手机平放），回退到设备Y轴
      fX = -gux * guy;
      fY = 1 - guy * guy;
      fZ = -guy * guz;
      fLen = Math.sqrt(fX * fX + fY * fY + fZ * fZ);
    }
    if (fLen < 0.01) {
      fLen = 1; // 极端兜底
    }
    this.frameFwdX = fX / fLen;
    this.frameFwdY = fY / fLen;
    this.frameFwdZ = fZ / fLen;
    // right = ĝ × fwd
    this.frameRightX = guy * this.frameFwdZ - guz * this.frameFwdY;
    this.frameRightY = guz * this.frameFwdX - gux * this.frameFwdZ;
    this.frameRightZ = gux * this.frameFwdY - guy * this.frameFwdX;
    hilog.info(0x0001, 'QingZan',
      `[G-Frame] g=(${gux.toFixed(2)},${guy.toFixed(2)},${guz.toFixed(2)}) `
      + `fwd=(${this.frameFwdX.toFixed(2)},${this.frameFwdY.toFixed(2)},${this.frameFwdZ.toFixed(2)}) `
      + `right=(${this.frameRightX.toFixed(2)},${this.frameRightY.toFixed(2)},${this.frameRightZ.toFixed(2)})`);
  }

  /**
   * 窗口内随陀螺角速度更新水平坐标系，抵消持机偏航(yaw)，使 right/fwd 持续指向同一身体方向。
   * 原理：世界(身体)固定向量在设备系中的演化为 dv/dt = -ω × v（ω 为设备角速度，设备系）。
   * 只跟踪 right 轴（旋转→重新投影到当前水平面→归一化），fwd 由 fwd = right × ĝ 实时导出（自动正交+单位长+在水平面）。
   * 仅在有陀螺时调用；无陀螺时坐标系保持冻结（退化为旧行为）。
   */
  private trackHorizontalFrame(gux: number, guy: number, guz: number): void {
    const dt = GestureDetector.SAMPLE_DT_S;
    const wx = this.gyroX;
    const wy = this.gyroY;
    const wz = this.gyroZ;
    const rx = this.frameRightX;
    const ry = this.frameRightY;
    const rz = this.frameRightZ;
    // right -= (ω × right) * dt  （先用旧值整体算叉积，避免逐分量原地更新污染）
    let nrx = rx - (wy * rz - wz * ry) * dt;
    let nry = ry - (wz * rx - wx * rz) * dt;
    let nrz = rz - (wx * ry - wy * rx) * dt;
    // 重新投影到当前水平面(⊥重力)，消除积分误差导致的离面分量
    const rDotG = nrx * gux + nry * guy + nrz * guz;
    nrx -= rDotG * gux;
    nry -= rDotG * guy;
    nrz -= rDotG * guz;
    const rLen = Math.sqrt(nrx * nrx + nry * nry + nrz * nrz);
    if (rLen < 1e-4) {
      return; // 退化兜底：保持上一帧坐标系
    }
    this.frameRightX = nrx / rLen;
    this.frameRightY = nry / rLen;
    this.frameRightZ = nrz / rLen;
    // fwd = right × ĝ （保证与 right 正交、单位长、在水平面内）
    this.frameFwdX = this.frameRightY * guz - this.frameRightZ * guy;
    this.frameFwdY = this.frameRightZ * gux - this.frameRightX * guz;
    this.frameFwdZ = this.frameRightX * guy - this.frameRightY * gux;
  }

  /**
   * 水平起步波瓣方向锁定：水平加速度(aRight,aFwd)连续两帧主导方向一致且合幅值 >= ONSET_HORIZ_ACCEL 时锁定。
   * 仅在 hOnsetDir 未锁定时生效。取挥动第一推的方向，不依赖积分（同垂直 tryLockOnsetDir）。
   */
  private tryLockHOnset(aRight: number, aFwd: number): void {
    if (this.hOnsetDir !== '') {
      return;
    }
    if (Math.sqrt(aRight * aRight + aFwd * aFwd) < GestureDetector.ONSET_HORIZ_ACCEL) {
      return;
    }
    let dir: string;
    if (Math.abs(aRight) >= Math.abs(aFwd)) {
      dir = aRight > 0 ? 'right' : 'left';
    } else {
      dir = aFwd > 0 ? 'back' : 'fwd';
    }
    if (dir === this.hOnsetPrev) {
      this.hOnsetSameCount++;
    } else {
      this.hOnsetPrev = dir;
      this.hOnsetSameCount = 1;
    }
    if (this.hOnsetSameCount >= 2) {
      this.hOnsetDir = dir;
    }
  }

  /**
   * 判定窗口内水平运动的主导方向。
   * 返回: 'left' | 'right' | 'fwd' | 'back' | 'mixed'
   *
   * ★ 以「起步波瓣锁定」hOnsetDir 为主（取第一推方向，免疫急停反推翻向，配合 yaw 跟踪坐标系最可靠）；
   *   未锁定时退回「峰值速度方向」兜底（与垂直 verticalDir 同套路）。
   */
  private getHorizontalDir(): string {
    if (this.hOnsetDir !== '') {
      return this.hOnsetDir;
    }
    const absRight = Math.abs(this.peakVelHRight);
    const absFwd = Math.abs(this.peakVelHFwd);
    if (absRight < 0.3 && absFwd < 0.3) {
      return 'mixed';
    }
    // 主导轴 = |峰值速度| 更大的那个轴，符号决定方向
    if (absRight >= absFwd) {
      return this.peakVelHRight > 0 ? 'right' : 'left';
    } else {
      return this.peakVelHFwd > 0 ? 'back' : 'fwd';
    }
  }

  private setHDir(hx: number, hy: number, hz: number, h: number): void {
    this.hDirX = hx / h;
    this.hDirY = hy / h;
    this.hDirZ = hz / h;
    this.hDirSet = true;
  }

  /**
   * 起步波瓣方向锁定：加速度 v 连续两帧同号且 |v| >= ONSET_VERT_ACCEL 时锁定上/下方向。
   * 仅在 onsetDirV 未锁定时生效。取挥动第一推的方向，不依赖积分。
   */
  private tryLockOnsetDir(v: number): void {
    if (this.onsetDirV !== 0) {
      return;
    }
    if (Math.abs(v) < GestureDetector.ONSET_VERT_ACCEL) {
      return;
    }
    const sign = v > 0 ? 1 : -1;
    if (sign === this.onsetPrevSign) {
      this.onsetSameCount++;
    } else {
      this.onsetPrevSign = sign;
      this.onsetSameCount = 1;
    }
    if (this.onsetSameCount >= 2) {
      this.onsetDirV = sign;
    }
  }

  /** 垂直运动方向：优先起步锁定 onsetDirV，未锁定时退回峰值速度符号。1=上，-1=下，0=未知 */
  private verticalDir(): number {
    if (this.onsetDirV !== 0) {
      return this.onsetDirV;
    }
    return this.peakVelV > 0 ? 1 : (this.peakVelV < 0 ? -1 : 0);
  }

  /**
   * 单手势匹配：窗口结束时，只判断本次挥动是否匹配「用户选定的」手势。
   * 每个手势的判据相互独立、可单独放宽，互不竞争（区别于旧版 6 选 1 决策树）。
   */
  private classify(now: number, durationMs: number): void {
    const vUp = this.peakVUp;
    const vDown = this.peakVDown;
    const h = this.peakH;
    // 强度门槛：太弱的晃动直接忽略（按设备灵敏度档缩放）
    if (Math.max(vUp, vDown, h) < GestureDetector.MIN_STRENGTH * this.thresholdScale) {
      return;
    }

    const matched = this.matchGesture(this.preferred, vUp, vDown, h, durationMs);
    hilog.info(0x0001, 'QingZan',
      `[G-Result] dur=${durationMs}ms vUp=${vUp.toFixed(1)} vDown=${vDown.toFixed(1)} h=${h.toFixed(1)} `
      + `pkVelV=${this.peakVelV.toFixed(2)} pkAbsVelV=${this.peakAbsVelV.toFixed(2)} onsetDir=${this.onsetDirV} vDir=${this.verticalDir()} `
      + `hDir=${this.getHorizontalDir()} hOnset=${this.hOnsetDir} `
      + `pkVelR=${this.peakVelHRight.toFixed(2)} pkVelF=${this.peakVelHFwd.toFixed(2)} `
      + `pkAbsVelH=${this.peakAbsVelH.toFixed(2)} preferred=${this.preferred} => ${matched ? 'MATCH' : 'MISS'}`);

    if (matched) {
      this.lastTrigger = now;
      if (this.callback !== undefined) {
        this.callback(this.preferred);
      }
    }
  }

  /** 判断本次窗口特征是否匹配指定手势。preferred 为空或未知时不触发。 */
  private matchGesture(id: string, vUp: number, vDown: number, h: number, durationMs: number): boolean {
    const vMax = Math.max(vUp, vDown);
    const isVertical = vMax >= h;                                 // 垂直轴主导
    const isHorizontal = h >= vMax * GestureDetector.HORIZ_RATIO; // 水平轴主导（放宽）
    const rotating = this.gyroAvailable && this.peakGyro >= GestureDetector.GYRO_ROTATE;
    // 触发门槛按设备灵敏度档缩放（手机 1.0；手表 >1，抵消手腕基线运动）
    const minStrength = GestureDetector.SWING_MIN_STRENGTH * this.thresholdScale;
    const minVelV = GestureDetector.SWING_MIN_VEL * this.thresholdScale;
    const minVelH = GestureDetector.HORIZ_MIN_VEL * this.thresholdScale;

    switch (id) {
      // 垂直挥动：需有足够速度（排除按压）+ 足够强度 + 方向匹配
      // 方向用 verticalDir()：起步波瓣锁定为主（急停前完成），峰值速度符号兜底
      case 'swing_up':
        return isVertical
          && vMax >= minStrength
          && this.peakAbsVelV >= minVelV
          && this.accelImpulseCount >= GestureDetector.MIN_ACCEL_IMPULSE
          && this.verticalDir() > 0;   // 起步波瓣向上（兜底用峰值速度符号）
      case 'swing_down':
        return isVertical
          && vMax >= minStrength
          && this.peakAbsVelV >= minVelV
          && this.accelImpulseCount >= GestureDetector.MIN_ACCEL_IMPULSE
          && this.verticalDir() < 0;   // 起步波瓣向下
      // 拍击：垂直（放宽，容忍撞桌姿态突变）+ 有真实垂直速度 + 有真实位移(距离，排除原地点击) + 时长不过长
      case 'slap': {
        const vertEnough = vMax >= h * GestureDetector.SLAP_VERT_RATIO;
        return vertEnough
          && this.peakAbsVelV >= GestureDetector.SLAP_MIN_VEL
          && this.peakAbsVelV <= GestureDetector.SLAP_MAX_VEL
          && this.peakAbsDispV >= GestureDetector.SLAP_MIN_DISP
          && this.peakAbsDispV <= GestureDetector.SLAP_MAX_DISP
          && durationMs <= GestureDetector.SLAP_MAX_MS;
      }
      // 挥剑：水平 + 方向反转或高角速度
      case 'swing_lr':
        return isHorizontal && (this.hReversed || rotating);
      // 张开双臂：水平 + 足够强度 + 足够速度 + 持续较长
      case 'open_arms':
        return isHorizontal
          && h >= minStrength
          && this.peakAbsVelH >= minVelH
          && durationMs >= GestureDetector.OPEN_ARMS_MS;
      // 向前挥拳：水平 + 足够强度 + 足够速度 + 短促
      case 'punch_fwd':
        return isHorizontal
          && h >= minStrength
          && this.peakAbsVelH >= minVelH
          && durationMs < GestureDetector.OPEN_ARMS_MS;
      // ★ 方向性水平手势：水平运动 + 足够强度 + 足够速度 + 方向锁定匹配
      // 暂时停用（与 Models.GESTURES 中四个方向手势一并注释）；需要时取消下方注释即可恢复。
      // 识别后端（yaw 跟踪 / getHorizontalDir / hOnsetDir）仍保留，恢复后立即可用。
      // case 'swing_left':
      //   return isHorizontal
      //     && h >= minStrength
      //     && this.peakAbsVelH >= minVelH
      //     && this.getHorizontalDir() === 'left';
      // case 'swing_right':
      //   return isHorizontal
      //     && h >= minStrength
      //     && this.peakAbsVelH >= minVelH
      //     && this.getHorizontalDir() === 'right';
      // case 'thrust_fwd':
      //   return isHorizontal
      //     && h >= minStrength
      //     && this.peakAbsVelH >= minVelH
      //     && this.getHorizontalDir() === 'fwd';
      // case 'thrust_back':
      //   return isHorizontal
      //     && h >= minStrength
      //     && this.peakAbsVelH >= minVelH
      //     && this.getHorizontalDir() === 'back';
      default:
        return false;
    }
  }
}
