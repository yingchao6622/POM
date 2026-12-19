import { http } from '@kit.NetworkKit'
import { rcp } from '@kit.RemoteCommunicationKit'
import * as M from '../models/Models'

function part(value: string): string {
  if (!value || value === '.' || value === '..') {
    throw new Error('缺少设备或资源名称')
  }
  return encodeURIComponent(value)
}

export class ApiClient {
  public base: string
  private token: string

  constructor(base: string = '', token: string = '') {
    this.base = base
    this.token = token
  }

  headers(): Record<string, string> {
    const headers: Record<string, string> = {}
    if (this.token) {
      headers['Authorization'] = 'Bearer ' + this.token
    }
    return headers
  }

  private async request<T>(path: string, method: http.RequestMethod = http.RequestMethod.GET,
    body: string = ''): Promise<T> {
    const req = http.createHttp()
    try {
      const headers = this.headers()
      headers['Content-Type'] = 'application/json'
      const options: http.HttpRequestOptions = {
        header: headers, method: method, usingCache: false, connectTimeout: 8000,
        readTimeout: 35000, expectDataType: http.HttpDataType.STRING
      }
      if (body) {
        options.extraData = body
      }
      const response = await req.request(this.base + '/api/v1/' + path, options)
      return M.unwrap<T>(response.responseCode, response.result as string)
    } finally {
      req.destroy()
    }
  }

  overview(): Promise<M.Overview> {
    return this.request<M.Overview>('overview')
  }

  devices(): Promise<M.Device[]> {
    return this.request<M.Device[]>('devices')
  }

  deviceConfigs(): Promise<M.DeviceConfig[]> {
    return this.request<M.DeviceConfig[]>('devices/config')
  }

  createDevice(draft: M.DeviceDraft, secret: string): Promise<M.DeviceConfig> {
    return this.request<M.DeviceConfig>('devices', http.RequestMethod.POST, draft.body(secret))
  }

  updateDevice(draft: M.DeviceDraft, secret: string = ''): Promise<M.DeviceConfig> {
    return this.request<M.DeviceConfig>('devices/' + part(draft.id.trim()), http.RequestMethod.PUT, draft.body(secret))
  }

  deleteDevice(id: string): Promise<Object> {
    return this.request<Object>('devices/' + part(id), http.RequestMethod.DELETE)
  }

  testDevice(id: string): Promise<M.DeviceTest> {
    return this.request<M.DeviceTest>('devices/' + part(id) + '/test', http.RequestMethod.POST)
  }

  alerts(limit: number = 50): Promise<M.Alert[]> {
    return this.request<M.Alert[]>('alerts?limit=' + limit)
  }

  test(): Promise<Object> {
    return this.request<Object>('alerts/test', http.RequestMethod.POST)
  }

  series(id: string, metric: string, range: string): Promise<M.Series> {
    return this.request<M.Series>('metrics/series?device_id=' + part(id) + '&metric=' + part(metric) + '&range=' + part(range))
  }

  cluster(id: string): Promise<M.Cluster> {
    return this.request<M.Cluster>('pve/' + part(id) + '/cluster')
  }

  action(id: string, guest: M.Guest, action: string): Promise<Object> {
    const data: Record<string, string> = { 'action': action }
    return this.request<Object>('pve/' + part(id) + '/nodes/' + part(guest.node) + '/' + part(guest.type) +
      '/' + guest.vmid + '/action', http.RequestMethod.POST, JSON.stringify(data))
  }

  nas(id: string): Promise<M.NAS> {
    return this.request<M.NAS>('truenas/' + part(id) + '/status')
  }

  dismiss(id: string, uuid: string): Promise<Object> {
    return this.request<Object>('truenas/' + part(id) + '/alerts/' + part(uuid) + '/dismiss', http.RequestMethod.POST)
  }

  router(id: string): Promise<M.Router> {
    return this.request<M.Router>('mikrotik/' + part(id) + '/status')
  }

