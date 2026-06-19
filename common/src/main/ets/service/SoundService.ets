import { media } from '@kit.MediaKit';
import { audio } from '@kit.AudioKit';
import { common } from '@kit.AbilityKit';
import { resourceManager } from '@kit.LocalizationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

/**
 * 音效服务：SoundPool 播放 rawfile/sounds 下的武器音效。
 * 低延迟、可并发，适合高频触发场景。
 */
export class SoundService {
  private static instance: SoundService | undefined = undefined;

  static getInstance(): SoundService {
    if (SoundService.instance === undefined) {
      SoundService.instance = new SoundService();
    }
    return SoundService.instance;
  }

  private pool: media.SoundPool | undefined = undefined;
  private soundIds: Map<string, number> = new Map();
  private context: common.UIAbilityContext | undefined = undefined;

  async init(context: common.UIAbilityContext): Promise<void> {
    if (this.pool !== undefined) {
      return;
    }
    this.context = context;
    const rendererInfo: audio.AudioRendererInfo = {
      usage: audio.StreamUsage.STREAM_USAGE_GAME,
      rendererFlags: 0
    };
    this.pool = await media.createSoundPool(4, rendererInfo);
  }

  /**
   * 预加载一批音效，消除首次触发的 load+decode 延迟。
   * 在 EntryAbility.onCreate 中不等待地调用，后台静默完成。
   * soundNames 为文件名不含扩展名的数组。
   */
  async preloadAll(soundNames: string[]): Promise<void> {
    if (this.pool === undefined || this.context === undefined) {
      return;
    }
    for (const name of soundNames) {
      if (this.soundIds.has(name)) {
        continue;
      }
      try {
        let fd: resourceManager.RawFileDescriptor | undefined = undefined;
        try {
          fd = await this.context.resourceManager.getRawFd(`sounds/${name}.mp3`);
        } catch (_e) {
          fd = await this.context.resourceManager.getRawFd(`sounds/${name}.wav`);
        }
        if (fd) {
          const soundId = await this.pool.load(fd.fd, fd.offset, fd.length);
          this.soundIds.set(name, soundId);
        }
      } catch (e) {
        hilog.warn(0x0001, 'QingZan', `preload sound failed: ${name}`);
      }
    }
    // 所有音效统一等待 SoundPool 解码缓冲，只付一次
    await SoundService.delay(150);
  }

  /**
   * 播放音效。soundName 为 rawfile/sounds 下的文件名（不含扩展名）。
   * 自动探测 .mp3 / .wav 格式，优先加载 mp3。
   * volume 0~1。preloadAll 后首次调用无额外延迟，否则按需加载。
   */
  async play(soundName: string, volume: number): Promise<void> {
    if (this.pool === undefined || this.context === undefined) {
      return;
    }
    let soundId = this.soundIds.get(soundName);
    if (soundId === undefined) {
      let fd: resourceManager.RawFileDescriptor | undefined = undefined;
      try {
        fd = await this.context.resourceManager.getRawFd(`sounds/${soundName}.mp3`);
      } catch (_e) {
        try {
          fd = await this.context.resourceManager.getRawFd(`sounds/${soundName}.wav`);
        } catch (e) {
          hilog.warn(0x0001, 'QingZan', `load sound failed: ${soundName}`);
          return;
        }
      }
      if (fd) {
        soundId = await this.pool.load(fd.fd, fd.offset, fd.length);
        this.soundIds.set(soundName, soundId);
        await SoundService.delay(120);
      }
    }
    const params: media.PlayParameters = {
      loop: 0,
      rate: audio.AudioRendererRate.RENDER_RATE_NORMAL,
      leftVolume: volume,
      rightVolume: volume,
      priority: 0
    };
    // 不 await play 的返回值（stream id），减少一次事件循环让出，降低触发到出声的延迟
    void this.pool.play(soundId, params);
  }

  async release(): Promise<void> {
    if (this.pool !== undefined) {
      await this.pool.release();
      this.pool = undefined;
      this.soundIds.clear();
    }
  }

  private static delay(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(resolve, ms);
    });
  }
}
