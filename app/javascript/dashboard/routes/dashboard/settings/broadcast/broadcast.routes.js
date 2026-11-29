import { frontendURL } from '../../../../helper/URLHelper';
import SettingsWrapper from '../SettingsWrapper.vue';
import BroadcastIndex from './Index.vue';

export default {
  routes: [{
    path: frontendURL('accounts/:accountId/settings/broadcast'),
    component: SettingsWrapper,
    children: [
      { path: '', redirect: to => ({ name: 'broadcast_settings', params: to.params }) },
      { path: 'list', name: 'broadcast_settings', component: BroadcastIndex, meta: { permissions: ['administrator'] } },
    ],
  }],
};
