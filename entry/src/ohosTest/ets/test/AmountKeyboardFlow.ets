import { Driver, ON } from '@kit.TestKit';
import { clickWhenReady, findWhenReady, findOptional } from './DriverHelpers';

export async function enterAmount(driver: Driver, fieldId: string, value: string): Promise<void> {
  const input = await findOptional(driver, ON.id(fieldId), 5000);
  if (input === null) { throw new Error('MISSING_AMOUNT_INPUT_' + fieldId); }
  await input.click();
  const clear = await findOptional(driver, ON.id(fieldId + '-key-清空'), 5000);
  if (clear === null) { throw new Error('MISSING_AMOUNT_KEYBOARD_' + fieldId); }
  await clear.click();
  for (const digit of value) {
    await clickWhenReady(driver, ON.id(fieldId + '-key-' + digit), 10000);
  }
}

export async function hideAmountKeyboard(driver: Driver, fieldId: string): Promise<void> {
  await clickWhenReady(driver, ON.id(fieldId + '-hide-keyboard'), 10000);
  for (let attempt = 0; attempt < 20; attempt++) {
    if (await driver.findComponent(ON.id(fieldId + '-native-keyboard')) === null) { return; }
    await driver.delayMs(50);
  }
  throw new Error('AMOUNT_KEYBOARD_STILL_VISIBLE_' + fieldId);
}