  toggle(id: string, name: string, disabled: boolean): Promise<Object> {
    const data: Record<string, boolean> = { 'disabled': disabled }
    return this.request<Object>('mikrotik/' + part(id) + '/interfaces/' + part(name) + '/toggle',
      http.RequestMethod.POST, JSON.stringify(data))
  }

  wrt(id: string): Promise<M.Wrt> {
    return this.request<M.Wrt>('openwrt/' + part(id) + '/status')
  }

  private clashPath(id: string): string {
    return 'openclash/' + part(id) + '/'
  }

  status(id: string): Promise<M.Clash> {
    return this.request<M.Clash>(this.clashPath(id) + 'status')
  }

  proxies(id: string): Promise<M.ProxyList> {
    return this.request<M.ProxyList>(this.clashPath(id) + 'proxies')
  }

  select(id: string, group: string, name: string): Promise<Object> {
    const data: Record<string, string> = { 'name': name }
    return this.request<Object>(this.clashPath(id) + 'proxies/' + part(group), http.RequestMethod.PUT, JSON.stringify(data))
  }

  private probe(url: string, timeout: number): string {
    return '/delay?url=' + part(url) + '&timeout=' + timeout
  }

  delay(id: string, name: string, url: string = 'https://www.gstatic.com/generate_204', timeout: number = 5000): Promise<M.Delay> {
    return this.request<M.Delay>(this.clashPath(id) + 'proxies/' + part(name) + this.probe(url, timeout), http.RequestMethod.POST)
  }

  groupDelay(id: string, name: string, url: string = 'https://www.gstatic.com/generate_204', timeout: number = 5000): Promise<M.Delays> {
    return this.request<M.Delays>(this.clashPath(id) + 'groups/' + part(name) + this.probe(url, timeout), http.RequestMethod.POST)
  }

  connections(id: string): Promise<M.Connections> {
    return this.request<M.Connections>(this.clashPath(id) + 'connections')
  }

  close(id: string, connection: string): Promise<Object> {
    return this.request<Object>(this.clashPath(id) + 'connections/' + part(connection), http.RequestMethod.DELETE)
  }

  closeAll(id: string): Promise<Object> {
    return this.request<Object>(this.clashPath(id) + 'connections', http.RequestMethod.DELETE)
  }

  rules(id: string): Promise<M.Rules> {
    return this.request<M.Rules>(this.clashPath(id) + 'rules')
  }

  providers(id: string, kind: string): Promise<M.Providers> {
    return this.request<M.Providers>(this.clashPath(id) + 'providers/' + part(kind))
  }

  update(id: string, kind: string, name: string): Promise<Object> {
    return this.request<Object>(this.clashPath(id) + 'providers/' + part(kind) + '/' + part(name), http.RequestMethod.PUT)
  }

  // API 12 的 http.RequestMethod 没有 PATCH。
  async config(id: string, key: string, value: string | boolean): Promise<Object> {
    const data: Record<string, Object> = {}
    if (key === 'tun') {
      const tun: Record<string, boolean> = { 'enable': value as boolean }
      data[key] = tun
    } else {
      data[key] = value
    }
    const session = rcp.createSession()
    try {
      const request = new rcp.Request(this.base + '/api/v1/' + this.clashPath(id) + 'config')
      request.method = 'PATCH'
      request.headers = { 'Content-Type': 'application/json' }
      if (this.token) {
        request.headers['Authorization'] = 'Bearer ' + this.token
      }
      request.content = JSON.stringify(data)
      const response = await session.fetch(request)
      return M.unwrap<Object>(response.statusCode, response.toString() ?? '')
    } finally {
      session.close()
    }
  }

  maintain(id: string, op: string): Promise<Object> {
    return this.request<Object>(this.clashPath(id) + part(op), http.RequestMethod.POST)
  }
}
