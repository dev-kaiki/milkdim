import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milkdim_admin/etiqueta/imprimir_etiqueta.dart';
import 'package:milkdim_admin/etiqueta/tamanho_etiqueta.dart';

/// No celular a impressora é usada pelo app dela. A tela de impressão do
/// Android só oferece papel padrão (A4, carta) e a etiqueta saía minúscula.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const compartilhar = MethodChannel('dev.fluttercommunity.plus/share');
  const pastas = MethodChannel('plugins.flutter.io/path_provider');
  const impressao = MethodChannel('net.nfet.printing');
  final canais = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final pdf = Uint8List.fromList([37, 80, 68, 70, 1, 2, 3]);

  late Directory pasta;
  late List<MethodCall> compartilhou;
  late List<MethodCall> imprimiu;
  late String resposta;

  setUp(() {
    pasta = Directory.systemTemp.createTempSync('etiqueta');
    compartilhou = [];
    imprimiu = [];
    resposta = 'com.impressora/.Abrir';
    canais.setMockMethodCallHandler(pastas, (_) async => pasta.path);
    canais.setMockMethodCallHandler(compartilhar, (c) async {
      compartilhou.add(c);
      return resposta;
    });
    canais.setMockMethodCallHandler(impressao, (c) async {
      imprimiu.add(c);
      return 1;
    });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    for (final c in [pastas, compartilhar, impressao]) {
      canais.setMockMethodCallHandler(c, null);
    }
    pasta.deleteSync(recursive: true);
  });

  test('celular manda o PDF da etiqueta ao app da impressora', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(await enviarEtiqueta(pdf, TamanhoEtiqueta.m72x50), isTrue);
    expect(imprimiu, isEmpty, reason: 'a tela de impressão não tem 72 × 50');
    final args = compartilhou.single.arguments as Map;
    final caminho = (args['paths'] as List).single as String;
    expect(caminho, endsWith('etiqueta_72x50.pdf'));
    expect(args['mimeTypes'], ['application/pdf']);
    expect(File(caminho).readAsBytesSync(), pdf);
  });

  test('fechar sem escolher um app conta como não impressa', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    resposta = '';
    expect(await enviarEtiqueta(pdf, TamanhoEtiqueta.m72x50), isFalse);
  });

  test('dois envios seguidos', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(await enviarEtiqueta(pdf, TamanhoEtiqueta.m72x50), isTrue);
    expect(await enviarEtiqueta(pdf, TamanhoEtiqueta.m72x50), isTrue);
  });
}
