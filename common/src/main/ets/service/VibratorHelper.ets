import { vibrator } from '@kit.SensorServiceKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

/**
 * 振动反馈。需要 ohos.permission.VIBRATE（normal 级，module.json5 声明即可）。
 */
export class VibratorHelper {
  static fire(durationMs: number): void {
    try {
      vibrator.startVibration(
        { type: 'time', duration: durationMs },
        { id: 0, usage: 'touch' },
        (error) => {
          if (error) {
            hilog.warn(0x0001, 'QingZan', `vibrate failed: ${error.message}`);
          }
        });
    } catch (e) {
      hilog.warn(0x0001, 'QingZan', 'vibrate not available');
    }
  }
}
