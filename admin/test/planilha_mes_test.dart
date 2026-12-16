import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milkdim_admin/financeiro/marca_relatorio.dart';
import 'package:milkdim_admin/financeiro/modelos_financeiro.dart';
import 'package:milkdim_admin/financeiro/painel_financeiro.dart';
import 'package:milkdim_admin/financeiro/planilha_mes.dart';
import 'package:milkdim_admin/financeiro/relatorio_mes.dart';
import 'package:milkdim_admin/financeiro/resumo_financeiro.dart';
import 'package:milkdim_admin/financeiro/xlsx.dart';
import 'package:milkdim_admin/models/pedido.dart';
import 'package:milkdim_admin/services/salvar_arquivo.dart';

final _agora = DateTime(2026, 12, 16, 9);

Pedido _ped(int id, double total, {String cliente = 'Padaria', DateTime? em}) =>
    Pedido(
      id: id,
      numero: '$id',
      itens: [PedidoItem(nome: 'Pudim', preco: total / 2, quantidade: 2)],
      total: total,
      status: 'finalizado',
      clienteNome: cliente,
      clienteCidade: 'Cidade Teste',
      vendedorNome: 'Ana',
      finalizadoEm: em ?? DateTime(2026, 12, 5, 10),
    );

RelatorioMes _rel({
  List<Pedido> pedidos = const [],
  List<Saida> saidas = const [],
  bool mesAtual = true,
}) {
  const nomes = {1: 'Matéria-prima'};
  return montarRelatorio(
    ano: 2026,
    mes: 12,
    geradoEm: _agora,
    mesAtual: mesAtual,
    resumo: resumirMes(
        entregues: pedidos,
        prontos: [_ped(99, 70)],
        saidas: saidas,
        nomesCategorias: nomes),
    comparacao: compararMes(
        ano: 2026, mes: 12, agora: _agora, entregues: pedidos, saidas: saidas),
    saidas: saidas,
    nomesCategorias: nomes,
    entregues: pedidos,
    serie: serieDozeMeses(
        ano: 2026, mes: 12, entregues: pedidos, saidas: saidas),
    clientes: melhoresClientes(pedidos),
  );
}

Saida _gasto(int cent, String descricao) => Saida(
    id: 1,
    data: DateTime(2026, 12, 8),
    categoriaId: 1,
    descricao: descricao,
    valorCentavos: cent);

Map<String, String> _abrir(Uint8List b) => {
      for (final f in ZipDecoder().decodeBytes(b))
        if (f.name.endsWith('.xml') || f.name.endsWith('.rels'))
          f.name: utf8.decode(f.content as List<int>),
    };

