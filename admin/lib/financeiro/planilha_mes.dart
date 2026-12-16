// lib/financeiro/planilha_mes.dart
//
// A planilha do Financeiro: os mesmos números do PDF, com a mesma cara, em
// cinco abas. Os totais são fórmulas: se alguém corrigir um valor nas listas,
// o resumo acompanha.
import 'dart:math' as math;
import 'dart:typed_data';

import 'marca_relatorio.dart';
import 'painel_financeiro.dart';
import 'relatorio_mes.dart';
import 'resumo_financeiro.dart';
import 'xlsx.dart';

const _reais = r'"R$" #,##0.00;[Red]-"R$" #,##0.00';
const _pct = '0%';
const _dataFmt = 'dd/mm/yyyy';

const _cabecalho = Estilo(
    negrito: true, cor: CorMarca.laranjaEscuro, fundo: CorMarca.amarelo);
const _total = Estilo(negrito: true, fundo: CorMarca.amareloClaro);
const _faixa = Estilo(fundo: CorMarca.amarelo);

Estilo _corpo(int i) => Estilo(
    fundo: i.isOdd ? CorMarca.creme : CorMarca.branco,
    bordaBaixo: CorMarca.borda);

double _r(int centavos) => centavos / 100;

/// Linha onde começa o cabeçalho das tabelas, abaixo da faixa.
const _topo = 6;

