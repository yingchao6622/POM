typedef Json = Map<String, dynamic>;
Json obj(dynamic v) => v is Json ? v : <String, dynamic>{};
List<dynamic> array(dynamic v) => v is List ? v : const [];
String str(dynamic v) => v?.toString() ?? '';
num n(dynamic v) => num.tryParse(str(v)) ?? 0;
bool flag(dynamic v) => v == true || v == 1 || v == 'true';
List<T> rows<T>(dynamic v, T Function(Json) parse) =>
    array(v).whereType<Json>().map(parse).toList();
DateTime? date(dynamic v) {
  final i = int.tryParse(str(v));
  if (i != null)
    return DateTime.fromMillisecondsSinceEpoch(i < 100000000000 ? i * 1000 : i);
  return DateTime.tryParse(str(v))?.toLocal();
}
