import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milkdim_app/pages/home_page.dart';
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
  testWidgets('tela inicial mostra o aviso e abre a janela com as novidades', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildMilkdimTheme(),
      home: HomePage(
        vendedor: const {'codigo': '1', 'nome': 'Teste'},
        pendentesParaCaptura: 0,
        atualizador: _Novo(),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('Nova versão disponível: 1.9.0'), findsOneWidget);
    await t.tap(find.text('Atualizar'));
    await t.pumpAndSettle();
    expect(find.text('- Teste'), findsOneWidget);
    expect(find.text('Depois'), findsOneWidget);
  });

  testWidgets('captura visual sem atualizador não mostra nada', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildMilkdimTheme(),
      home: const HomePage(
          vendedor: {'codigo': '1', 'nome': 'Teste'}, pendentesParaCaptura: 0),
    ));
    await t.pumpAndSettle();
    expect(find.byType(AvisoAtualizacao), findsNothing);
  });
}
