import { Driver, On, Component } from '@kit.TestKit';

// UI 树在数据加载时会整棵重建，waitForComponent 返回后再单独 findComponent 可能拿到 null
// 或过期句柄。这里在超时窗口内反复查找，命中后立即点击，规避测试侧的查找竞态。
export async function clickWhenReady(driver: Driver, target: On, timeoutMs: number = 10000, label: string = ''): Promise<void> {
  const deadline = Date.now() + timeoutMs;
  for (;;) {
    const component = await driver.findComponent(target);
    if (component !== null) {
      await component.click();
      return;
    }
    if (Date.now() >= deadline) {
      throw new Error('CLICK_TARGET_NOT_FOUND:' + label);
    }
    await driver.delayMs(200);
  }
}

// waitForComponent 的 RPC 在组件树剧烈重建时偶发永久不返回（不遵守 timeout），
// 用轮询 findComponent 代替它做存在性断言，保证超时一定生效。
export async function appearsWhenReady(driver: Driver, target: On, timeoutMs: number = 10000, label: string = ''): Promise<boolean> {
  const deadline = Date.now() + timeoutMs;
  for (;;) {
    if (await driver.findComponent(target) !== null) { return true; }
    if (Date.now() >= deadline) { return false; }
    await driver.delayMs(200);
  }
}

// waitForComponent 的 RPC 在页面转场/重建时偶发永久不返回，超时后 hypium 继续下一个用例，
// 泄漏的调用与后续 Driver 调用并发，导致整批用例连锁失败。这里统一改为轮询：
// findComponent 每次调用都会按时返回，超时窗口完全可控。
export async function findWhenReady(driver: Driver, target: On, timeoutMs: number = 10000, label: string = ''): Promise<Component> {
  const deadline = Date.now() + timeoutMs;
  for (;;) {
    const component = await driver.findComponent(target);
    if (component !== null) { return component; }
    if (Date.now() >= deadline) { throw new Error('COMPONENT_NOT_READY:' + label); }
    await driver.delayMs(200);
  }
}

// 与 findWhenReady 相同的轮询，但超时返回 null 而不是抛错，
// 用于“先尝试一次、拿不到再补一次点击”这类容错流程。
export async function findOptional(driver: Driver, target: On, timeoutMs: number, label: string = ''): Promise<Component | null> {
  try { return await findWhenReady(driver, target, timeoutMs); } catch (_) { return null; }
}