/// O XML da célula na aba [n] (a partir de 1).
String _cel(Map<String, String> x, int n, String ref) =>
    RegExp('<c r="$ref"[^>]*?(?:/>|>.*?</c>)')
        .firstMatch(x['xl/worksheets/sheet$n.xml']!)!
        .group(0)!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('planilha do mês', () {
    test('cinco abas; totais são fórmulas com o valor já calculado', () async {
      final x = _abrir(await planilhaDoRelatorio(_rel(
          pedidos: [_ped(1, 100), _ped(2, 50)],
          saidas: [_gasto(3000, 'Luz')])));
      expect(
          RegExp('<sheet name="([^"]+)"')
              .allMatches(x['xl/workbook.xml']!)
              .map((m) => m[1]),
          ['Resumo', 'Vendas', 'Gastos', 'Pedidos', 'Mês a mês']);
      expect(_cel(x, 1, 'B8'), contains('<f>Pedidos!G9</f><v>150.0</v>'));
      expect(_cel(x, 1, 'E8'), contains('<f>Gastos!E8</f><v>30.0</v>'));
      expect(_cel(x, 1, 'H8'), contains('<f>B8-E8</f><v>120.0</v>'));
      expect(_cel(x, 1, 'K8'), contains('<v>0.8</v>'));
      expect(_cel(x, 1, 'B12'), contains('<v>2</v>'));
      expect(_cel(x, 1, 'E12'), contains('<v>75.0</v>'));
      expect(_cel(x, 1, 'H12'), contains('<v>70.0</v>'), reason: 'a receber');
      expect(_cel(x, 4, 'G9'), contains('<f>SUM(G7:G8)</f><v>150.0</v>'));
    });

    test('mês vazio gera planilha sem divisão por zero nem gráfico', () async {
      final x = _abrir(await planilhaDoRelatorio(_rel()));
      expect(_cel(x, 1, 'B8'), contains('<v>0.0</v>'));
      expect(_cel(x, 1, 'K8'), contains('<v>—</v>'));
      expect(_cel(x, 1, 'E12'), contains('<v>—</v>'));
      expect(x.keys.where((k) => k.contains('charts/')), isEmpty);
      expect(x['xl/worksheets/sheet4.xml'], contains('Nenhum lançamento.'));
    });

    test('mês passado mostra o melhor vendedor no lugar do a receber',
        () async {
      final r = _rel(pedidos: [_ped(1, 100)], mesAtual: false);
      expect(cartoesDoResumo(r.dados)[6].rotulo, 'Melhor vendedor');
      final x = _abrir(await planilhaDoRelatorio(r));
      expect(_cel(x, 1, 'H12'), contains('Ana'));
    });

    test('texto digitado nunca vira fórmula e é escapado', () async {
      final x = _abrir(await planilhaDoRelatorio(_rel(
        pedidos: [_ped(1, 10, cliente: 'Zé & Cia <"x">')],
        saidas: [_gasto(100, '=1+1\u0001')],
      )));
      final d = _cel(x, 3, 'D7');
      expect(d, contains('t="inlineStr"'));
      expect(d, contains('=1+1</t>'));
      expect(d, isNot(contains('<f>')));
      expect(_cel(x, 4, 'D7'), contains('Zé &amp; Cia &lt;&quot;x&quot;&gt;'));
    });

    test('data vira data do Excel', () async {
      final x = _abrir(
          await planilhaDoRelatorio(_rel(saidas: [_gasto(100, 'Luz')])));
      // 08/12/2026 = 46364 dias depois de 30/12/1899.
      expect(_cel(x, 3, 'B7'), contains('<v>46364</v>'));
    });

    test('muitos lançamentos continuam num arquivo só', () async {
      final x = _abrir(await planilhaDoRelatorio(
          _rel(pedidos: [for (var i = 1; i <= 400; i++) _ped(i, 10)])));
      expect(_cel(x, 1, 'B8'), contains('<f>Pedidos!G407</f><v>4000.0</v>'));
      expect(x['xl/worksheets/sheet4.xml'],
          contains('<autoFilter ref="B6:G406"/>'));
    });
  });

  test('letraColuna passa do Z', () {
    expect([1, 26, 27, 52, 53].map(letraColuna), ['A', 'Z', 'AA', 'AZ', 'BA']);
  });

  test('tetoRedondo e reaisCurto do gráfico do PDF', () {
    expect(tetoRedondo(0), 1);
    expect(tetoRedondo(100), 100);
    expect(tetoRedondo(6577), 10000);
    expect(tetoRedondo(1800), 2000);
    expect(tetoRedondo(2100), 2500);
    expect(reaisCurto(850), '850');
    expect(reaisCurto(7500), '7,5 mil');
    expect(reaisCurto(10000), '10 mil');
  });

  test('notaVariacao: janeiro compara com dezembro', () {
    DadosFinanceiro d(int mes, bool atual) => DadosFinanceiro(
        ano: 2027,
        mes: mes,
        geradoEm: _agora,
        mesAtual: atual,
        resumo: _rel().dados.resumo,
        saidas: const [],
        nomesCategorias: const {},
        entregues: const []);
    expect(notaVariacao(d(1, false)), 'A variação compara com dezembro.');
    expect(notaVariacao(d(12, true)),
        'A variação compara com os mesmos dias de novembro.');
  });

  test('arquivoLivre nunca grava por cima', () {
    final dir = Directory.systemTemp.createTempSync('milkdim_teste');
    addTearDown(() => dir.deleteSync(recursive: true));
    String nome(File f) => f.uri.pathSegments.last;
    expect(nome(arquivoLivre(dir, 'a.xlsx')), 'a.xlsx');
    File('${dir.path}/a.xlsx').createSync();
    expect(nome(arquivoLivre(dir, 'a.xlsx')), 'a (2).xlsx');
    File('${dir.path}/a (2).xlsx').createSync();
    expect(nome(arquivoLivre(dir, 'a.xlsx')), 'a (3).xlsx');
  });
}
