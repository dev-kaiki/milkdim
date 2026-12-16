// lib/financeiro/relatorio_mes.dart
//
// Relatório mensal do Financeiro: o modelo (tudo já em texto) e o PDF.
// Não faz conta nova: usa o resumo, a comparação e as saídas que a tela
// já carregou, com os mesmos textos de variação e margem.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../etiqueta/etiqueta_pdf.dart' show carregarFonte;
import '../models/pedido.dart';
import 'abas/aba_resumo.dart' show textoVariacao;
import 'marca_relatorio.dart';
import 'modelos_financeiro.dart';
import 'painel_financeiro.dart';
import 'resumo_financeiro.dart';

/// Nomes dos meses em português, com inicial maiúscula (índice = mês - 1).
const List<String> nomesMeses = [
  'Janeiro',
  'Fevereiro',
  'Março',
  'Abril',
  'Maio',
  'Junho',
  'Julho',
  'Agosto',
  'Setembro',
  'Outubro',
  'Novembro',
  'Dezembro',
];

const String _semDado = '—';
const String _listaVazia = 'Nenhum lançamento.';

/// Nota do período antigo, igual na tela e no PDF.
const String textoAvisoHistorico = 'Até 23/11/2026, a data é a do pedido.';

/// Até novembro de 2026 (inclusive) a venda conta pela data do pedido.
bool avisoHistoricoAte(int ano, int mes) =>
    ano < 2026 || (ano == 2026 && mes <= 11);

/// Uma linha do resumo: rótulo, valor e, quando há, a variação do mês.
typedef LinhaResumo = ({String rotulo, String valor, String? variacao});

/// Relatório pronto para o PDF. Cada tabela é uma lista de linhas de células.
class RelatorioMes {
  const RelatorioMes({
    required this.titulo,
    required this.geradoEm,
    required this.resumo,
    required this.porVendedor,
    required this.porProduto,
    required this.porCategoria,
    required this.saidas,
    required this.entregues,
    this.aReceber,
    this.aviso,
    required this.dados,
  });

  /// Os números por trás dos textos: gráficos do PDF e planilha.
  final DadosFinanceiro dados;

  final String titulo;

  /// "Gerado em dd/MM/aaaa HH:mm".
  final String geradoEm;
  final List<LinhaResumo> resumo;

  /// [vendedor, pedidos, valor].
  final List<List<String>> porVendedor;

  /// [produto, quantidade, valor].
  final List<List<String>> porProduto;

  /// [categoria, lançamentos, valor].
  final List<List<String>> porCategoria;

  /// [data, categoria, descrição, valor], em ordem de data.
  final List<List<String>> saidas;

  /// [data, número, cliente, valor], em ordem de data.
  final List<List<String>> entregues;

  /// "N pedidos · R$ x"; nulo fora do mês atual.
  final String? aReceber;

  /// Nota do período antigo; nulo depois de novembro de 2026.
  final String? aviso;
}

String _dois(int n) => n.toString().padLeft(2, '0');

String _data(DateTime d) => '${_dois(d.day)}/${_dois(d.month)}/${d.year}';

String _plural(int n, String singular, String plural) =>
    '$n ${n == 1 ? singular : plural}';

List<List<String>> _linhas(List<LinhaValor> l) => [
      for (final x in l) [x.rotulo, '${x.quantidade}', fmtCentavos(x.centavos)],
    ];

String _cliente(Pedido p) {
  for (final s in [p.clienteNomeFantasia, p.clienteNome]) {
    final t = (s ?? '').trim();
    if (t.isNotEmpty) return t;
  }
  return _semDado;
}

/// Texto da tela, mas sem as setas (▲/▼): a NotoSans não as tem e elas sairiam
/// como caixas no PDF.
String? _variacao(Variacao? v) {
  if (v == null) return null;
  final t = textoVariacao(v);
  if (t.startsWith('▲ ')) return '+${t.substring(2)}';
  if (t.startsWith('▼ ')) return '-${t.substring(2)}';
  return t;
}

