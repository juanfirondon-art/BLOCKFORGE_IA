/// Datos que viajan al arrastrar un bloque desde la paleta al lienzo de scripts.
class PaletteDragData {
  const PaletteDragData(this.type, {this.customId});

  final String type;

  /// Solo para `custom_call`: id del bloque personalizado.
  final String? customId;
}
