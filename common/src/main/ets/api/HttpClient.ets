import { http } from '@kit.NetworkKit';
import { AppConstants } from '../constants/AppConstants';
import { ApiResponse } from '../model/Models';

/**
 * HTTP 客户端：统一封装请求、鉴权头、错误处理。
 * 接口契约见项目根目录 README.md「API 设计」一节。
 */
export class HttpClient {
  private static token: string = '';

  static setToken(token: string): void {
    HttpClient.token = token;
  }

  static getToken(): string {
    return HttpClient.token;
  }

  static async get<T>(path: string): Promise<T> {
    return HttpClient.request<T>(http.RequestMethod.GET, path, undefined);
  }

  static async post<T>(path: string, body?: Object): Promise<T> {
    return HttpClient.request<T>(http.RequestMethod.POST, path, body);
  }

  static async del<T>(path: string): Promise<T> {
    return HttpClient.request<T>(http.RequestMethod.DELETE, path, undefined);
  }

  private static async request<T>(method: http.RequestMethod, path: string, body?: Object): Promise<T> {
    const client = http.createHttp();
    try {
      const response = await client.request(AppConstants.BASE_URL + path, {
        method: method,
        header: {
          'Content-Type': 'application/json',
          'Authorization': HttpClient.token.length > 0 ? `Bearer ${HttpClient.token}` : ''
        },
        extraData: body !== undefined ? JSON.stringify(body) : undefined,
        connectTimeout: 10000,
        readTimeout: 10000,
        expectDataType: http.HttpDataType.STRING
      });
      const resultText = response.result as string;
      if (response.responseCode !== 200) {
        throw new Error(`HTTP ${response.responseCode}: ${resultText}`);
      }
      const envelope = JSON.parse(resultText) as ApiResponse<T>;
      if (envelope.code !== 0) {
        const message = envelope.msg.length > 0 ? envelope.msg : `业务错误 ${envelope.code}`;
        throw new Error(message);
      }
      return envelope.data as T;
    } finally {
      client.destroy();
    }
  }
}
