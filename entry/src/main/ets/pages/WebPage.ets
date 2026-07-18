import { webview } from '@kit.ArkWeb';
import { AppConstants } from 'common';

export class WebParam {
  title: string;
  /** 'privacy' | 'agreement'，对应服务器静态协议页 */
  key: string;

  constructor(title: string, key: string) {
    this.title = title;
    this.key = key;
  }
}

/**
 * H5 容器页：加载隐私政策 / 用户协议。
 */
@Component
export struct WebPage {
  @State param: WebParam = new WebParam('', 'privacy');
  private controller: webview.WebviewController = new webview.WebviewController();

  build() {
    NavDestination() {
      Web({
        src: this.param.key === 'agreement' ? AppConstants.AGREEMENT_URL : AppConstants.PRIVACY_URL,
        controller: this.controller
      })
        .width('100%')
        .height('100%')
    }
    .title(this.param.title)
    .onReady((context: NavDestinationContext) => {
      const p = context.pathInfo.param as WebParam;
      if (p !== undefined) {
        this.param = p;
      }
    })
  }
}
