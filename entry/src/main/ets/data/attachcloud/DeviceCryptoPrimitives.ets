import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { Diag } from '../Diag';
import { CryptoPrimitives } from './CryptoPrimitives';

function blob(data: Uint8Array): cryptoFramework.DataBlob { return { data: data }; }

async function symKey(algName: string, data: Uint8Array): Promise<cryptoFramework.SymKey> {
  return cryptoFramework.createSymKeyGenerator(algName).convertKey(blob(data));
}

/** cryptoFramework-backed primitives for device builds; host suites bind node:crypto instead. */
export class DeviceCryptoPrimitives implements CryptoPrimitives {
  async sha256(data: Uint8Array): Promise<Uint8Array> {
    try {
      const md = cryptoFramework.createMd('SHA256');
      // Bodyless S3 requests need the digest of an untouched SHA-256 instance.
      if (data.byteLength > 0) { await md.update(blob(data)); }
      return (await md.digest()).data;
    } catch (error) {
      Diag.error('DeviceCryptoPrimitives.sha256', error);
      throw new Error('CLOUD_CRYPTO');
    }
  }
  /** Alibaba Cloud CDN Type A URL signing requires MD5. */
  async md5(data: Uint8Array): Promise<Uint8Array> {
    try {
      const md = cryptoFramework.createMd('MD5');
      await md.update(blob(data));
      return (await md.digest()).data;
    } catch (error) {
      Diag.error('DeviceCryptoPrimitives.md5', error);
      throw new Error('CLOUD_CRYPTO');
    }
  }
  async hmacSha256(key: Uint8Array, data: Uint8Array): Promise<Uint8Array> {
    try {
      const mac = cryptoFramework.createMac('SHA256');
      await mac.init(await symKey('HMAC', key));
      await mac.update(blob(data));
      return (await mac.doFinal()).data;
    } catch (error) {
      Diag.error('DeviceCryptoPrimitives.hmacSha256', error);
      throw new Error('CLOUD_CRYPTO');
    }
  }
  async aesGcmEncrypt(key: Uint8Array, nonce: Uint8Array, plaintext: Uint8Array, aad: Uint8Array): Promise<Uint8Array> {
    try {
      const cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
      const params: cryptoFramework.GcmParamsSpec = { iv: blob(nonce), aad: blob(aad), authTag: blob(new Uint8Array(16)), algName: 'GcmParamsSpec' };
      await cipher.init(cryptoFramework.CryptoMode.ENCRYPT_MODE, await symKey('AES256', key), params);
      const output = (await cipher.doFinal(blob(plaintext))).data;
      const tag = params.authTag.data;
      const result = new Uint8Array(output.length + tag.length);
      result.set(output, 0); result.set(tag, output.length);
      return result;
    } catch (error) {
      Diag.error('DeviceCryptoPrimitives.aesGcmEncrypt', error);
      throw new Error('CLOUD_CRYPTO');
    }
  }
  async aesGcmDecrypt(key: Uint8Array, nonce: Uint8Array, ciphertextAndTag: Uint8Array, aad: Uint8Array): Promise<Uint8Array> {
    try {
      const cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
      const params: cryptoFramework.GcmParamsSpec = { iv: blob(nonce), aad: blob(aad),
        authTag: blob(ciphertextAndTag.subarray(ciphertextAndTag.length - 16)), algName: 'GcmParamsSpec' };
      await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, await symKey('AES256', key), params);
      return (await cipher.doFinal(blob(ciphertextAndTag.subarray(0, ciphertextAndTag.length - 16)))).data;
    } catch (error) {
      Diag.error('DeviceCryptoPrimitives.aesGcmDecrypt', error);
      throw new Error('CLOUD_CRYPTO');
    }
  }
  async randomBytes(length: number): Promise<Uint8Array> {
    try {
      const random = cryptoFramework.createRandom();
      return (await random.generateRandom(length)).data;
    } catch (error) {
      Diag.error('DeviceCryptoPrimitives.randomBytes', error);
      throw new Error('CLOUD_CRYPTO');
    }
  }
}
