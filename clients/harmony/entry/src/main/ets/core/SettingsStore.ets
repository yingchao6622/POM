import { preferences } from '@kit.ArkData'
import { asset } from '@kit.AssetStoreKit'
import { util } from '@kit.ArkTS'
import { common, ConfigurationConstant } from '@kit.AbilityKit'

export class Settings {
  public base: string
  public token: string
  public theme: string

  constructor(base: string = '', token: string = '', theme: string = '跟随系统') {
    this.base = base
    this.token = token
    this.theme = theme
  }
}

export function normalizeBase(raw: string): string {
  const base = raw.trim().replace(/\/+$/, '')
  if (!/^https?:\/\/(?:[\w.-]+|\[[\da-fA-F:]+\])(?::\d+)?(?:\/[^?#\s]*)?$/.test(base)) {
    throw new Error('请输入完整的 HTTP 或 HTTPS 服务地址')
  }
  return base
}

export function applyTheme(context: common.UIAbilityContext, theme: string): void {
  context.getApplicationContext().setColorMode(theme === '深色' ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK :
    theme === '浅色' ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT : ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET)
}

// 可替换为 @kit.UniversalKeystoreKit 的 HUKS 实现，使用不可导出密钥加解密 Token。
export interface SecretStore {
  read(alias: string): Promise<string>
  write(alias: string, secret: string): Promise<void>
  remove(alias: string): Promise<void>
}

class AssetSecrets implements SecretStore {
  private query(alias: string): asset.AssetMap {
    const query: asset.AssetMap = new Map<asset.Tag, asset.Value>()
    query.set(asset.Tag.ALIAS, new util.TextEncoder().encodeInto(alias))
    return query
  }

  async read(alias: string): Promise<string> {
    const query = this.query(alias)
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL)
    const rows = await asset.query(query)
    return util.TextDecoder.create('utf-8').decodeToString(rows[0].get(asset.Tag.SECRET) as Uint8Array)
  }

  async write(alias: string, secret: string): Promise<void> {
    const data = this.query(alias)
    data.set(asset.Tag.SECRET, new util.TextEncoder().encodeInto(secret))
    await asset.add(data)
  }

  async remove(alias: string): Promise<void> {
    await asset.remove(this.query(alias))
  }
}

export class SettingsStore {
  private secrets: SecretStore

  constructor(secrets: SecretStore = new AssetSecrets()) {
    this.secrets = secrets
  }

  async load(context: common.UIAbilityContext): Promise<Settings> {
    const prefs = await preferences.getPreferences(context, { name: 'pom' })
    const alias = await prefs.get('alias', '') as string
    return new Settings(await prefs.get('base', '') as string, alias ? await this.secrets.read(alias) : '',
      await prefs.get('theme', '跟随系统') as string)
  }

  async save(context: common.UIAbilityContext, settings: Settings): Promise<void> {
    const prefs = await preferences.getPreferences(context, { name: 'pom' })
    const old = await prefs.get('alias', '') as string
    const alias = settings.token ? util.generateRandomUUID() : ''
    if (alias) {
      await this.secrets.write(alias, settings.token)
    }
    await prefs.put('base', settings.base)
    await prefs.put('alias', alias)
    await prefs.put('theme', settings.theme)
    await prefs.flush()
    if (old) {
      await this.secrets.remove(old).catch(() => {})
    }
  }
}
