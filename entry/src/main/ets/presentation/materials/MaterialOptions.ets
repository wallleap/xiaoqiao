import { SegmentButtonOptions } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';

/** Keep the SDK check beside the optional API so sheets and menus share the same fallback. */
export function applyPopupMaterial(options: SheetOptions | ContextMenuOptions | MenuOptions,
  material: SystemUiMaterial | undefined): void {
  if (deviceInfo.apiAvailable('26.0.0')) {
    if (material !== undefined) {
      options.systemMaterial = material;
    }
  }
}

/** A plain segment background remains in use before API 26. */
export function applySegmentMaterial(options: SegmentButtonOptions, material: SystemUiMaterial | undefined): void {
  if (deviceInfo.apiAvailable('26.0.0')) {
    if (material !== undefined) {
      options.backgroundSystemMaterial = material;
    }
  }
}
