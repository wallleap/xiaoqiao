import { hdsMaterial } from '@kit.UIDesignKit';
import { ApiInfo } from './ApiInfo';
import { Diag } from '../data/Diag';

/**
 * 沉浸光感能力判定：沉浸光感的渲染管线自 API 26 起可用。
 * 低版本设备上任何材质类型都可能渲染异常（如图标背景变黑），
 * 因此 API 26 以下回退 NONE（无材质，HDS 默认图标外观）；
 * API 26 及以上按设备材质列表选择 IMMERSIVE 或 ADAPTIVE。
 */
export class ImmersiveUtil {
  private static immersiveSupported: boolean | undefined = undefined;

  private static isImmersiveMaterialSupported(): boolean {
    if (ImmersiveUtil.immersiveSupported === undefined) {
      let supported: boolean = false;
      try {
        supported = hdsMaterial.getSystemMaterialTypes().includes(hdsMaterial.MaterialType.IMMERSIVE);
      } catch (error) {
        Diag.error('ImmersiveUtil.isImmersiveMaterialSupported', error);
        supported = false;
      }
      ImmersiveUtil.immersiveSupported = supported;
    }
    return ImmersiveUtil.immersiveSupported;
  }

  static materialType(): hdsMaterial.MaterialType {
    if (!ApiInfo.isLightSenseApiAvailable()) {
      return hdsMaterial.MaterialType.NONE;
    }
    return ImmersiveUtil.isImmersiveMaterialSupported() ?
      hdsMaterial.MaterialType.IMMERSIVE : hdsMaterial.MaterialType.ADAPTIVE;
  }

  /**
   * 低版本设备上 HdsNavigation 标题栏图标的默认容器底色渲染为深色，
   * 显式置为透明以恢复原生纯图标外观；API 26 及以上保持默认材质容器。
   */
  static iconBackground(): ResourceColor | undefined {
    return ApiInfo.isLightSenseApiAvailable() ? undefined : Color.Transparent;
  }
}