RelatorioMes montarRelatorio({
  required int ano,
  required int mes,
  required DateTime geradoEm,
  required bool mesAtual,
  required ResumoMes resumo,
  ComparacaoMes? comparacao,
  required List<Saida> saidas,
  required Map<int, String> nomesCategorias,
  required List<Pedido> entregues,
  List<MesSerie> serie = const [],
  List<LinhaValor> clientes = const [],
}) {
  final margem = pctDe(resumo.resultadoCentavos, resumo.vendasCentavos);

  final saidasOrd = [...saidas]..sort((a, b) => a.data.compareTo(b.data));
  // Sem data (não deveria ocorrer) vai para o fim.
  final entreguesOrd = [...entregues]..sort((a, b) {
      final x = a.finalizadoEm, y = b.finalizadoEm;
      if (x == null || y == null) {
        return x == null && y == null ? 0 : (x == null ? 1 : -1);
      }
      return x.compareTo(y);
    });

  return RelatorioMes(
    titulo:
        'MilkDim · Relatório de ${nomesMeses[mes - 1].toLowerCase()} de $ano',
    geradoEm: 'Gerado em ${_data(geradoEm)} '
        '${_dois(geradoEm.hour)}:${_dois(geradoEm.minute)}',
    resumo: [
      (
        rotulo: 'Vendas',
        valor: fmtCentavos(resumo.vendasCentavos),
        variacao: _variacao(comparacao?.vendas),
      ),
      (
        rotulo: 'Pedidos entregues',
        valor: '${resumo.pedidos}',
        variacao: null,
      ),
      (
        rotulo: 'Gastos',
        valor: fmtCentavos(resumo.saidasCentavos),
        variacao: _variacao(comparacao?.saidas),
      ),
      (
        rotulo: 'Resultado',
        valor: fmtCentavos(resumo.resultadoCentavos),
        variacao: _variacao(comparacao?.resultado),
      ),
      (
        rotulo: 'Margem',
        valor: margem == null ? _semDado : '$margem%',
        variacao: null,
      ),
    ],
    porVendedor: _linhas(resumo.porVendedor),
    porProduto: _linhas(resumo.porProduto),
    porCategoria: _linhas(resumo.porCategoria),
    saidas: [
      for (final s in saidasOrd)
        [
          _data(s.data),
          nomesCategorias[s.categoriaId] ?? 'Sem categoria',
          s.descricao.trim().isEmpty ? _semDado : s.descricao.trim(),
          fmtCentavos(s.valorCentavos),
        ],
    ],
    entregues: [
      for (final p in entreguesOrd)
        [
          p.finalizadoEm == null
              ? _semDado
              : _data(p.finalizadoEm!.toLocal()),
          (p.numero ?? '').trim().isEmpty ? '${p.id}' : p.numero!.trim(),
          _cliente(p),
          fmtCentavos(centavos(p.total)),
        ],
    ],
    aReceber: mesAtual
        ? '${_plural(resumo.aReceberPedidos, 'pedido', 'pedidos')} · '
            '${fmtCentavos(resumo.aReceberCentavos)}'
        : null,
    aviso: avisoHistoricoAte(ano, mes) ? textoAvisoHistorico : null,
    dados: DadosFinanceiro(
      ano: ano,
      mes: mes,
      geradoEm: geradoEm,
      mesAtual: mesAtual,
      resumo: resumo,
      comparacao: comparacao,
      serie: serie,
      clientes: clientes,
      saidas: saidasOrd,
      nomesCategorias: nomesCategorias,
      entregues: entreguesOrd,
    ),
  );
}

/// Com o que a variação dos cartões compara.
String notaVariacao(DadosFinanceiro d) {
  final anterior = nomesMeses[(d.mes + 10) % 12].toLowerCase();
  return d.mesAtual
      ? 'A variação compara com os mesmos dias de $anterior.'
      : 'A variação compara com $anterior.';
}

