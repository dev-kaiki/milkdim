import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:milkdim_atualizacao/milkdim_atualizacao.dart';
import 'package:milkdim_ui/milkdim_ui.dart';

Map<String, dynamic> _l(int build,
        {String notas = '', bool obrigatoria = false}) =>
    {
      'build': build,
      'versao': '1.$build.0',
      'notas': notas,
      'obrigatoria': obrigatoria,
      'arquivo': 'vendedor/$build.apk',
      'tamanho': 10,
      'sha256': 'a' * 64,
    };

class _Falso implements Atualizador {
  _Falso(this.versao);
  VersaoDisponivel? versao;
  Object? falhaBaixar;
  bool permitido = true;
  int procuras = 0, baixadas = 0, instaladas = 0, pedidos = 0;
  Completer<void>? espera;

  @override
  Future<VersaoDisponivel?> procurar() async {
    procuras++;
    return versao;
  }

  @override
  Future<File> baixar(
      VersaoDisponivel v, void Function(double) progresso) async {
    baixadas++;
    progresso(0.5);
    if (espera != null) await espera!.future;
    if (falhaBaixar != null) throw falhaBaixar!;
    progresso(1);
    return File('x');
  }

  @override
  Future<bool> podeInstalar() async => permitido;
  @override
  Future<void> pedirPermissao() async {
    pedidos++;
    permitido = true;
  }

  @override
  Future<void> instalar(File arquivo) async => instaladas++;
}

VersaoDisponivel _v({bool obrigatoria = false}) =>
    escolherVersao([_l(5, notas: '- Etiqueta nova', obrigatoria: obrigatoria)], 4)!;

Future<void> _abrir(WidgetTester t, _Falso f) async {
  await t.pumpWidget(MaterialApp(
    theme: buildMilkdimTheme(),
    home: Scaffold(body: Column(children: [AvisoAtualizacao(atualizador: f)])),
  ));
  await t.pumpAndSettle();
}

