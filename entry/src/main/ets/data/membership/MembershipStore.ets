import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { Diag } from '../Diag';

/**
 * Local membership state. Billing is not integrated yet: activation is a local
 * simulation so the member center and badges can render both states.
 * When IAP Kit lands, replace activate/deactivate with real entitlement logic.
 */
export class MembershipStore {
  private static store: preferences.Preferences | undefined = undefined;
  private static member: boolean = false;

  static initialize(context: common.Context): void {
    try {
      if (MembershipStore.store !== undefined) { return; }
      const store = preferences.getPreferencesSync(context, { name: 'xiaoqiao_membership' });
      MembershipStore.store = store;
      MembershipStore.member = store.getSync('member', false) === true;
    } catch (error) {
      Diag.error('MembershipStore.initialize', error);
      throw error as Error;
    }
  }

  static isMember(): boolean { return MembershipStore.member; }

  static activate(): void { MembershipStore.write(true); }

  static deactivate(): void { MembershipStore.write(false); }

  private static write(value: boolean): void {
    try {
      MembershipStore.member = value;
      MembershipStore.store?.putSync('member', value);
      MembershipStore.store?.flushSync();
    } catch (error) {
      MembershipStore.member = !value;
      Diag.error('MembershipStore.write', error);
      throw error as Error;
    }
  }
}