String nomeArquivoRelatorio(int ano, int mes, {String extensao = 'pdf'}) =>
    'Financeiro_MilkDim_$ano-${_dois(mes)}.$extensao';

/// O menor número "redondo" (1, 2, 2,5 ou 5 × 10ⁿ) que é pelo menos [v].
double tetoRedondo(double v) {
  if (v <= 0) return 1;
  final base = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
  for (final m in const [1, 2, 2.5, 5, 10]) {
    if (m * base >= v * 0.999999) return m * base;
  }
  return 10 * base;
}

/// Valor curto para o eixo do gráfico: 850, 1,5 mil, 12 mil.
String reaisCurto(double reais) {
  if (reais < 1000) return reais.round().toString();
  final mil = reais / 1000;
  final t = mil == mil.roundToDouble()
      ? mil.round().toString()
      : mil.toStringAsFixed(1).replaceAll('.', ',');
  return '$t mil';
}

/// PDF A4 do relatório, com a marca: faixa amarela com o logo, cartões do
/// resumo, gráfico dos 12 meses, rankings em barras e as listas do mês.
Future<Uint8List> pdfDoRelatorio(RelatorioMes r) async {
  final d = r.dados;
  final negrito =
      await carregarFonte('NotoSans-Bold.ttf', pw.Font.helveticaBold());
  final normal =
      await carregarFonte('NotoSans-Regular.ttf', pw.Font.helvetica());
  final logo = await logoDaMarca();
  final doc = pw.Document(title: r.titulo, author: 'MilkDim');

  PdfColor cor(int rgb) => PdfColor.fromInt(0xFF000000 | rgb);
  final texto = cor(CorMarca.texto);
  final suave = cor(CorMarca.textoSuave);
  final escuro = cor(CorMarca.laranjaEscuro);
  final borda = cor(CorMarca.borda);

  pw.Widget t(String s,
          {double tam = 9,
          bool b = false,
          PdfColor? c,
          pw.TextAlign? al,
          int? linhas}) =>
      pw.Text(s,
          textAlign: al,
          maxLines: linhas,
          overflow: linhas == null ? null : pw.TextOverflow.clip,
          style: pw.TextStyle(
              font: b ? negrito : normal, fontSize: tam, color: c ?? texto));
  // Uma linha só: encolhe em vez de cortar.
  pw.Widget umaLinha(String s,
          {double tam = 9,
          bool b = false,
          PdfColor? c,
          pw.Alignment al = pw.Alignment.centerLeft}) =>
      pw.FittedBox(
          fit: pw.BoxFit.scaleDown,
          alignment: al,
          child: t(s.isEmpty ? ' ' : s, tam: tam, b: b, c: c));

  const margem = 34.0;
  const faixa1 = 92.0; // altura da faixa na capa e nas outras páginas
  const faixa2 = 30.0;
  final mesAno = '${nomesMeses[d.mes - 1]} de ${d.ano}';

  // ---- peças ----

  pw.Widget setinha(int sentidoSeta, PdfColor c) => pw.CustomPaint(
        size: const PdfPoint(6, 5),
        painter: (canvas, size) {
          canvas.setFillColor(c);
          if (sentidoSeta > 0) {
            canvas
              ..moveTo(0, 0)
              ..lineTo(6, 0)
              ..lineTo(3, 5);
          } else {
            canvas
              ..moveTo(0, 5)
              ..lineTo(6, 5)
              ..lineTo(3, 0);
          }
          canvas
            ..closePath()
            ..fillPath();
        },
      );

  pw.Widget variacao(Variacao? v) {
    if (v == null) return pw.SizedBox(height: 11);
    final c = v.sentido == 0
        ? suave
        : cor(v.sentido > 0 ? CorMarca.verde : CorMarca.vermelho);
    final pct = v.pct;
    return pw.SizedBox(
      height: 11,
      child: pw.Row(children: [
        if (pct != null && pct != 0) ...[
          setinha(pct, c),
          pw.SizedBox(width: 3),
        ],
        t(v.texto ?? '${(pct ?? 0).abs()}%', tam: 8, b: true, c: c),
      ]),
    );
  }

  pw.Widget cartao(CartaoResumo x, {required bool principal}) => pw.Expanded(
        child: pw.Container(
          height: principal ? 62 : 44,
          padding: const pw.EdgeInsets.fromLTRB(10, 7, 8, 6),
          decoration: pw.BoxDecoration(
            color: cor(principal ? CorMarca.amareloClaro : CorMarca.branco),
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
            border: pw.Border.all(
                color: principal ? cor(CorMarca.amarelo) : borda, width: 0.8),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              t(x.rotulo, tam: 8, c: suave),
              pw.SizedBox(height: 2),
              pw.SizedBox(
                height: principal ? 20 : 16,
                child: umaLinha(x.valor,
                    tam: principal ? 14.5 : 11,
                    b: true,
                    c: x.rotulo == 'Resultado' && d.resumo.resultadoCentavos < 0
                        ? cor(CorMarca.vermelho)
                        : texto),
              ),
              if (principal) variacao(x.variacao),
            ],
          ),
        ),
      );

  List<pw.Widget> cartoes() {
    final l = cartoesDoResumo(d);
    pw.Widget linha(Iterable<CartaoResumo> xs, {required bool principal}) =>
        pw.Row(children: [
          for (final (i, x) in xs.indexed) ...[
            if (i > 0) pw.SizedBox(width: 8),
            cartao(x, principal: principal),
          ],
        ]);
    return [
      linha(l.take(4), principal: true),
      pw.SizedBox(height: 8),
      linha(l.skip(4), principal: false),
    ];
  }

  pw.Widget tituloSecao(String nome, {String? direita}) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 18, bottom: 7),
        child: pw.Row(children: [
          pw.Container(
            width: 4,
            height: 14,
            decoration: pw.BoxDecoration(
              color: cor(CorMarca.laranja),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(2)),
            ),
          ),
          pw.SizedBox(width: 7),
          pw.Expanded(child: t(nome, tam: 12, b: true)),
          if (direita != null) t(direita, tam: 10, b: true, c: escuro),
        ]),
      );

  pw.Widget vazio() => t(_listaVazia, c: suave);

  // Título preso à primeira linha, para não sobrar sozinho no fim da página.
  List<pw.Widget> secao(String nome, List<pw.Widget> corpo,
          {String? direita}) =>
      [
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            tituloSecao(nome, direita: direita),
            corpo.isEmpty ? vazio() : corpo.first,
          ],
        ),
        ...corpo.skip(1),
      ];

  pw.Widget legenda(String nome, int c) => pw.Row(children: [
        pw.Container(
          width: 8,
          height: 8,
          decoration: pw.BoxDecoration(
            color: cor(c),
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(2)),
          ),
        ),
        pw.SizedBox(width: 4),
        t(nome, tam: 8, c: suave),
      ]);

  pw.Widget grafico() {
    const altura = 110.0;
    var maior = 0;
    for (final m in d.serie) {
      maior = math.max(maior, math.max(m.vendasCentavos, m.saidasCentavos));
    }
    final teto = tetoRedondo(maior / 100);
    double h(int cent) => cent <= 0 ? 0 : math.max(1.5, altura * cent / 100 / teto);
    pw.Widget barra(int cent, int c) => pw.Container(
          width: 12,
          height: h(cent),
          decoration: pw.BoxDecoration(
            color: cor(c),
            borderRadius: const pw.BorderRadius.vertical(
                top: pw.Radius.circular(2)),
          ),
        );
    return pw.Container(
      padding: const pw.EdgeInsets.fromLTRB(10, 10, 10, 8),
      decoration: pw.BoxDecoration(
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
        border: pw.Border.all(color: borda, width: 0.8),
      ),
      child: pw.Column(children: [
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.end, children: [
          legenda('Vendas', CorMarca.laranja),
          pw.SizedBox(width: 12),
          legenda('Gastos', CorMarca.cinzaBarra),
        ]),
        pw.SizedBox(height: 6),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.SizedBox(
            width: 38,
            height: altura + 8,
            child: pw.Stack(children: [
              for (var i = 0; i <= 4; i++)
                pw.Positioned(
                  right: 5,
                  top: altura * (4 - i) / 4 - 1,
                  child: t(reaisCurto(teto * i / 4), tam: 6.5, c: suave),
                ),
            ]),
          ),
          pw.Expanded(
            child: pw.Column(children: [
              pw.SizedBox(
                height: altura + 4,
                child: pw.Stack(children: [
                  for (var i = 0; i <= 4; i++)
                    pw.Positioned(
                      left: 0,
                      right: 0,
                      top: 4 + altura * (4 - i) / 4,
                      child: pw.Container(height: 0.5, color: borda),
                    ),
                  pw.Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    top: 0,
                    child: pw.Row(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        for (final m in d.serie)
                          pw.Expanded(
                            child: pw.Row(
                              mainAxisAlignment: pw.MainAxisAlignment.center,
                              crossAxisAlignment: pw.CrossAxisAlignment.end,
                              children: [
                                barra(m.vendasCentavos, CorMarca.laranja),
                                pw.SizedBox(width: 2),
                                barra(m.saidasCentavos, CorMarca.cinzaBarra),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ]),
              ),
              pw.SizedBox(height: 3),
              pw.Row(children: [
                for (final m in d.serie)
                  pw.Expanded(
                    child: t(
                        '${mesesAbrev[m.mes - 1]}/${_dois(m.ano % 100)}',
                        tam: 7,
                        c: suave,
                        al: pw.TextAlign.center),
                  ),
              ]),
            ]),
          ),
        ]),
      ]),
    );
  }

  // Ranking: nome, valor e uma barra proporcional ao maior.
  List<pw.Widget> barras(List<LinhaValor> l, int total, int corBarra,
      String Function(int) quantidade) {
    final maior = l.fold<int>(0, (m, x) => math.max(m, x.centavos));
    return [
      for (final x in l)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 6),
          child: pw.Column(children: [
            pw.Row(children: [
              pw.Expanded(child: t(x.rotulo.trim(), linhas: 1)),
              pw.SizedBox(width: 8),
              t(
                  '${quantidade(x.quantidade)}'
                  '${pctDe(x.centavos, total) == null ? '' : ' · ${pctDe(x.centavos, total)}%'}',
                  tam: 8,
                  c: suave),
              pw.SizedBox(
                width: 68,
                child: t(fmtCentavos(x.centavos),
                    b: true, al: pw.TextAlign.right),
              ),
            ]),
            pw.SizedBox(height: 2.5),
            pw.LayoutBuilder(
              builder: (c, limites) => pw.Stack(children: [
                pw.Container(
                  height: 4.5,
                  width: limites!.maxWidth,
                  decoration: pw.BoxDecoration(
                    color: cor(CorMarca.amareloClaro),
                    borderRadius:
                        const pw.BorderRadius.all(pw.Radius.circular(2)),
                  ),
                ),
                pw.Container(
                  height: 4.5,
                  width: maior <= 0
                      ? 0
                      : limites.maxWidth * math.max(0, x.centavos) / maior,
                  decoration: pw.BoxDecoration(
                    color: cor(corBarra),
                    borderRadius:
                        const pw.BorderRadius.all(pw.Radius.circular(2)),
                  ),
                ),
              ]),
            ),
          ]),
        ),
    ];
  }

  // Tabela zebrada; [total] vira a última linha. As últimas [direita] colunas
  // são de valores. [larguras]: fixa (pt) ou nula para ocupar o resto.
  pw.Widget tabela(List<String> cab, List<List<String>> linhas,
      {int direita = 1,
      required List<double?> larguras,
      List<String>? total}) {
    final n = cab.length;
    final al = {
      for (var i = 0; i < n; i++)
        i: i >= n - direita
            ? pw.Alignment.centerRight
            : pw.Alignment.centerLeft,
    };
    final corpo = [...linhas, if (total != null) total];
    return pw.TableHelper.fromTextArray(
      headers: cab,
      data: corpo,
      headerStyle: pw.TextStyle(font: negrito, fontSize: 8.5, color: escuro),
      headerDecoration: pw.BoxDecoration(color: cor(CorMarca.amarelo)),
      border: null,
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3.5),
      cellAlignments: al,
      headerAlignments: al,
      cellStyle: pw.TextStyle(font: normal, fontSize: 8.5, color: texto),
      textStyleBuilder: (col, dado, linha) =>
          total != null && linha == corpo.length
              ? pw.TextStyle(font: negrito, fontSize: 8.5, color: texto)
              : null,
      cellDecoration: (col, dado, linha) {
        final ehTotal = total != null && linha == corpo.length;
        return pw.BoxDecoration(
          color: cor(ehTotal
              ? CorMarca.amareloClaro
              : linha.isEven
                  ? CorMarca.creme
                  : CorMarca.branco),
          border: pw.Border(bottom: pw.BorderSide(color: borda, width: 0.5)),
        );
      },
      columnWidths: {
        for (var i = 0; i < n; i++)
          i: larguras[i] == null
              ? const pw.FlexColumnWidth()
              : pw.FixedColumnWidth(larguras[i]!),
      },
    );
  }

  String pedidosTxt(int n) => _plural(n, 'pedido', 'pedidos');
  final totalVendas = fmtCentavos(d.resumo.vendasCentavos);
  final totalGastos = fmtCentavos(d.resumo.saidasCentavos);
  final vendedores = barras(d.resumo.porVendedor, d.resumo.vendasCentavos,
      CorMarca.laranja, pedidosTxt);
  final clientes = barras(
      d.clientes, d.resumo.vendasCentavos, CorMarca.laranja, pedidosTxt);

  doc.addPage(pw.MultiPage(
    pageTheme: pw.PageTheme(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(margem, 0, margem, 22),
      buildBackground: (c) => pw.FullPage(
        ignoreMargins: true,
        child: pw.Column(children: [
          pw.Container(
            height: c.pageNumber == 1 ? faixa1 : faixa2,
            color: cor(CorMarca.amarelo),
          ),
          pw.Container(height: 3, color: cor(CorMarca.laranja)),
        ]),
      ),
    ),
    header: (c) => c.pageNumber == 1
        ? pw.Container(
            height: faixa1 + 3,
            margin: const pw.EdgeInsets.only(bottom: 14),
            child: pw.Row(children: [
              if (logo != null)
                pw.Image(pw.MemoryImage(logo), height: 58)
              else
                t('MilkDim', tam: 26, b: true, c: escuro),
              pw.SizedBox(width: 22),
              pw.Expanded(
                child: pw.Column(
                  mainAxisAlignment: pw.MainAxisAlignment.center,
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    t('Relatório financeiro', tam: 20, b: true),
                    t(mesAno, tam: 13, c: escuro),
                  ],
                ),
              ),
              t(r.geradoEm, tam: 8, c: escuro),
            ]),
          )
        : pw.Container(
            height: faixa2 + 3,
            margin: const pw.EdgeInsets.only(bottom: 14),
            padding: const pw.EdgeInsets.only(bottom: 3),
            child: pw.Row(children: [
              if (logo != null) ...[
                pw.Image(pw.MemoryImage(logo), height: 21),
                pw.SizedBox(width: 10),
              ],
              pw.Expanded(
                  child: t('Relatório financeiro', tam: 10, b: true)),
              t(mesAno, tam: 10, c: escuro),
            ]),
          ),
    footer: (c) => pw.Container(
      margin: const pw.EdgeInsets.only(top: 8),
      padding: const pw.EdgeInsets.only(top: 5),
      decoration: pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: borda, width: 0.8))),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          t('MilkDim · $mesAno', tam: 7.5, c: suave),
          t('Página ${c.pageNumber} de ${c.pagesCount}', tam: 7.5, c: suave),
        ],
      ),
    ),
    build: (c) => [
      ...cartoes(),
      pw.SizedBox(height: 5),
      t([if (d.comparacao != null) notaVariacao(d), if (r.aviso != null) r.aviso!].join(' '),
          tam: 7.5, c: suave),
      if (d.serie.any((m) => m.temDado))
        ...secao('Vendas e gastos nos últimos 12 meses', [grafico()]),
      ...secao(
          'Vendas por produto',
          barras(d.resumo.porProduto, d.resumo.vendasCentavos,
              CorMarca.laranja, (n) => '$n un.'),
          direita: totalVendas),
      // Lado a lado quando cabem; uma linha não quebra entre páginas.
      if (vendedores.isNotEmpty &&
          clientes.isNotEmpty &&
          vendedores.length <= 10 &&
          clientes.length <= 10)
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(
            child: pw.Column(children: [
              tituloSecao('Vendas por vendedor'),
              ...vendedores,
            ]),
          ),
          pw.SizedBox(width: 22),
          pw.Expanded(
            child: pw.Column(children: [
              tituloSecao('Melhores clientes'),
              ...clientes,
            ]),
          ),
        ])
      else ...[
        ...secao('Vendas por vendedor', vendedores),
        if (clientes.isNotEmpty) ...secao('Melhores clientes', clientes),
      ],
      ...secao(
          'Gastos por categoria',
          barras(d.resumo.porCategoria, d.resumo.saidasCentavos,
              CorMarca.cinzaBarra, (n) => _plural(n, 'lançamento', 'lançamentos')),
          direita: totalGastos),
      pw.NewPage(freeSpace: 90),
      tituloSecao('Gastos do mês'),
      if (r.saidas.isEmpty)
        vazio()
      else
        tabela(const ['Data', 'Categoria', 'Descrição', 'Valor'], r.saidas,
            larguras: const [62, 115, null, 82],
            total: ['Total', '', '', totalGastos]),
      pw.NewPage(freeSpace: 90),
      tituloSecao('Pedidos entregues'),
      if (r.entregues.isEmpty)
        vazio()
      else
        tabela(const ['Data', 'Pedido', 'Cliente', 'Valor'], r.entregues,
            larguras: const [62, 52, null, 82],
            total: ['Total', '', pedidosTxt(d.resumo.pedidos), totalVendas]),
      if (r.aReceber != null) ...[
        tituloSecao('A receber', direita: r.aReceber),
        t('Pedidos prontos que ainda não foram entregues.', c: suave),
      ],
      if (d.serie.any((m) => m.temDado)) ...[
        pw.NewPage(freeSpace: 90),
      tituloSecao('Mês a mês'),
        tabela(
          const ['Mês', 'Pedidos', 'Vendas', 'Gastos', 'Resultado', 'Margem'],
          [
            for (final m in d.serie)
              [
                '${nomesMeses[m.mes - 1]} ${m.ano}',
                '${m.pedidos}',
                fmtCentavos(m.vendasCentavos),
                fmtCentavos(m.saidasCentavos),
                fmtCentavos(m.resultadoCentavos),
                m.margemPct == null ? _semDado : '${m.margemPct}%',
              ],
          ],
          direita: 5,
          larguras: const [null, 52, 84, 84, 84, 56],
          total: () {
            final v = d.serie.fold<int>(0, (s, m) => s + m.vendasCentavos);
            final g = d.serie.fold<int>(0, (s, m) => s + m.saidasCentavos);
            final p = pctDe(v - g, v);
            return [
              'Total',
              '${d.serie.fold<int>(0, (s, m) => s + m.pedidos)}',
              fmtCentavos(v),
              fmtCentavos(g),
              fmtCentavos(v - g),
              p == null ? _semDado : '$p%',
            ];
          }(),
        ),
      ],
    ],
  ));
  return doc.save();
}
