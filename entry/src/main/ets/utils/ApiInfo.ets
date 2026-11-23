import { deviceInfo } from '@kit.BasicServicesKit';

/**
 * 设备 API 能力统一判定，避免各页面分散重复查询。
 */
export class ApiInfo {
  private static lightSenseApiAvailable: boolean | undefined = undefined;
  private static hdsPatternStandardAvailable: boolean | undefined = undefined;

  /** 沉浸光感材质接口（uiMaterial 及相关 systemMaterial 选项）自 API 26 起可用。 */
  static isLightSenseApiAvailable(): boolean {
    if (ApiInfo.lightSenseApiAvailable === undefined) {
      ApiInfo.lightSenseApiAvailable = deviceInfo.apiAvailable('26.0.0');
    }
    return ApiInfo.lightSenseApiAvailable;
  }

  /** 原生 HDS 标准图形组件（如系统取色器）是否可用。 */
  static isHdsPatternStandardAvailable(): boolean {
    if (ApiInfo.hdsPatternStandardAvailable === undefined) {
      ApiInfo.hdsPatternStandardAvailable = deviceInfo.sdkApiVersion >= 26 &&
        canIUse('SystemCapability.UIDesign.HDSPattern.Standard');
    }
    return ApiInfo.hdsPatternStandardAvailable;
  }
}
