import { uiMaterial } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { FilterMaterials } from './FilterMaterials';

/** Dynamically imported only on API 26+. Do not statically import from older-compatible page modules. */
export function createFilterMaterials(): FilterMaterials | undefined {
  if (deviceInfo.apiAvailable('26.0.0')) {
    // 不做 isImmersiveMaterialSupported() 门控：materialColor 赋色与背板在低算力
    // 设备（模拟器）上照常渲染，只是没有完整光感滤镜；返回 undefined 会让组件侧
    // 传出 undefined 材质，在 ENABLE 模式下反而恢复系统默认蓝色材质。
    return {
      // ENABLE 模式下关闭组件材质必须显式传 Material.empty；传 undefined 恢复默认。
      empty: uiMaterial.Material.empty,
      // Search title controls use an untinted light material, like the native back control.
      searchControl: new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
        applyShadow: false, interactive: true, lightEffect: {} }),
      action: new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
        materialColor: $r('app.color.xq_app_filter_action_tint'), applyShadow: false, interactive: true, lightEffect: {} }),
      chip: new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
        materialColor: $r('app.color.xq_app_filter_material_tint'), applyShadow: false, interactive: true, lightEffect: {} }),
      // 选中态必须显式赋品牌橙；缺省时系统按默认主题色渲染为蓝色。
      selectedChip: new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
        materialColor: $r('app.color.xq_brand'), applyShadow: false, interactive: true, lightEffect: {} }),
      // Follow the official SegmentButton transparent-backplate example; do not reuse the tinted chip material.
      segment: new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
        colorInvert: true, applyShadow: false, interactive: true, lightEffect: {} }),
      menu: new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.THICK,
        applyShadow: true, interactive: true, lightEffect: {} })
    };
  }
  return undefined;
}
