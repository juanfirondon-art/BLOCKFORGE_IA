/// Helpers de conversión de valores compartidos por el intérprete de bloques.

double asNum(dynamic v) {
  if (v is num) return v.toDouble();
  if (v is bool) return v ? 1 : 0;
  if (v is String) {
    final t = v.trim().replaceAll(',', '.');
    if (t.isEmpty) return 0;
    return double.tryParse(t) ?? 0;
  }
  return 0;
}

double? tryNum(dynamic v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim().replaceAll(',', '.'));
  return null;
}

/// Regla de verdad estilo Scratch.
bool truthy(dynamic v) {
  if (v == null) return false;
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) {
    final t = v.trim().toLowerCase();
    return !(t.isEmpty || t == 'false' || t == '0' || t == 'no');
  }
  return true;
}

/// Convierte cualquier valor a texto legible (1.0 -> "1", 1.5 -> "1.5").
String valueToText(dynamic v) {
  if (v == null) return '';
  if (v is num) {
    if (v.isFinite && v == v.roundToDouble()) return v.round().toString();
    return v.toString();
  }
  if (v is bool) return v ? 'true' : 'false';
  return v.toString();
}

/// Igualdad laxa: 1 == "1" es true, "hola" == "hola" es true.
bool looseEquals(dynamic a, dynamic b) {
  if (a is num && b is num) return a == b;
  if (a == null && b == null) return true;
  final an = tryNum(a);
  final bn = tryNum(b);
  if (an != null && bn != null) return an == bn;
  return valueToText(a) == valueToText(b);
}