/// Gera o .xlsx do mês.
Future<Uint8List> planilhaDoRelatorio(RelatorioMes r) async {
  final d = r.dados;
  final logo = await logoDaMarca();
  final mesAno = '${nomesMeses[d.mes - 1]} de ${d.ano}';

  /// Faixa amarela com o logo, o nome da aba e o mês, até a coluna [fim].
  void faixa(Aba a, String titulo, int fim) {
    a.larguras[1] = 2.5;
    a.alturas.addAll({1: 10, 2: 26, 3: 20, 4: 10, 5: 14});
    for (var l = 1; l <= 4; l++) {
      a.pintar(1, l, fim + 1, l, _faixa);
    }
    a.larguras[fim + 1] = 2.5;
    // O texto começa depois do logo; nas abas, a coluna B é larga o bastante.
    a.por(2, 2, titulo,
        const Estilo(negrito: true, tamanho: 18, fundo: CorMarca.amarelo, recuo: 10));
    a.por(2, 3, '$mesAno  ·  ${r.geradoEm}',
        const Estilo(cor: CorMarca.laranjaEscuro, fundo: CorMarca.amarelo, recuo: 10));
    if (logo != null) {
      const h = 50.0;
      a.imagem = (
        png: logo,
        altura: h,
        largura: h * proporcaoDoLogo(logo),
        x: 16,
        y: 8
      );
    }
  }

  /// Escreve uma tabela a partir de ([col], [lin]); devolve a linha do total
  /// (ou da última linha, sem total). Lista vazia ganha um aviso.
  int tabela(
    Aba a,
    int col,
    int lin,
    List<String> cab,
    List<List<Object?>> linhas, {
    required List<String?> formatos,
    List<Object?> Function(int de, int ate)? total,
  }) {
    // Datas, números de pedido e textos à esquerda; valores à direita.
    bool aEsquerda(String? f) => f == null || f == '' || f == _dataFmt;
    a.alturas[lin] = 22;
    for (final (i, c) in cab.indexed) {
      a.por(col + i, lin, c,
          _cabecalho.com(alinhar: aEsquerda(formatos[i]) ? Alinhar.esquerda : Alinhar.direita));
    }
    if (linhas.isEmpty) {
      for (var i = 0; i < cab.length; i++) {
        a.por(col + i, lin + 1, i == 0 ? 'Nenhum lançamento.' : null,
            _corpo(0).com(cor: CorMarca.textoSuave));
      }
      return lin + 1;
    }
    for (final (k, l) in linhas.indexed) {
      for (final (i, v) in l.indexed) {
        a.por(
            col + i,
            lin + 1 + k,
            v,
            _corpo(k).com(
                formato: formatos[i] == '' ? null : formatos[i],
                // Texto comprido encolhe; número que não cabe viraria "###".
                encolher: formatos[i] == null,
                alinhar: aEsquerda(formatos[i])
                    ? Alinhar.esquerda
                    : Alinhar.direita));
      }
      a.alturas.putIfAbsent(lin + 1 + k, () => 18);
    }
    final fim = lin + linhas.length;
    if (total == null) return fim;
    for (final (i, v) in total(lin + 1, fim).indexed) {
      a.por(
          col + i,
          fim + 1,
          v,
          _total.com(
              formato: formatos[i] == _dataFmt || formatos[i] == ''
                  ? null
                  : formatos[i],
              alinhar: i == 0 || formatos[i] == null
                  ? Alinhar.esquerda
                  : Alinhar.direita));
    }
    a.alturas[fim + 1] = 20;
    return fim + 1;
  }

  void secao(Aba a, int col, int lin, String nome) {
    a.alturas[lin] = 24;
    a.por(col, lin, nome, const Estilo(negrito: true, tamanho: 13));
  }

  Formula soma(int col, int de, int ate, num v) =>
      Formula('SUM(${celula(col, de)}:${celula(col, ate)})', v);

  final res = d.resumo;
  final vendas = _r(res.vendasCentavos), gastos = _r(res.saidasCentavos);

  // ---- Pedidos ----
  final ped = Aba('Pedidos', corGuia: CorMarca.laranja);
  faixa(ped, 'Pedidos entregues', 7);
  ped.larguras.addAll({2: 13, 3: 11, 4: 40, 5: 22, 6: 20, 7: 16});
  final fimPed = tabela(
    ped,
    2,
    _topo,
    const ['Data', 'Pedido', 'Cliente', 'Cidade', 'Vendedor', 'Valor'],
    [
      for (final (i, p) in d.entregues.indexed)
        [
          p.finalizadoEm?.toLocal(),
          int.tryParse(r.entregues[i][1]) ?? r.entregues[i][1],
          r.entregues[i][2],
          (p.clienteCidade ?? '').trim(),
          (p.vendedorNome ?? '').trim().isNotEmpty
              ? p.vendedorNome!.trim()
              : (p.vendedorCodigo ?? '').trim(),
          p.total,
        ],
    ],
    formatos: const [_dataFmt, '', null, null, null, _reais],
    total: (de, ate) =>
        ['Total', null, null, null, null, soma(7, de, ate, vendas)],
  );
  ped
    ..linhasFixas = _topo
    ..linhaRepetida = _topo;
  final temPedidos = d.entregues.isNotEmpty;
  if (temPedidos) ped.filtro = 'B$_topo:G${fimPed - 1}';

  // ---- Gastos ----
  final gas = Aba('Gastos', corGuia: CorMarca.cinzaBarra, paisagem: true);
  faixa(gas, 'Gastos', 10);
  gas.larguras.addAll(
      {2: 13, 3: 24, 4: 38, 5: 16, 6: 3, 7: 24, 8: 13, 9: 16, 10: 10});
  final fimGas = tabela(
    gas,
    2,
    _topo,
    const ['Data', 'Categoria', 'Descrição', 'Valor'],
    [
      for (final s in d.saidas)
        [s.data, d.categoriaDe(s), s.descricao.trim(), _r(s.valorCentavos)],
    ],
    formatos: const [_dataFmt, null, null, _reais],
    total: (de, ate) => ['Total', null, null, soma(5, de, ate, gastos)],
  );
  final temGastos = d.saidas.isNotEmpty;

  /// Ranking com % do total: nome, quantidade, valor e participação.
  int ranking(Aba a, int col, int lin, String nome, String qtd,
      List<LinhaValor> l, int totalCent) {
    final fim = lin + l.length;
    return tabela(
      a,
      col,
      lin,
      [nome, qtd, 'Valor', '% do total'],
      [
        for (final (k, x) in l.indexed)
          [
            x.rotulo.trim(),
            x.quantidade,
            _r(x.centavos),
            Formula(
                'IF(${celula(col + 2, fim + 1)}=0,0,'
                '${celula(col + 2, lin + 1 + k)}/${celula(col + 2, fim + 1)})',
                totalCent == 0 ? 0 : x.centavos / totalCent),
          ],
      ],
      formatos: const [null, '#,##0', _reais, _pct],
      total: (de, ate) => [
        'Total',
        soma(col + 1, de, ate, l.fold<int>(0, (s, x) => s + x.quantidade)),
        soma(col + 2, de, ate,
            _r(l.fold<int>(0, (s, x) => s + x.centavos))),
        soma(col + 3, de, ate, totalCent == 0 ? 0 : 1),
      ],
    );
  }

  final fimCat = ranking(gas, 7, _topo, 'Categoria', 'Lançamentos',
      res.porCategoria, res.saidasCentavos);
  gas
    ..linhasFixas = _topo
    ..linhaRepetida = _topo;
  if (temGastos) gas.filtro = 'B$_topo:E${fimGas - 1}';

  /// Barras deitadas de um ranking já escrito; no máximo 10 nomes.
  void graficoRanking(Aba a, String titulo, int col, int lin, List<LinhaValor> l,
      int cor, {required int c1, required int c2, required int l1}) {
    if (l.isEmpty) return;
    final n = math.min(10, l.length);
    a.graficos.add(Grafico(
      titulo: titulo,
      categorias: intervaloColuna(a.nome, col, lin + 1, lin + n),
      rotulos: [for (final x in l.take(n)) x.rotulo.trim()],
      series: [
        SerieGrafico('Valor', cor,
            intervaloColuna(a.nome, col + 2, lin + 1, lin + n),
            [for (final x in l.take(n)) _r(x.centavos)]),
      ],
      coluna: c1,
      linha: l1,
      colunaFim: c2,
      linhaFim: l1 + 4 + (n * 1.4).ceil(),
      deitado: true,
      formato: r'"R$" #,##0',
    ));
  }

  graficoRanking(gas, 'Gastos por categoria', 7, _topo, res.porCategoria,
      CorMarca.laranja,
      c1: 7, c2: 10, l1: fimCat + 2);

  // ---- Vendas ----
  final ven = Aba('Vendas', corGuia: CorMarca.laranja, paisagem: true);
  faixa(ven, 'Vendas', 10);
  ven.larguras.addAll(
      {2: 52, 3: 12, 4: 16, 5: 12, 6: 3, 7: 34, 8: 11, 9: 16, 10: 12});
  final fimProd = ranking(ven, 2, _topo, 'Produto', 'Unidades', res.porProduto,
      res.vendasCentavos);
  final fimVend = ranking(ven, 7, _topo, 'Vendedor', 'Pedidos',
      res.porVendedor, res.vendasCentavos);
  secao(ven, 7, fimVend + 2, 'Melhores clientes');
  final fimCli = tabela(
    ven,
    7,
    fimVend + 3,
    const ['Cliente', 'Pedidos', 'Valor', '% do total'],
    [
      for (final (k, x) in d.clientes.indexed)
        [
          x.rotulo,
          x.quantidade,
          _r(x.centavos),
          // Sobre as vendas do mês, não sobre a soma dos dez primeiros.
          Formula(
              'IF(${celula(9, fimVend)}=0,0,${celula(9, fimVend + 4 + k)}/${celula(9, fimVend)})',
              res.vendasCentavos == 0 ? 0 : x.centavos / res.vendasCentavos),
        ],
    ],
    formatos: const [null, '#,##0', _reais, _pct],
  );
  graficoRanking(ven, 'Vendas por produto', 2, _topo, res.porProduto,
      CorMarca.laranja,
      c1: 2, c2: 5, l1: fimProd + 2);
  graficoRanking(ven, 'Vendas por vendedor', 7, _topo, res.porVendedor,
      CorMarca.laranja,
      c1: 7, c2: 10, l1: fimCli + 2);
  ven.linhasFixas = _topo - 1;

  // ---- Mês a mês ----
  const nomeSerie = 'Mês a mês';
  final ser = Aba(nomeSerie, corGuia: CorMarca.amarelo);
  faixa(ser, nomeSerie, 8);
  ser.larguras.addAll({2: 24, 3: 12, 4: 17, 5: 17, 6: 17, 7: 12, 8: 16});
  final serie = d.serie;
  Formula margem(int l, MesSerie? m, int v, int g) => Formula(
      'IF(D$l<=0,"—",F$l/D$l)', v <= 0 ? '—' : (v - g) / v);
  Formula ticket(int l, int v, int n) =>
      Formula('IF(C$l=0,"—",D$l/C$l)', n == 0 ? '—' : _r(v) / n);
  final fimSer = tabela(
    ser,
    2,
    _topo,
    const [
      'Mês', 'Pedidos', 'Vendas', 'Gastos', 'Resultado', 'Margem', 'Ticket médio'
    ],
    [
      for (final (k, m) in serie.indexed)
        () {
          final l = _topo + 1 + k;
          return <Object?>[
            '${nomesMeses[m.mes - 1]} ${m.ano}',
            m.pedidos,
            _r(m.vendasCentavos),
            _r(m.saidasCentavos),
            Formula('D$l-E$l', _r(m.resultadoCentavos)),
            margem(l, m, m.vendasCentavos, m.saidasCentavos),
            ticket(l, m.vendasCentavos, m.pedidos),
          ];
        }(),
    ],
    formatos: const [null, '#,##0', _reais, _reais, _reais, _pct, _reais],
    total: (de, ate) {
      final v = serie.fold<int>(0, (s, m) => s + m.vendasCentavos);
      final g = serie.fold<int>(0, (s, m) => s + m.saidasCentavos);
      final n = serie.fold<int>(0, (s, m) => s + m.pedidos);
      return [
        'Total',
        soma(3, de, ate, n),
        soma(4, de, ate, _r(v)),
        soma(5, de, ate, _r(g)),
        soma(6, de, ate, _r(v - g)),
        margem(ate + 1, null, v, g),
        ticket(ate + 1, v, n),
      ];
    },
  );
  ser.linhasFixas = _topo;

  Grafico doze({required int c2, required int l1, required int l2}) => Grafico(
        titulo: 'Vendas e gastos nos últimos 12 meses',
        categorias:
            intervaloColuna(nomeSerie, 2, _topo + 1, _topo + serie.length),
        rotulos: [
          for (final m in serie) '${nomesMeses[m.mes - 1]} ${m.ano}'
        ],
        series: [
          SerieGrafico(
              'Vendas',
              CorMarca.laranja,
              intervaloColuna(nomeSerie, 4, _topo + 1, _topo + serie.length),
              [for (final m in serie) _r(m.vendasCentavos)]),
          SerieGrafico(
              'Gastos',
              CorMarca.cinzaBarra,
              intervaloColuna(nomeSerie, 5, _topo + 1, _topo + serie.length),
              [for (final m in serie) _r(m.saidasCentavos)]),
        ],
        coluna: 2,
        linha: l1,
        colunaFim: c2,
        linhaFim: l2,
      );
  final temSerie = serie.any((m) => m.temDado);
  if (temSerie) {
    ser.graficos.add(doze(c2: 8, l1: fimSer + 2, l2: fimSer + 18));
  }

  // ---- Resumo (a primeira aba) ----
  final rsm = Aba('Resumo', corGuia: CorMarca.amarelo);
  faixa(rsm, 'Relatório financeiro', 12);
  // Quatro cartões de duas colunas, com uma coluna estreita entre eles.
  for (var k = 0; k < 4; k++) {
    rsm.larguras[2 + 3 * k] = 12.5;
    rsm.larguras[3 + 3 * k] = 14;
    if (k < 3) rsm.larguras[4 + 3 * k] = 1.8;
  }
  final celVendas = temPedidos ? Formula('Pedidos!G$fimPed', vendas) : vendas;
  final celGastos = temGastos ? Formula('Gastos!E$fimGas', gastos) : gastos;
  final ticketMedio = d.ticketMedioCentavos;
  // Na ordem dos cartões: valor vivo (fórmula) e o formato.
  final valores = <(Object?, String?)>[
    (celVendas, _reais),
    (celGastos, _reais),
    (Formula('B8-E8', _r(res.resultadoCentavos)), _reais),
    (
      Formula('IF(B8=0,"—",H8/B8)',
          res.vendasCentavos == 0 ? '—' : res.resultadoCentavos / res.vendasCentavos),
      _pct
    ),
    (
      temPedidos
          ? Formula('COUNTA(Pedidos!D${_topo + 1}:D${fimPed - 1})', res.pedidos)
          : 0,
      '#,##0'
    ),
    (
      Formula('IF(B12=0,"—",B8/B12)',
          ticketMedio == null ? '—' : vendas / res.pedidos),
      _reais
    ),
    if (d.mesAtual)
      (_r(res.aReceberCentavos), _reais)
    else
      (cartoesDoResumo(d)[6].valor, null),
    (cartoesDoResumo(d)[7].valor, null),
  ];
  for (final (i, c) in cartoesDoResumo(d).indexed) {
    final principal = i < 4;
    final col = 2 + 3 * (i % 4);
    final l = principal ? 7 : 11;
    final fundo = principal ? CorMarca.amareloClaro : CorMarca.creme;
    rsm.mesclar(col, l, col + 1, l, c.rotulo,
        Estilo(tamanho: 10, cor: CorMarca.textoSuave, fundo: fundo, recuo: 1));
    rsm.mesclar(
        col,
        l + 1,
        col + 1,
        l + 1,
        valores[i].$1,
        Estilo(
            negrito: true,
            tamanho: principal ? 17 : 13,
            fundo: fundo,
            formato: valores[i].$2,
            alinhar: Alinhar.esquerda,
            recuo: 1));
    if (principal) {
      final v = c.variacao;
      final pct = v?.pct;
      rsm.mesclar(
          col,
          l + 2,
          col + 1,
          l + 2,
          v == null
              ? null
              : v.texto ??
                  (pct == 0 ? '0%' : '${pct! > 0 ? '▲' : '▼'} ${pct.abs()}%'),
          Estilo(
              negrito: true,
              tamanho: 10,
              fundo: fundo,
              recuo: 1,
              cor: switch (v?.sentido ?? 0) {
                > 0 => CorMarca.verde,
                < 0 => CorMarca.vermelho,
                _ => CorMarca.textoSuave,
              }));
    }
  }
  rsm.alturas.addAll({6: 6, 7: 20, 8: 27, 9: 20, 10: 8, 11: 20, 12: 24});
  rsm.por(
      2,
      13,
      [
        if (d.comparacao != null) notaVariacao(d),
        if (r.aviso != null) r.aviso!,
      ].join(' '),
      const Estilo(tamanho: 9, cor: CorMarca.textoSuave));
  var linhaLivre = 15;
  if (temSerie) {
    rsm.graficos.add(doze(c2: 12, l1: linhaLivre, l2: linhaLivre + 16));
    linhaLivre += 18;
  }

  /// Os cinco primeiros de um ranking, lado a lado no resumo.
  int cinco(int col, int lin, String nome, List<LinhaValor> l) {
    rsm.alturas[lin] = 22;
    rsm.mesclar(col, lin, col + 3, lin, nome, _cabecalho);
    rsm.mesclar(col + 4, lin, col + 4, lin, 'Valor',
        _cabecalho.com(alinhar: Alinhar.direita));
    if (l.isEmpty) {
      rsm.mesclar(col, lin + 1, col + 4, lin + 1, 'Nenhum lançamento.',
          _corpo(0).com(cor: CorMarca.textoSuave));
      return lin + 1;
    }
    for (final (k, x) in l.take(5).indexed) {
      rsm.alturas[lin + 1 + k] = 18;
      rsm.mesclar(col, lin + 1 + k, col + 3, lin + 1 + k, x.rotulo.trim(),
          _corpo(k).com(encolher: true));
      rsm.mesclar(col + 4, lin + 1 + k, col + 4, lin + 1 + k, _r(x.centavos),
          _corpo(k).com(formato: _reais, alinhar: Alinhar.direita));
    }
    return lin + math.min(5, l.length);
  }

  final f1 = cinco(2, linhaLivre, 'Produtos mais vendidos', res.porProduto);
  final f2 = cinco(8, linhaLivre, 'Maiores gastos', res.porCategoria);
  final prox = math.max(f1, f2) + 2;
  cinco(2, prox, 'Vendas por vendedor', res.porVendedor);
  cinco(8, prox, 'Melhores clientes', d.clientes);

  return gerarXlsx([rsm, ven, gas, ped, ser],
      titulo: 'MilkDim · Financeiro · $mesAno', autor: 'MilkDim');
}
