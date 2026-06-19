import { webview } from '@kit.ArkWeb';

export class WebParam {
  title: string;
  /** 'privacy' | 'agreement'，对应 rawfile/web 下的本地 H5；正式环境替换为线上 URL */
  key: string;

  constructor(title: string, key: string) {
    this.title = title;
    this.key = key;
  }
}

/**
 * H5 容器页：加载隐私政策 / 用户协议。
 * PRD 要求 H5 加载，当前为本地占位页，运营提供线上地址后改 src 即可。
 */
@Component
export struct WebPage {
  @State param: WebParam = new WebParam('', 'privacy');
  private controller: webview.WebviewController = new webview.WebviewController();

  build() {
    NavDestination() {
      Web({
        src: this.param.key === 'agreement' ? $rawfile('web/agreement.html') : $rawfile('web/privacy.html'),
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
