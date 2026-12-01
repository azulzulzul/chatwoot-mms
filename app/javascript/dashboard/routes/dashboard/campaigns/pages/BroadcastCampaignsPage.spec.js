import { flushPromises, shallowMount } from '@vue/test-utils';
import BroadcastCampaignsPage from './BroadcastCampaignsPage.vue';

const mocks = vi.hoisted(() => ({
  get: vi.fn(),
  axiosGet: vi.fn(),
  dispatch: vi.fn(),
}));

vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({
    getters: { 'inboxes/getInboxes': [{ id: 1, name: 'WhatsApp' }] },
    dispatch: mocks.dispatch,
  }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/ApiClient', () => ({
  default: class {
    constructor() {
      this.url = '/api/v1/accounts/1/broadcast_campaigns';
    }

    get(...args) {
      return mocks.get.apply(this, args);
    }
  },
}));

const campaign = {
  id: 1,
  title: 'Campanye',
  status: 'active',
  total: 729,
  sent: 1,
  pending: 728,
  failed: 0,
  opt_out: 0,
  progress: 1,
  count_mode: 'fixed',
  messages_per_window: 25,
};

const mountPage = () =>
  shallowMount(BroadcastCampaignsPage, {
    global: {
      stubs: {
        CampaignLayout: { template: '<div><slot /></div>' },
        NextButton: {
          props: ['label'],
          template: '<button>{{ label }}</button>',
        },
      },
    },
  });

describe('BroadcastCampaignsPage', () => {
  beforeEach(() => {
    window.axios = { get: mocks.axiosGet };
    mocks.get.mockResolvedValue({ data: [campaign] });
    mocks.axiosGet.mockResolvedValue({
      data: { data: [], total: 729, page: 1, per_page: 25, total_pages: 30 },
    });
    mocks.dispatch.mockResolvedValue();
  });

  it('renders compact campaign statistics and progress', async () => {
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain('729');
    expect(wrapper.text()).toContain('1');
    expect(wrapper.text()).toContain('728');
    expect(wrapper.text()).toContain('1%');
    wrapper.unmount();
  });

  it('loads page two using server pagination metadata', async () => {
    const wrapper = mountPage();
    await flushPromises();
    expect(wrapper.text()).toContain('Halaman 1 dari 30');

    wrapper.vm.changePage(2);
    await flushPromises();
    expect(mocks.axiosGet).toHaveBeenLastCalledWith(
      '/api/v1/accounts/1/broadcast_campaigns/1/messages',
      { params: expect.objectContaining({ page: 2, per_page: 25 }) }
    );
    wrapper.unmount();
  });

  it('resets to page one when filters change', async () => {
    vi.useFakeTimers();
    const wrapper = mountPage();
    await flushPromises();
    wrapper.vm.page = 3;
    await wrapper.findAll('select')[1].setValue('scheduled');
    await flushPromises();
    expect(wrapper.vm.page).toBe(1);
    expect(mocks.axiosGet).toHaveBeenLastCalledWith(
      '/api/v1/accounts/1/broadcast_campaigns/1/messages',
      { params: expect.objectContaining({ page: 1, status: 'scheduled' }) }
    );

    wrapper.vm.page = 2;
    await wrapper
      .find('input[placeholder="Cari kontak atau teks..."]')
      .setValue('hello');
    await vi.advanceTimersByTimeAsync(300);
    await flushPromises();
    expect(wrapper.vm.page).toBe(1);
    expect(mocks.axiosGet).toHaveBeenLastCalledWith(
      '/api/v1/accounts/1/broadcast_campaigns/1/messages',
      { params: expect.objectContaining({ page: 1, q: 'hello' }) }
    );

    await wrapper.findAll('select')[1].setValue('');
    await flushPromises();
    expect(mocks.axiosGet).toHaveBeenLastCalledWith(
      '/api/v1/accounts/1/broadcast_campaigns/1/messages',
      { params: expect.objectContaining({ page: 1, status: undefined }) }
    );

    const searchInput = wrapper.find(
      'input[placeholder="Cari kontak atau teks..."]'
    );
    const statusSelect = wrapper.findAll('select')[1];
    expect(searchInput.classes()).toContain('h-10');
    expect(statusSelect.classes()).toContain('h-10');
    wrapper.unmount();
    vi.useRealTimers();
  });

  it('renders date and time in Jadwal and Terkirim columns', async () => {
    const scheduledAt = '2026-12-01T08:15:00.000Z';
    const sentAt = '2026-12-01T09:45:00.000Z';
    const formatOpts = {
      day: '2-digit',
      month: '2-digit',
      year: 'numeric',
      hour: '2-digit',
      minute: '2-digit',
      hour12: false,
    };
    mocks.axiosGet.mockImplementation(url => {
      if (url.endsWith('/messages')) {
        return Promise.resolve({
          data: {
            data: [
              {
                id: 10,
                contact_name: 'Budi',
                phone_number: '+628123456789',
                scheduled_at: scheduledAt,
                sent_at: sentAt,
                status: 'sent',
                spun_text: 'Halo Budi',
              },
            ],
            total: 1,
            page: 1,
            per_page: 25,
            total_pages: 1,
          },
        });
      }
      return Promise.resolve({ data: { count: 0 } });
    });

    const wrapper = mountPage();
    await flushPromises();

    const rowCells = wrapper.findAll('tbody tr td');
    expect(rowCells[1].text()).toBe(
      new Date(scheduledAt).toLocaleString('id-ID', formatOpts)
    );
    expect(rowCells[2].text()).toBe(
      new Date(sentAt).toLocaleString('id-ID', formatOpts)
    );
    expect(rowCells[1].text()).toMatch(/\d{2}[:.]\d{2}/);
    expect(rowCells[2].text()).toMatch(/\d{2}[:.]\d{2}/);
    wrapper.unmount();
  });
});
