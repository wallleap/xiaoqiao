import { uiMaterial } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';

/** API 26 module: dynamically loaded only when the host supplies supported immersive materials. */
export function createExchangeSheetMaterial(): SystemUiMaterial | undefined {
  if (deviceInfo.apiAvailable('26.0.0')) {
    if (!uiMaterial.isImmersiveMaterialSupported()) { return undefined; }
    return new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.THICK,
      applyShadow: true, interactive: false });
  }
  return undefined;
}
