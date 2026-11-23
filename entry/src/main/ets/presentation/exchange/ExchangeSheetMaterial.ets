import { uiMaterial } from '@kit.ArkUI';
import { ApiInfo } from '../../utils/ApiInfo';

/** API 26 module: dynamically loaded only when the host supplies supported immersive materials. */
export function createExchangeSheetMaterial(): SystemUiMaterial | undefined {
  if (ApiInfo.isLightSenseApiAvailable()) {
    if (!uiMaterial.isImmersiveMaterialSupported()) { return undefined; }
    return new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.THICK,
      applyShadow: true, interactive: false });
  }
  return undefined;
}
