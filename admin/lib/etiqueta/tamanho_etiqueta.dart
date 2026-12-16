import 'package:shared_preferences/shared_preferences.dart';

/// Tamanhos de etiqueta suportados pelo Controle.
enum TamanhoEtiqueta {
  m80x50(80, 50),
  m100x100(100, 100),
  m100x150(100, 150),
  m60x40(60, 40);

  const TamanhoEtiqueta(this.larguraMm, this.alturaMm);

  final double larguraMm;
  final double alturaMm;

  String get rotulo => '${larguraMm.round()} × ${alturaMm.round()} mm';
}

/// Tamanho usado enquanto ninguém escolher outro neste computador (o do rolo
/// da fábrica).
const tamanhoEtiquetaPadrao = TamanhoEtiqueta.m80x50;

const _chave = 'etiqueta_tamanho';

/// Tamanho guardado neste computador; sem escolha, o padrão.
Future<TamanhoEtiqueta> lerTamanhoEtiqueta() async {
  final prefs = await SharedPreferences.getInstance();
  final nome = prefs.getString(_chave);
  for (final t in TamanhoEtiqueta.values) {
    if (t.name == nome) return t;
  }
  return tamanhoEtiquetaPadrao;
}

Future<void> gravarTamanhoEtiqueta(TamanhoEtiqueta t) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_chave, t.name);
}
