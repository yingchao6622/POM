String bytes(num value) {
  var size = value.toDouble();
  const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB', 'PiB'];
  int index = 0;
  while (size.abs() >= 1024 && index < units.length - 1) {
    size /= 1024;
    index++;
  }
  return '${size.toStringAsFixed(index == 0 ? 0 : 1)} ${units[index]}';
}

String rate(num v) => '${bytes(v)}/s';
String duration(num seconds) {
  final d = Duration(seconds: seconds.toInt());
  return '${d.inDays > 0 ? "${d.inDays} 天 " : ""}${d.inHours % 24} 时 ${d.inMinutes % 60} 分';
}

String stamp(DateTime? t) =>
    t == null ? '—' : t.toLocal().toString().split('.').first;
String fixed(num n) => n.toStringAsFixed(1);
