import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { Diag } from '../Diag';
import { CryptoPrimitives } from './CryptoPrimitives';

function blob(data: Uint8Array): cryptoFramework.DataBlob { return { data: data }; }

/** cryptoFramework-backed primitives for device builds; host suites bind node:crypto instead. */
export class DeviceCryptoPrimitives implements CryptoPrimitives {
  async sha256(data: Uint8Array): Promise<Uint8Array> {
    const md = cryptoFramework.createMd('SHA256');
    await md.update(blob(data));
    return (await md.digest()).data;
  }
  async hmacSha256(key: Uint8Array, data: Uint8Array): Promise<Uint8Array> {
    const mac = cryptoFramework.createMac('SHA256');
    await mac.init({ algName: 'SHA256', key: blob(key) });
    await mac.update(blob(data));
    return (await mac.doFinal()).data;
  }
  async aesGcmEncrypt(key: Uint8Array, nonce: Uint8Array, plaintext: Uint8Array, aad: Uint8Array): Promise<Uint8Array> {
    try {
      const cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
      const params: cryptoFramework.GcmParamsSpec = { iv: blob(nonce), aad: blob(aad), authTag: blob(new Uint8Array(16)), algName: 'GcmParamsSpec' };
      await cipher.init(cryptoFramework.CryptoMode.ENCRYPT_MODE, { algName: 'AES256', key: blob(key) }, params);
      const first = (await cipher.update(blob(plaintext))).data;
      const last = (await cipher.doFinal(null))?.data ?? new Uint8Array(0);
      const tag = params.authTag.data;
      const out = new Uint8Array(first.length + last.length + tag.length);
      out.set(first, 0); out.set(last, first.length); out.set(tag, first.length + last.length);
      return out;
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
      await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, { algName: 'AES256', key: blob(key) }, params);
      const body = ciphertextAndTag.subarray(0, ciphertextAndTag.length - 16);
      const first = (await cipher.update(blob(body))).data;
      const last = (await cipher.doFinal(null))?.data ?? new Uint8Array(0);
      const out = new Uint8Array(first.length + last.length);
      out.set(first, 0); out.set(last, first.length);
      return out;
    } catch (error) {
      Diag.error('DeviceCryptoPrimitives.aesGcmDecrypt', error);
      throw new Error('CLOUD_CRYPTO');
    }
  }
  async randomBytes(length: number): Promise<Uint8Array> {
    const random = cryptoFramework.createRandom();
    return (await random.generateRandom(length)).data;
  }
}
