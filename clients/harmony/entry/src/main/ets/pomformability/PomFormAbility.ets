import { FormExtensionAbility, formBindingData, formInfo, formProvider } from '@kit.FormKit'
import { Want, common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { Summary } from '../models/Models'
import { rate } from '../components/Format'

class Snapshot {
  online: string = '—'
  speed: string = '等待应用同步'
  alarms: string = '—'
}

function store(context: common.Context): preferences.Preferences {
  return preferences.getPreferencesSync(context, { name: 'cards' })
}

export function publish(context: common.Context, summary: Summary): void {
  const prefs = store(context)
  const data = new Snapshot()
  data.online = summary.devices_online + ' / ' + summary.devices_total
  data.speed = '↓ ' + rate(summary.openclash_down_bps) + '  ↑ ' + rate(summary.openclash_up_bps)
  data.alarms = String(summary.alerts_count)
  const encoded = JSON.stringify(data)
  if (prefs.getSync('snapshot', '') === encoded) {
    return
  }
  prefs.putSync('snapshot', encoded)
  prefs.flush().catch(() => {})
  const ids = prefs.getSync('ids', []) as string[]
  ids.forEach((id: string) => {
    formProvider.updateForm(id, formBindingData.createFormBindingData(data)).catch(() => {})
  })
}

export default class PomFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const prefs = store(this.context)
    const id = String(want.parameters?.[formInfo.FormParam.IDENTITY_KEY] ?? '')
    const ids = prefs.getSync('ids', []) as string[]
    if (id && !ids.includes(id)) {
      ids.push(id)
      prefs.putSync('ids', ids)
      prefs.flush().catch(() => {})
    }
    return formBindingData.createFormBindingData(prefs.getSync('snapshot', JSON.stringify(new Snapshot())) as string)
  }

  onRemoveForm(id: string): void {
    const prefs = store(this.context)
    const ids = prefs.getSync('ids', []) as string[]
    prefs.putSync('ids', ids.filter((item: string) => item !== id))
    prefs.flush().catch(() => {})
  }
}
