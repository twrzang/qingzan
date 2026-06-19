/**
 * GestureDetector v1 基线存档（2026-06-14）
 *
 * 此版本特征：
 * - 垂直方向识别（上/下）：通过 motionDir 在急停前锁定，5 重正交判据
 * - 速度/位移积分带高通漂移抑制（VEL_DECAY=0.95, DISP_DECAY=0.97）
 * - 按压排除：速度门槛 + 加速度脉冲计数
 * - 水平方向：仅标量模值，无方向性（无法区分左右/前后）
 *
 * 后续 v2 在此基础上增加了水平双轴方向分解。
 * 此文件仅作存档，不参与编译。
 */

import { sensor } from '@kit.SensorServiceKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../constants/AppConstants';

export type GestureCallback = (gestureId: string) => void;

export class GestureDetector {
  private static readonly START_THRESHOLD = 4;
  private static readonly END_THRESHOLD = 3;
  private static readonly MIN_STRENGTH = 5;
  private static readonly WINDOW_MS = 400;
  private static readonly MIN_WINDOW_MS = 60;
  private static readonly OPEN_ARMS_MS = 260;
  private static readonly SLAP_MIN_VEL = 0.7;
  private static readonly SLAP_MIN_DISP = 0.04;
  private static readonly SLAP_VERT_RATIO = 0.55;
  private static readonly SLAP_MAX_MS = 300;
  private static readonly GYRO_ROTATE = 3.5;
  private static readonly H_DIR_MIN = 3;
  private static readonly H_DIR_REVERSE_MIN = 5;
  private static readonly HORIZ_RATIO = 0.5;
  private static readonly SWING_MIN_VEL = 0.5;
  private static readonly SWING_MIN_STRENGTH = 7;
  private static readonly VEL_DECAY = 0.95;
  private static readonly DISP_DECAY = 0.97;
  private static readonly MIN_ACCEL_IMPULSE = 2;
  private static readonly SAMPLE_INTERVAL_NS = 20000000;
  private static readonly SAMPLE_DT_S = 0.02;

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
  private gyroAvailable: boolean = false;
  private gx: number = 0;
  private gy: number = 0;
  private gz: number = 9.8;
  private frozenGx: number = 0;
  private frozenGy: number = 0;
  private frozenGz: number = 9.8;
  private capturing: boolean = false;
  private captureStart: number = 0;
  private peakVUp: number = 0;
  private peakVDown: number = 0;
  private peakH: number = 0;
  private peakGyro: number = 0;
  private velV: number = 0;
  private peakAbsVelV: number = 0;
  private motionDir: number = 0;
  private dispV: number = 0;
  private peakAbsDispV: number = 0;
  private hReversed: boolean = false;
  private hDirSet: boolean = false;
  private hDirX: number = 0;
  private hDirY: number = 0;
  private hDirZ: number = 0;
  private lastTrigger: number = 0;
  private lowSince: number = 0;
  private lowDuration: number = 0;
  private accelImpulseCount: number = 0;

  setCallback(cb: GestureCallback): void {
    this.callback = cb;
  }

  setPreferred(gestureId: string): void {
    this.preferred = gestureId;
  }

