export function bytes(value: number): string {
  const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB', 'PiB']
  let index = 0
  while (value >= 1024 && index < units.length - 1) {
    value /= 1024
    index++
  }
  return value.toFixed(index === 0 ? 0 : 1) + ' ' + units[index]
}

export function rate(value: number): string {
  return bytes(value) + '/s'
}

export function uptime(sec: number): string {
  return Math.floor(sec / 86400) + '天 ' + Math.floor(sec / 3600) % 24 + '时 ' + Math.floor(sec / 60) % 60 + '分'
}

export function latencyColor(ms: number): ResourceColor {
  return ms < 0 ? $r('app.color.muted') : ms === 0 || ms >= 400 ? $r('app.color.danger') : ms >= 180 ? $r('app.color.warning') : $r('app.color.accent')
}

export function message(error: Error): string {
  return error.message || '请求失败，请检查网络和配置'
}

export function confirmAction(label: string, run: () => void): void {
  AlertDialog.show({
    title: '确认操作',
    message: label + '？',
    primaryButton: { value: '取消', action: () => {} },
    secondaryButton: { value: '确认', fontColor: $r('app.color.danger'), action: run }
  })
}
