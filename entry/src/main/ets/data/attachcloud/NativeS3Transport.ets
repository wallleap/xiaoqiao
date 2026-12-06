import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Diag } from '../Diag';
import { S3Response, S3Transport } from './S3Client';

/** Device transport backed by Network Kit; lives apart from the pure client for host verification. */
export class NativeS3Transport implements S3Transport {
  async send(target: string, method: string, headers: Array<[string, string]>, body: ArrayBuffer | null, limit: number): Promise<S3Response> {
    const request = http.createHttp();
    try {
      const headerMap: Record<string, string> = {};
      for (const pair of headers) { headerMap[pair[0]] = pair[1]; }
      const options: http.HttpRequestOptions = {
        method: method === 'PUT' ? http.RequestMethod.PUT : method === 'HEAD' ? http.RequestMethod.HEAD : http.RequestMethod.GET,
        header: headerMap, expectDataType: http.HttpDataType.ARRAY_BUFFER, usingCache: false,
        connectTimeout: 15000, readTimeout: 120000, maxRedirects: 0, maxLimit: limit };
      if (body !== null) { options.extraData = body; }
      const response = await request.request(target, options);
      const result = response.result instanceof ArrayBuffer ? response.result as ArrayBuffer : new ArrayBuffer(0);
      if (result.byteLength > limit) { throw new Error('S3_SIZE'); }
      return { status: response.responseCode, body: result };
    } catch (error) {
      Diag.error('NativeS3Transport.send', new Error('Network Kit ' + String((error as BusinessError).code)));
      throw error as Error;
    } finally { request.destroy(); }
  }
}

