import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { image } from '@kit.ImageKit';
import { BackupFileInfo, BackupFiles } from './BackupFiles';
import { BackupZip } from './BackupZip';
import { ImageCompressionPreset, imageCompressionPreset } from '../../domain/model/ImageCompression';
import { Diag } from '../Diag';

export interface StoredLedgerResource { relativePath: string; sha256: string; bytes: number; mimeType: string; }
/** 单个 PDF 附件上限；完整备份包仍受 PACKAGE_MAX_BYTES 与条目数限制。 */
export const MAX_PDF_ATTACHMENT_BYTES: number = 8 * 1024 * 1024;
export class LedgerResources {
  readonly root: string;
  private readonly context: common.Context;
  constructor(context: common.Context, name: string) {
    if (!/^[a-zA-Z0-9_-]+\.db$/.test(name)) { throw new Error('RESOURCE_DATABASE_NAME'); }
    this.context = context; this.root = context.filesDir + '/ledger_assets/' + name.slice(0, -3);
  }
  static safe(path: string): boolean { return BackupZip.validPath('assets/' + path) && path !== 'ledger.db' && path !== 'manifest.json'; }
  private static format(data: Uint8Array): string {
    if (data.length >= 8 && [137,80,78,71,13,10,26,10].every((value: number, index: number) => data[index] === value)) { return 'png'; }
    if (data.length >= 3 && data[0] === 255 && data[1] === 216 && data[2] === 255) { return 'jpg'; }
    if (data.length >= 12 && String.fromCharCode(...Array.from(data.slice(0, 4))) === 'RIFF' &&
      String.fromCharCode(...Array.from(data.slice(8, 12))) === 'WEBP') { return 'webp'; }
    if (data.length >= 5 && [37,80,68,70,45].every((value: number, index: number) => data[index] === value)) { return 'pdf'; }
    if (data.length <= 1024 * 1024) {
      const text = util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(data);
      if (/<svg\b/i.test(text) && !/<!DOCTYPE|<!ENTITY|<\s*(script|foreignObject)\b|\bon\w+\s*=|@import|url\s*\(/i.test(text) &&
        !/\b(?:href|src)\s*=\s*["'](?!#)/i.test(text)) { return 'svg'; }
    }
    throw new Error('RESOURCE_FORMAT');
  }
  static async validate(path: string, file: string): Promise<void> {
    try {
      if (!LedgerResources.safe(path) || (await fs.lstat(file)).isSymbolicLink()) { throw new Error('RESOURCE_PATH'); }
      const data = new Uint8Array(await BackupFiles.read(file));
      if (LedgerResources.format(data) !== path.split('.').pop()) { throw new Error('RESOURCE_FORMAT'); }
    } catch (error) {
      Diag.error('LedgerResources.validate', error);
      throw error as Error;
    }
  }
  async remove(kind: string, relativePath: string): Promise<void> {
    try {
      if ((kind !== 'images' && kind !== 'icons' && kind !== 'documents') || !relativePath.startsWith(kind + '/') ||
        !LedgerResources.safe(relativePath)) { throw new Error('RESOURCE_PATH'); }
      const path = this.root + '/' + relativePath;
      if (await fs.access(path)) { await fs.unlink(path); }
    } catch (error) {
      Diag.error('LedgerResources.remove', error);
      throw error as Error;
    }
  }
  async put(kind: string, source: string): Promise<StoredLedgerResource> {
    try {
      if (kind !== 'images' && kind !== 'icons' && kind !== 'documents') { throw new Error('RESOURCE_KIND'); }
      let data: ArrayBuffer;
      if (kind === 'documents') {
        try { data = await BackupFiles.read(source, MAX_PDF_ATTACHMENT_BYTES); }
        catch (error) {
          if ((error as Error).message === 'PACKAGE_SIZE') { throw new Error('PDF_SIZE'); }
          throw error as Error;
        }
      } else { data = await BackupFiles.read(source); }
      const extension = LedgerResources.format(new Uint8Array(data));
      if (kind === 'images' && extension === 'svg') { throw new Error('RESOURCE_FORMAT'); }
      if (kind === 'documents' && extension !== 'pdf') { throw new Error('RESOURCE_FORMAT'); }
      const temporary = this.context.cacheDir + '/xiaoqiao-resource-' + util.generateRandomUUID();
      try {
        await BackupFiles.write(temporary, data);
        const info = await BackupFiles.info(temporary, '');
        const relative = kind + '/' + info.sha256 + '.' + extension;
        await BackupFiles.mkdir(this.root + '/' + kind);
        const destination = this.root + '/' + relative;
        if (!await fs.access(destination)) { await fs.rename(temporary, destination); }
        else {
          await LedgerResources.validate(relative, destination);
          if ((await BackupFiles.info(destination, relative)).sha256 !== info.sha256) { throw new Error('RESOURCE_HASH'); }
        }
        return { relativePath: relative, sha256: info.sha256, bytes: info.bytes,
          mimeType: extension === 'svg' ? 'image/svg+xml' : extension === 'jpg' ? 'image/jpeg' :
            extension === 'pdf' ? 'application/pdf' : 'image/' + extension };
      } finally { await BackupFiles.remove(temporary); }
    } catch (error) {
      Diag.error('LedgerResources.put', error);
      throw error as Error;
    }
  }

  async putImage(source: string, qualityKey: string): Promise<StoredLedgerResource> {
    try {
      const preset = imageCompressionPreset(qualityKey);
      if (preset.key === 'original' || preset.maxEdge <= 0) { return this.put('images', source); }
      const original = await BackupFiles.read(source, 32 * 1024 * 1024);
      let sourceImage: image.ImageSource | undefined = undefined;
      let pixelMap: image.PixelMap | undefined = undefined;
      let packer: image.ImagePacker | undefined = undefined;
      const temporary = this.context.cacheDir + '/xiaoqiao-image-' + util.generateRandomUUID();
      try {
        sourceImage = image.createImageSource(source);
        const info = await sourceImage.getImageInfo();
        const longest = Math.max(info.size.width, info.size.height);
        const ratio = longest > preset.maxEdge ? preset.maxEdge / longest : 1;
        const width = Math.max(1, Math.round(info.size.width * ratio));
        const height = Math.max(1, Math.round(info.size.height * ratio));
        const desiredSize: image.Size = { width: width, height: height };
        const decoding: image.DecodingOptions = { desiredSize: desiredSize, editable: false };
        pixelMap = await sourceImage.createPixelMap(decoding);
        const format = info.alphaType === image.AlphaType.OPAQUE ? 'image/jpeg' : 'image/png';
        packer = image.createImagePacker();
        const packing: image.PackingOption = { format: format, quality: preset.quality };
        const encoded = await packer.packToData(pixelMap, packing);
        if (ratio === 1 && encoded.byteLength >= original.byteLength) { return this.put('images', source); }
        await BackupFiles.write(temporary, encoded);
        return await this.put('images', temporary);
      } finally {
        if (packer !== undefined) { try { await packer.release(); } catch (_) { /* Native cleanup is best effort. */ } }
        if (pixelMap !== undefined) { try { await pixelMap.release(); } catch (_) { /* Native cleanup is best effort. */ } }
        if (sourceImage !== undefined) { try { await sourceImage.release(); } catch (_) { /* Native cleanup is best effort. */ } }
        await BackupFiles.remove(temporary);
      }
    } catch (error) {
      Diag.error('LedgerResources.putImage', error);
      throw error as Error;
    }
  }
  static async catalog(root: string): Promise<BackupFileInfo[]> {
    try {
      const result: BackupFileInfo[] = [];
      if (!await fs.access(root)) { return result; }
      if ((await fs.lstat(root)).isSymbolicLink()) { throw new Error('RESOURCE_PATH'); }
      const kinds = await fs.listFile(root);
      for (const kind of kinds) {
        if ((kind !== 'images' && kind !== 'icons' && kind !== 'documents') || !(await fs.lstat(root + '/' + kind)).isDirectory() ||
          (await fs.lstat(root + '/' + kind)).isSymbolicLink()) { throw new Error('RESOURCE_PATH'); }
        for (const name of await fs.listFile(root + '/' + kind)) {
          const relative = kind + '/' + name;
          await LedgerResources.validate(relative, root + '/' + relative);
          const info = await BackupFiles.info(root + '/' + relative, 'assets/' + relative);
          if (name.split('.')[0] !== info.sha256) { throw new Error('RESOURCE_HASH'); }
          result.push(info);
          if (result.length > 2046) { throw new Error('PACKAGE_SIZE'); }
        }
      }
      return result;
    } catch (error) {
      Diag.error('LedgerResources.catalog', error);
      throw error as Error;
    }
  }
}