void main() {
  group('escolherVersao', () {
    test('nada novo: null', () {
      expect(escolherVersao([], 3), isNull);
      expect(escolherVersao([_l(3), _l(2)], 3), isNull);
    });

    test('pega a maior, mesmo fora de ordem', () {
      expect(escolherVersao([_l(4), _l(6), _l(5)], 3)!.build, 6);
    });

    test('versão pulada obrigatória torna a atualização obrigatória', () {
      expect(
          escolherVersao([_l(5, obrigatoria: true), _l(6)], 4)!.obrigatoria,
          isTrue);
      expect(
          escolherVersao([_l(5, obrigatoria: true), _l(6)], 5)!.obrigatoria,
          isFalse);
    });

    test('junta as notas do que a pessoa ainda não tem', () {
      expect(
          escolherVersao(
                  [_l(4, notas: 'a'), _l(5, notas: 'b'), _l(6), _l(7, notas: 'c')],
                  4)!
              .notas,
          'c\nb');
    });
  });

  group('baixarConferindo', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('milkdim_at'));
    tearDown(() => dir.deleteSync(recursive: true));

    final dados = List.generate(5000, (i) => i % 251);
    http.StreamedResponse resposta(List<int> b, {int status = 200}) =>
        http.StreamedResponse(
            Stream.fromIterable([
              for (var i = 0; i < b.length; i += 700)
                b.sublist(i, (i + 700).clamp(0, b.length))
            ]),
            status);
    Future<File> baixar(http.StreamedResponse r,
            {List<double>? p, Duration semDados = const Duration(seconds: 5)}) =>
        baixarConferindo(
          origem: r,
          destino: File('${dir.path}/a.apk'),
          tamanho: dados.length,
          sha256Esperado: '${sha256.convert(dados)}',
          progresso: (x) => p?.add(x),
          semDados: semDados,
        );

    test('arquivo certo fica com o nome final', () async {
      final p = <double>[];
      final f = await baixar(resposta(dados), p: p);
      expect(f.readAsBytesSync(), dados);
      expect(p.last, 1);
      expect(dir.listSync().length, 1);
    });

    test('um byte trocado, faltando ou sobrando: descarta tudo', () async {
      final trocado = [...dados]..[100] ^= 1;
      for (final b in [
        trocado,
        dados.sublist(0, dados.length - 1),
        [...dados, 0],
      ]) {
        await expectLater(
            baixar(resposta(b)), throwsA(isA<FalhaAtualizacao>()));
        expect(dir.listSync(), isEmpty);
      }
    });

    test('arquivoConfere só aceita o arquivo idêntico', () async {
      final f = File('${dir.path}/b.apk');
      final sha = '${sha256.convert(dados)}';
      expect(await arquivoConfere(f, dados.length, sha), isFalse);
      f.writeAsBytesSync([...dados]..[7] ^= 1);
      expect(await arquivoConfere(f, dados.length, sha), isFalse);
      f.writeAsBytesSync(dados);
      expect(await arquivoConfere(f, dados.length, sha), isTrue);
    });

    test('resposta de erro não vira arquivo', () async {
      await expectLater(baixar(resposta(dados, status: 404)),
          throwsA(isA<FalhaAtualizacao>()));
      expect(dir.listSync(), isEmpty);
    });

    test('conexão parada não espera para sempre', () async {
      final c = StreamController<List<int>>()..add(dados.sublist(0, 100));
      await expectLater(
          baixar(http.StreamedResponse(c.stream, 200),
              semDados: const Duration(milliseconds: 100)),
          throwsA(isA<TimeoutException>()));
      await c.close();
    });
  });

  group('aviso', () {
    testWidgets('sem versão nova não ocupa espaço', (t) async {
      await _abrir(t, _Falso(null));
      expect(find.byType(MdBanner), findsNothing);
      expect(t.getSize(find.byType(AvisoAtualizacao)).height, 0);
    });

    testWidgets('mostra o que mudou, baixa e instala', (t) async {
      final f = _Falso(_v())..espera = Completer<void>();
      await _abrir(t, f);
      expect(find.text('Nova versão disponível: 1.5.0'), findsOneWidget);
      await t.tap(find.text('Atualizar'));
      await t.pumpAndSettle();
      expect(find.text('- Etiqueta nova'), findsOneWidget);
      await t.tap(find.text('Atualizar agora'));
      await t.pump();
      await t.pump();
      expect(find.text('Baixando… 50%'), findsOneWidget);
      f.espera!.complete();
      await t.pumpAndSettle();
      expect(f.instaladas, 1);
    });

    testWidgets('"Depois" fecha e a faixa continua', (t) async {
      final f = _Falso(_v());
      await _abrir(t, f);
      await t.tap(find.text('Atualizar'));
      await t.pumpAndSettle();
      await t.tap(find.text('Depois'));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(MdBanner), findsOneWidget);
      expect(f.baixadas, 0);
    });

    testWidgets('obrigatória abre sozinha e não tem "Depois"', (t) async {
      await _abrir(t, _Falso(_v(obrigatoria: true)));
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Depois'), findsNothing);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('obrigatória que falha deixa continuar trabalhando',
        (t) async {
      final f = _Falso(_v(obrigatoria: true))
        ..falhaBaixar = const FalhaAtualizacao('Sem internet.');
      await _abrir(t, f);
      await t.tap(find.text('Atualizar agora'));
      await t.pumpAndSettle();
      expect(find.text('Sem internet.'), findsOneWidget);
      f.falhaBaixar = null;
      await t.tap(find.text('Continuar sem atualizar'));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(MdBanner), findsOneWidget);
    });

    testWidgets('sem permissão do Android: pede e depois instala sem baixar de novo',
        (t) async {
      final f = _Falso(_v())..permitido = false;
      await _abrir(t, f);
      await t.tap(find.text('Atualizar'));
      await t.pumpAndSettle();
      await t.tap(find.text('Atualizar agora'));
      await t.pumpAndSettle();
      expect(f.instaladas, 0);
      // Voltar sem permitir não instala nem sai da tela.
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(f.instaladas, 0);
      expect(find.text('Permitir'), findsOneWidget);
      await t.tap(find.text('Permitir'));
      await t.pumpAndSettle();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(f.pedidos, 1);
      expect(f.instaladas, 1);
      expect(f.baixadas, 1);
    });

    testWidgets('obrigatória não interrompe outra tela aberta por cima',
        (t) async {
      final f = _Falso(null);
      await t.pumpWidget(MaterialApp(
        theme: buildMilkdimTheme(),
        home: Scaffold(
          body: Builder(
            builder: (c) => Column(children: [
              AvisoAtualizacao(
                  atualizador: f, intervalo: const Duration(minutes: 1)),
              TextButton(
                onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(
                    builder: (_) => const Scaffold(body: Text('Pedido')))),
                child: const Text('abrir'),
              ),
            ]),
          ),
        ),
      ));
      await t.pumpAndSettle();
      await t.tap(find.text('abrir'));
      await t.pumpAndSettle();
      f.versao = _v(obrigatoria: true);
      await t.pump(const Duration(minutes: 1));
      await t.pumpAndSettle();
      expect(f.procuras, 2);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Pedido'), findsOneWidget);
    });
  });
}
