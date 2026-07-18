import { display, mediaquery } from '@kit.ArkUI';

export enum BreakpointTypeEnum {
  SM = 'sm',
  MD = 'md',
  LG = 'lg'
}

export class BreakpointSystem {
  private static smListener: mediaquery.MediaQueryListener | undefined = undefined;
  private static mdListener: mediaquery.MediaQueryListener | undefined = undefined;
  private static lgListener: mediaquery.MediaQueryListener | undefined = undefined;

  static register(uiContext: UIContext): void {
    BreakpointSystem.unregister();
    const mediaQuery = uiContext.getMediaQuery();
    const smListener = mediaQuery.matchMediaSync('(320vp<=width<600vp)');
    smListener.on('change', (result) => {
      if (result.matches) {
        AppStorage.setOrCreate('breakpoint', BreakpointTypeEnum.SM);
      }
    });
    const mdListener = mediaQuery.matchMediaSync('(600vp<=width<840vp)');
    mdListener.on('change', (result) => {
      if (result.matches) {
        AppStorage.setOrCreate('breakpoint', BreakpointTypeEnum.MD);
      }
    });
    const lgListener = mediaQuery.matchMediaSync('(840vp<=width)');
    lgListener.on('change', (result) => {
      if (result.matches) {
        AppStorage.setOrCreate('breakpoint', BreakpointTypeEnum.LG);
      }
    });
    BreakpointSystem.smListener = smListener;
    BreakpointSystem.mdListener = mdListener;
    BreakpointSystem.lgListener = lgListener;

    const displayInfo = display.getDefaultDisplaySync();
    const widthVp = uiContext.px2vp(displayInfo.width);
    AppStorage.setOrCreate('breakpoint', BreakpointSystem.getBreakpoint(widthVp));
  }

  static unregister(): void {
    if (BreakpointSystem.smListener !== undefined) {
      BreakpointSystem.smListener.off('change');
    }
    if (BreakpointSystem.mdListener !== undefined) {
      BreakpointSystem.mdListener.off('change');
    }
    if (BreakpointSystem.lgListener !== undefined) {
      BreakpointSystem.lgListener.off('change');
    }
  }

  private static getBreakpoint(widthVp: number): BreakpointTypeEnum {
    if (widthVp >= 840) {
      return BreakpointTypeEnum.LG;
    }
    if (widthVp >= 600) {
      return BreakpointTypeEnum.MD;
    }
    return BreakpointTypeEnum.SM;
  }
}
