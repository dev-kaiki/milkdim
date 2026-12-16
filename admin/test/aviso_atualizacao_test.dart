import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milkdim_admin/pages/home_page.dart';
import 'package:milkdim_atualizacao/milkdim_atualizacao.dart';
import 'package:milkdim_ui/milkdim_ui.dart';

class _Novo implements Atualizador {
  int procuras = 0;
  @override
  Future<VersaoDisponivel?> procurar() async {
    procuras++;
    return const VersaoDisponivel(
      build: 9,
      versao: '1.9.0',
      notas: '- Teste',
      obrigatoria: false,
      arquivo: 'controle/9/x.exe',
      tamanho: 1,
      sha256: '',
    );
  }

  @override
  Future<File> baixar(VersaoDisponivel v, void Function(double) p) =>
      throw UnimplementedError();
  @override
  Future<void> instalar(File arquivo) => throw UnimplementedError();
  @override
  Future<void> pedirPermissao() async {}
  @override
  Future<bool> podeInstalar() async => true;
}

void main() {
  for (final (nome, tamanho) in [
    ('larga', const Size(1366, 768)),
    ('celular', const Size(390, 800)),
  ]) {
    testWidgets('aviso acima das abas, em todas elas ($nome)', (t) async {
      t.view.physicalSize = tamanho;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: buildMilkdimTheme(),
        home: HomePage(
          abasDeTeste: [for (var i = 0; i < 6; i++) Center(child: Text('aba $i'))],
          atualizador: _Novo(),
        ),
      ));
      await t.pumpAndSettle();
      final aviso = find.text('Nova versão disponível: 1.9.0');
      expect(aviso, findsOneWidget);
      expect(t.getBottomLeft(aviso).dy, lessThan(t.getTopLeft(find.text('aba 0')).dy));
      await t.tap(find.byIcon(Icons.receipt_long_rounded));
      await t.pumpAndSettle();
      expect(aviso, findsOneWidget);
      expect(find.text('aba 3'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('mudar a largura da janela não procura de novo', (t) async {
    final a = _Novo();
    t.view.physicalSize = const Size(1366, 768);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildMilkdimTheme(),
      home: HomePage(
        abasDeTeste: [for (var i = 0; i < 6; i++) Text('aba $i')],
        atualizador: a,
      ),
    ));
    await t.pumpAndSettle();
    t.view.physicalSize = const Size(600, 768);
    await t.pumpAndSettle();
    expect(a.procuras, 1);
  });
}
