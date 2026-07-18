/**
 * 全局常量
 */
export class AppConstants {
  /** 是否使用本地 Mock 数据；当前走调试服务器真实接口 */
  static readonly USE_MOCK: boolean = false;
  /** 华为账号服务端入口是否开放 */
  static readonly HUAWEI_AUTH_SERVER_READY: boolean = true;
  /** 是否使用服务端华为账号 Mock；当前改为真实 Account Kit 授权流程 */
  static readonly USE_HUAWEI_SERVER_MOCK: boolean = false;
  /** 调试手机号登录入口是否展示；服务端当前未提供短信登录 */
  static readonly DEBUG_PHONE_LOGIN: boolean = false;
  /** 后端 HTTPS 基地址 */
  static readonly BASE_URL: string = 'https://www.hminnovation.cn';
  /** 用户协议线上地址 */
  static readonly AGREEMENT_URL: string = 'https://www.hminnovation.cn/legal/agreement.html';
  /** 隐私政策线上地址 */
  static readonly PRIVACY_URL: string = 'https://www.hminnovation.cn/legal/privacy.html';
  /** 临时回退 Mock authCode；正式流程不使用 */
  static readonly HUAWEI_MOCK_AUTH_CODE: string = 'mock-code';
  /** 品牌主色 */
  static readonly BRAND_COLOR: string = '#FF6B35';
  /** 强强调色 */
  static readonly BRAND_DEEP_COLOR: string = '#D84A1B';
  /** 辅助暖色 */
  static readonly BRAND_SOFT_COLOR: string = '#FFF0E8';
  /** 页面背景色 */
  static readonly BG_COLOR: string = '#F5F6F7';
  /** 深色文本 */
  static readonly TEXT_PRIMARY: string = '#1F2329';
  /** 次级文本 */
  static readonly TEXT_SECONDARY: string = '#667085';
  /** 弱提示文本 */
  static readonly TEXT_TERTIARY: string = '#98A2B3';
  /** ICP 备案号（上架前替换为真实备案号） */
  static readonly ICP_NO: string = '京ICP备XXXXXXXX号-1A';
  /** 客服邮箱 */
  static readonly SERVICE_EMAIL: string = 'service@qingzan.example.com';
  /** 反馈邮箱 */
  static readonly FEEDBACK_EMAIL: string = 'feedback@qingzan.example.com';
  /** 手势触发冷却时间（毫秒），防止一次挥动多次触发 */
  static readonly TRIGGER_COOLDOWN_MS: number = 500;
  /** 批量同步防抖时间 */
  static readonly SYNC_DEBOUNCE_MS: number = 1600;
}