  start(): void {
    if (this.running) {
      return;
    }
    this.running = true;
    sensor.on(sensor.SensorId.ACCELEROMETER, (data: sensor.AccelerometerResponse) => {
      this.onSample(data.x, data.y, data.z);
    }, { interval: GestureDetector.SAMPLE_INTERVAL_NS });
    try {
      sensor.on(sensor.SensorId.GYROSCOPE, (data: sensor.GyroscopeResponse) => {
        if (this.capturing) {
          const w = Math.sqrt(data.x * data.x + data.y * data.y + data.z * data.z);
          if (w > this.peakGyro) {
            this.peakGyro = w;
          }
        }
      }, { interval: GestureDetector.SAMPLE_INTERVAL_NS });
      this.gyroAvailable = true;
    } catch (e) {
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
    if (this.gyroAvailable) {
      sensor.off(sensor.SensorId.GYROSCOPE);
    }
  }

  private onSample(x: number, y: number, z: number): void {
    const alpha = 0.85;
    this.gx = alpha * this.gx + (1 - alpha) * x;
    this.gy = alpha * this.gy + (1 - alpha) * y;
    this.gz = alpha * this.gz + (1 - alpha) * z;
    const lx = x - this.gx;
    const ly = y - this.gy;
    const lz = z - this.gz;
    const mag = Math.sqrt(lx * lx + ly * ly + lz * lz);

    const refGx = this.capturing ? this.frozenGx : this.gx;
    const refGy = this.capturing ? this.frozenGy : this.gy;
    const refGz = this.capturing ? this.frozenGz : this.gz;
    const gMag = Math.max(1, Math.sqrt(refGx * refGx + refGy * refGy + refGz * refGz));
    const gux = refGx / gMag;
    const guy = refGy / gMag;
    const guz = refGz / gMag;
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
      if (mag >= GestureDetector.START_THRESHOLD) {
        this.capturing = true;
        this.captureStart = now;
        this.frozenGx = this.gx;
        this.frozenGy = this.gy;
        this.frozenGz = this.gz;
        this.lowSince = now;
        this.lowDuration = 0;
        this.peakVUp = Math.max(0, v);
        this.peakVDown = Math.max(0, -v);
        this.peakH = h;
        this.peakGyro = 0;
        this.velV = v * GestureDetector.SAMPLE_DT_S;
        this.peakAbsVelV = Math.abs(this.velV);
        this.motionDir = 0;
        this.dispV = 0;
        this.peakAbsDispV = 0;
        this.accelImpulseCount = Math.abs(v) >= 2 ? 1 : 0;
        this.hReversed = false;
        this.hDirSet = false;
        if (h >= GestureDetector.H_DIR_MIN) {
          this.setHDir(hx, hy, hz, h);
        }
      }
      return;
    }

    if (v > this.peakVUp) {
      this.peakVUp = v;
    }
    if (-v > this.peakVDown) {
      this.peakVDown = -v;
    }
    if (h > this.peakH) {
      this.peakH = h;
    }

    if (Math.abs(v) >= 2) {
      this.accelImpulseCount++;
    }
    this.velV = this.velV * GestureDetector.VEL_DECAY + v * GestureDetector.SAMPLE_DT_S;
    const absVelV = Math.abs(this.velV);
    if (absVelV > this.peakAbsVelV) {
      this.peakAbsVelV = absVelV;
    }
    if (this.motionDir === 0 && absVelV >= 0.3) {
      this.motionDir = this.velV > 0 ? 1 : -1;
    }
    this.dispV = this.dispV * GestureDetector.DISP_DECAY + this.velV * GestureDetector.SAMPLE_DT_S;
    const absDispV = Math.abs(this.dispV);
    if (absDispV > this.peakAbsDispV) {
      this.peakAbsDispV = absDispV;
    }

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

    if (mag < GestureDetector.END_THRESHOLD) {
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

  private setHDir(hx: number, hy: number, hz: number, h: number): void {
    this.hDirX = hx / h;
    this.hDirY = hy / h;
    this.hDirZ = hz / h;
    this.hDirSet = true;
  }

  private classify(now: number, durationMs: number): void {
    const vUp = this.peakVUp;
    const vDown = this.peakVDown;
    const h = this.peakH;
    if (Math.max(vUp, vDown, h) < GestureDetector.MIN_STRENGTH) {
      return;
    }

    if (this.matchGesture(this.preferred, vUp, vDown, h, durationMs)) {
      this.lastTrigger = now;
      if (this.callback !== undefined) {
        this.callback(this.preferred);
      }
    }
  }

  private matchGesture(id: string, vUp: number, vDown: number, h: number, durationMs: number): boolean {
    const vMax = Math.max(vUp, vDown);
    const isVertical = vMax >= h;
    const isHorizontal = h >= vMax * GestureDetector.HORIZ_RATIO;
    const rotating = this.gyroAvailable && this.peakGyro >= GestureDetector.GYRO_ROTATE;

    switch (id) {
      case 'swing_up':
        return isVertical
          && vMax >= GestureDetector.SWING_MIN_STRENGTH
          && this.peakAbsVelV >= GestureDetector.SWING_MIN_VEL
          && this.accelImpulseCount >= GestureDetector.MIN_ACCEL_IMPULSE
          && this.motionDir > 0;
      case 'swing_down':
        return isVertical
          && vMax >= GestureDetector.SWING_MIN_STRENGTH
          && this.peakAbsVelV >= GestureDetector.SWING_MIN_VEL
          && this.accelImpulseCount >= GestureDetector.MIN_ACCEL_IMPULSE
          && this.motionDir < 0;
      case 'slap': {
        const vertEnough = vMax >= h * GestureDetector.SLAP_VERT_RATIO;
        return vertEnough
          && this.peakAbsVelV >= GestureDetector.SLAP_MIN_VEL
          && this.peakAbsDispV >= GestureDetector.SLAP_MIN_DISP
          && durationMs <= GestureDetector.SLAP_MAX_MS;
      }
      case 'swing_lr':
        return isHorizontal && (this.hReversed || rotating);
      case 'open_arms':
        return isHorizontal && durationMs >= GestureDetector.OPEN_ARMS_MS;
      case 'punch_fwd':
        return isHorizontal && durationMs < GestureDetector.OPEN_ARMS_MS;
      default:
        return false;
    }
  }
}
