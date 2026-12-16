// lib/financeiro/xlsx.dart
//
// Escritor pequeno de planilhas .xlsx (Office Open XML): células com estilo,
// fórmulas, mesclas, imagem e gráficos de barras nativos. Só o que o
// Financeiro usa; não lê arquivos.
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Alinhamento horizontal da célula.
enum Alinhar { esquerda, centro, direita }

/// Aparência de uma célula. Cores em RRGGBB.
class Estilo {
  const Estilo({
    this.negrito = false,
    this.tamanho = 11,
    this.cor = 0x1F1B16,
    this.fundo,
    this.alinhar,
    this.formato,
    this.bordaBaixo,
    this.contorno,
    this.quebrar = false,
    this.encolher = false,
    this.recuo = 0,
  });

  final bool negrito;
  final double tamanho;
  final int cor;
  final int? fundo;
  final Alinhar? alinhar;

  /// Formato numérico do Excel, como `dd/mm/yyyy`.
  final String? formato;
  final int? bordaBaixo;

  /// Borda nos quatro lados (tem prioridade sobre [bordaBaixo]).
  final int? contorno;
  final bool quebrar;

  /// Diminui a letra até o texto caber na célula.
  final bool encolher;
  final int recuo;

  Estilo com({
    bool? negrito,
    double? tamanho,
    int? cor,
    int? fundo,
    Alinhar? alinhar,
    String? formato,
    int? bordaBaixo,
    bool? encolher,
  }) =>
      Estilo(
        negrito: negrito ?? this.negrito,
        tamanho: tamanho ?? this.tamanho,
        cor: cor ?? this.cor,
        fundo: fundo ?? this.fundo,
        alinhar: alinhar ?? this.alinhar,
        formato: formato ?? this.formato,
        bordaBaixo: bordaBaixo ?? this.bordaBaixo,
        contorno: contorno,
        quebrar: quebrar,
        encolher: encolher ?? this.encolher,
        recuo: recuo,
      );
}

/// Fórmula (sem o "=") e o resultado já calculado, para quem abre sem
/// recalcular (celular, pré-visualização).
class Formula {
  const Formula(this.texto, this.resultado);
  final String texto;

  /// `num`, `String` ou null (célula vazia).
  final Object? resultado;
}

/// Série de um gráfico: nome, cor e o intervalo dos valores.
class SerieGrafico {
  const SerieGrafico(this.nome, this.cor, this.intervalo, this.valores);
  final String nome;
  final int cor;

  /// Como `'Mês a mês'!$C$6:$C$17`.
  final String intervalo;
  final List<num> valores;
}

class Grafico {
  const Grafico({
    required this.titulo,
    required this.categorias,
    required this.rotulos,
    required this.series,
    required this.coluna,
    required this.linha,
    required this.colunaFim,
    required this.linhaFim,
    this.deitado = false,
    this.formato = '#,##0',
  });

  final String titulo;

  /// Intervalo dos nomes e, em [rotulos], os textos.
  final String categorias;
  final List<String> rotulos;
  final List<SerieGrafico> series;

  /// Canto de cima à esquerda e de baixo à direita (células, a partir de 1).
  final int coluna, linha, colunaFim, linhaFim;

  /// Barras na horizontal (ranking) em vez de colunas.
  final bool deitado;
  final String formato;
}

/// "A", "B"… "AA" a partir de 1.
String letraColuna(int c) {
  var s = '';
  while (c > 0) {
    final r = (c - 1) % 26;
    s = String.fromCharCode(65 + r) + s;
    c = (c - 1) ~/ 26;
  }
  return s;
}

/// "B7".
String celula(int coluna, int linha) => '${letraColuna(coluna)}$linha';

/// Intervalo absoluto de uma coluna em outra aba: `'Aba'!$B$2:$B$9`.
String intervaloColuna(String aba, int coluna, int de, int ate) {
  final c = letraColuna(coluna);
  return "'${aba.replaceAll("'", "''")}'!\$$c\$$de:\$$c\$$ate";
}

class Aba {
  Aba(this.nome, {this.corGuia, this.paisagem = false});

  final String nome;
  final int? corGuia;
  final bool paisagem;

  final _celulas = <int, Map<int, (Object?, Estilo)>>{};
  final larguras = <int, double>{};
  final alturas = <int, double>{};
  final mesclas = <String>[];
  final graficos = <Grafico>[];

  /// Linhas que ficam paradas ao rolar e se repetem ao imprimir.
  int linhasFixas = 0;

  /// Linha do cabeçalho que se repete no alto de cada página impressa.
  int? linhaRepetida;

  /// Intervalo com filtro, como `B5:F20`.
  String? filtro;

  /// PNG no canto da planilha e o tamanho em pontos.
  ({Uint8List png, double largura, double altura, double x, double y})? imagem;

  /// Aceita `String`, `num`, `DateTime` (só a data), [Formula] ou null.
  void por(int coluna, int linha, Object? valor, Estilo e) =>
      (_celulas[linha] ??= {})[coluna] = (valor, e);

  /// Preenche o intervalo com o estilo, sem apagar valores já postos.
  void pintar(int c1, int l1, int c2, int l2, Estilo e) {
    for (var l = l1; l <= l2; l++) {
      for (var c = c1; c <= c2; c++) {
        final atual = _celulas[l]?[c];
        if (atual == null) por(c, l, null, e);
      }
    }
  }

  /// Mescla e escreve; as outras células do grupo ganham o mesmo estilo.
  void mesclar(int c1, int l1, int c2, int l2, Object? valor, Estilo e) {
    for (var l = l1; l <= l2; l++) {
      for (var c = c1; c <= c2; c++) {
        por(c, l, l == l1 && c == c1 ? valor : null, e);
      }
    }
    if (c1 != c2 || l1 != l2) mesclas.add('${celula(c1, l1)}:${celula(c2, l2)}');
  }
}

/// Texto para XML: escapa e tira os caracteres que o XML 1.0 não aceita.
String _x(String s) => s
    .replaceAll(RegExp('[\u0000-\u0008\u000B\u000C\u000E-\u001F￾￿]'), '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _rgb(int c) =>
    'FF${c.toRadixString(16).padLeft(6, '0').toUpperCase()}';

String _hex(int c) => c.toRadixString(16).padLeft(6, '0').toUpperCase();

const _cab = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';
const _nsMain = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const _nsRel =
    'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _nsPkg = 'http://schemas.openxmlformats.org/package/2006/relationships';
const _tipoRel =
    'http://schemas.openxmlformats.org/officeDocument/2006/relationships';

/// Junta estilos iguais e monta o styles.xml.
class _Estilos {
  final _fontes = <String>[
    '<font><sz val="11"/><color rgb="FF1F1B16"/><name val="Calibri"/><family val="2"/></font>'
  ];
  final _fundos = <String>[
    '<fill><patternFill patternType="none"/></fill>',
    '<fill><patternFill patternType="gray125"/></fill>',
  ];
  final _bordas = <String>[
    '<border><left/><right/><top/><bottom/><diagonal/></border>'
  ];
  final _formatos = <String>[];
  final _xfs = <String>[
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
  ];

  int _indice(List<String> l, String s) {
    final i = l.indexOf(s);
    if (i >= 0) return i;
    l.add(s);
    return l.length - 1;
  }

  int de(Estilo e) {
    final fonte = _indice(
        _fontes,
        '<font>${e.negrito ? '<b/>' : ''}<sz val="${e.tamanho}"/>'
        '<color rgb="${_rgb(e.cor)}"/><name val="Calibri"/><family val="2"/></font>');
    final fundo = e.fundo == null
        ? 0
        : _indice(
            _fundos,
            '<fill><patternFill patternType="solid"><fgColor rgb="${_rgb(e.fundo!)}"/>'
            '<bgColor indexed="64"/></patternFill></fill>');
    String lado(String n, int? c) => c == null
        ? '<$n/>'
        : '<$n style="thin"><color rgb="${_rgb(c)}"/></$n>';
    final borda = _indice(
        _bordas,
        '<border>${lado('left', e.contorno)}${lado('right', e.contorno)}'
        '${lado('top', e.contorno)}${lado('bottom', e.contorno ?? e.bordaBaixo)}'
        '<diagonal/></border>');
    final formato =
        e.formato == null ? 0 : 164 + _indice(_formatos, e.formato!);
    final h = switch (e.alinhar) {
      null => '',
      Alinhar.esquerda => ' horizontal="left"',
      Alinhar.centro => ' horizontal="center"',
      Alinhar.direita => ' horizontal="right"',
    };
    return _indice(
        _xfs,
        '<xf numFmtId="$formato" fontId="$fonte" fillId="$fundo" borderId="$borda" '
        'xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" '
        'applyBorder="1" applyAlignment="1"><alignment$h vertical="center"'
        '${e.quebrar ? ' wrapText="1"' : ''}'
        '${e.encolher ? ' shrinkToFit="1"' : ''}'
        '${e.recuo > 0 ? ' indent="${e.recuo}"' : ''}/></xf>');
  }

  String xml() {
    String bloco(String n, List<String> l) =>
        '<$n count="${l.length}">${l.join()}</$n>';
    return '$_cab<styleSheet xmlns="$_nsMain">'
        '${_formatos.isEmpty ? '' : '<numFmts count="${_formatos.length}">${[
            for (final (i, f) in _formatos.indexed)
              '<numFmt numFmtId="${164 + i}" formatCode="${_x(f)}"/>'
          ].join()}</numFmts>'}'
        '${bloco('fonts', _fontes)}${bloco('fills', _fundos)}${bloco('borders', _bordas)}'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '${bloco('cellXfs', _xfs)}'
        '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
        '</styleSheet>';
  }
}

/// Dias desde 30/12/1899, a contagem do Excel.
int _serial(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(1899, 12, 30)).inDays;

String _xmlCelula(int c, int l, Object? v, int estilo) {
  final r = celula(c, l);
  return switch (v) {
    null => '<c r="$r" s="$estilo"/>',
    num n => '<c r="$r" s="$estilo"><v>$n</v></c>',
    DateTime d => '<c r="$r" s="$estilo"><v>${_serial(d)}</v></c>',
    // Texto nunca vira fórmula, mesmo começando com "=".
    String s => '<c r="$r" s="$estilo" t="inlineStr"><is>'
        '<t xml:space="preserve">${_x(s)}</t></is></c>',
    Formula f => switch (f.resultado) {
        num n => '<c r="$r" s="$estilo"><f>${_x(f.texto)}</f><v>$n</v></c>',
        String s =>
          '<c r="$r" s="$estilo" t="str"><f>${_x(f.texto)}</f><v>${_x(s)}</v></c>',
        _ => '<c r="$r" s="$estilo"><f>${_x(f.texto)}</f></c>',
      },
    _ => throw ArgumentError('Valor não suportado: ${v.runtimeType}'),
  };
}

String _xmlAba(Aba a, _Estilos est, {required bool primeira}) {
  final b = StringBuffer(_cab)
    ..write('<worksheet xmlns="$_nsMain" xmlns:r="$_nsRel"><sheetPr>')
    ..write(a.corGuia == null ? '' : '<tabColor rgb="${_rgb(a.corGuia!)}"/>')
    ..write('<pageSetUpPr fitToPage="1"/></sheetPr>')
    ..write('<sheetViews><sheetView showGridLines="0"'
        '${primeira ? ' tabSelected="1"' : ''} workbookViewId="0">');
  if (a.linhasFixas > 0) {
    final t = 'A${a.linhasFixas + 1}';
    b.write('<pane ySplit="${a.linhasFixas}" topLeftCell="$t" '
        'activePane="bottomLeft" state="frozen"/>'
        '<selection pane="bottomLeft" activeCell="$t" sqref="$t"/>');
  }
  b.write('</sheetView></sheetViews><sheetFormatPr defaultRowHeight="18" customHeight="1"/>');
  if (a.larguras.isNotEmpty) {
    b.write('<cols>');
    for (final c in a.larguras.keys.toList()..sort()) {
      b.write('<col min="$c" max="$c" width="${a.larguras[c]}" customWidth="1"/>');
    }
    b.write('</cols>');
  }
  b.write('<sheetData>');
  final linhas = {...a._celulas.keys, ...a.alturas.keys}.toList()..sort();
  for (final l in linhas) {
    final h = a.alturas[l];
    b.write('<row r="$l"${h == null ? '' : ' ht="$h" customHeight="1"'}>');
    final cs = a._celulas[l] ?? const {};
    for (final c in cs.keys.toList()..sort()) {
      final (v, e) = cs[c]!;
      b.write(_xmlCelula(c, l, v, est.de(e)));
    }
    b.write('</row>');
  }
  b.write('</sheetData>');
  if (a.filtro != null) b.write('<autoFilter ref="${a.filtro}"/>');
  if (a.mesclas.isNotEmpty) {
    b.write('<mergeCells count="${a.mesclas.length}">'
        '${[for (final m in a.mesclas) '<mergeCell ref="$m"/>'].join()}</mergeCells>');
  }
  b
    ..write('<printOptions horizontalCentered="1"/>')
    ..write('<pageMargins left="0.4" right="0.4" top="0.4" bottom="0.55" header="0.2" footer="0.25"/>')
    ..write('<pageSetup paperSize="9" orientation="${a.paisagem ? 'landscape' : 'portrait'}" '
        'fitToWidth="1" fitToHeight="0"/>')
    ..write('<headerFooter><oddFooter>&amp;LMilkDim&amp;RPágina &amp;P de &amp;N</oddFooter></headerFooter>');
  if (a.imagem != null || a.graficos.isNotEmpty) b.write('<drawing r:id="rId1"/>');
  b.write('</worksheet>');
  return b.toString();
}

String _xmlGrafico(Grafico g) {
  String fonte(int tam, int cor, {bool negrito = false}) =>
      '<a:bodyPr/><a:lstStyle/><a:p><a:pPr><a:defRPr sz="$tam" b="${negrito ? 1 : 0}">'
      '<a:solidFill><a:srgbClr val="${_hex(cor)}"/></a:solidFill></a:defRPr></a:pPr>';
  String txPr(int tam) =>
      '<c:txPr>${fonte(tam, 0x6B645B)}<a:endParaRPr lang="pt-BR"/></a:p></c:txPr>';
  String linhaFina(int cor) =>
      '<c:spPr><a:ln w="6350"><a:solidFill><a:srgbClr val="${_hex(cor)}"/></a:solidFill></a:ln></c:spPr>';
  final series = StringBuffer();
  for (final (i, s) in g.series.indexed) {
    series
      ..write('<c:ser><c:idx val="$i"/><c:order val="$i"/><c:tx><c:v>${_x(s.nome)}</c:v></c:tx>')
      ..write('<c:spPr><a:solidFill><a:srgbClr val="${_hex(s.cor)}"/></a:solidFill></c:spPr>')
      ..write('<c:invertIfNegative val="0"/>');
    if (g.deitado) {
      series.write('<c:dLbls><c:numFmt formatCode="${_x(g.formato)}" sourceLinked="0"/>'
          '<c:spPr><a:noFill/><a:ln><a:noFill/></a:ln></c:spPr>${txPr(900)}'
          '<c:dLblPos val="outEnd"/><c:showLegendKey val="0"/><c:showVal val="1"/><c:showCatName val="0"/>'
          '<c:showSerName val="0"/><c:showPercent val="0"/><c:showBubbleSize val="0"/></c:dLbls>');
    }
    series
      ..write('<c:cat><c:strRef><c:f>${_x(g.categorias)}</c:f><c:strCache><c:ptCount val="${g.rotulos.length}"/>')
      ..writeAll([
        for (final (k, r) in g.rotulos.indexed)
          '<c:pt idx="$k"><c:v>${_x(r)}</c:v></c:pt>'
      ])
      ..write('</c:strCache></c:strRef></c:cat>')
      ..write('<c:val><c:numRef><c:f>${_x(s.intervalo)}</c:f><c:numCache><c:formatCode>General</c:formatCode>'
          '<c:ptCount val="${s.valores.length}"/>')
      ..writeAll([
        for (final (k, v) in s.valores.indexed)
          '<c:pt idx="$k"><c:v>$v</c:v></c:pt>'
      ])
      ..write('</c:numCache></c:numRef></c:val></c:ser>');
  }
  return '$_cab<c:chartSpace xmlns:c="http://schemas.openxmlformats.org/drawingml/2006/chart" '
      'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="$_nsRel">'
      '<c:roundedCorners val="1"/><c:chart><c:title><c:tx><c:rich>${fonte(1200, 0x1F1B16, negrito: true)}'
      '<a:r><a:rPr lang="pt-BR" sz="1200" b="1"><a:solidFill><a:srgbClr val="1F1B16"/></a:solidFill></a:rPr>'
      '<a:t>${_x(g.titulo)}</a:t></a:r></a:p></c:rich></c:tx><c:overlay val="0"/></c:title>'
      '<c:autoTitleDeleted val="0"/><c:plotArea><c:layout/><c:barChart>'
      '<c:barDir val="${g.deitado ? 'bar' : 'col'}"/><c:grouping val="clustered"/><c:varyColors val="0"/>'
      '$series<c:gapWidth val="${g.deitado ? 45 : 60}"/><c:axId val="111"/><c:axId val="222"/></c:barChart>'
      '<c:catAx><c:axId val="111"/><c:scaling><c:orientation val="${g.deitado ? 'maxMin' : 'minMax'}"/></c:scaling>'
      '<c:delete val="0"/><c:axPos val="${g.deitado ? 'l' : 'b'}"/><c:numFmt formatCode="General" sourceLinked="0"/>'
      '<c:majorTickMark val="none"/><c:minorTickMark val="none"/><c:tickLblPos val="low"/>'
      '${linhaFina(0xE7E2DA)}${txPr(900)}<c:crossAx val="222"/><c:crosses val="autoZero"/></c:catAx>'
      '<c:valAx><c:axId val="222"/><c:scaling><c:orientation val="minMax"/></c:scaling>'
      '<c:delete val="${g.deitado ? 1 : 0}"/><c:axPos val="${g.deitado ? 't' : 'l'}"/>'
      '${g.deitado ? '' : '<c:majorGridlines>${linhaFina(0xE7E2DA)}</c:majorGridlines>'}'
      '<c:numFmt formatCode="#,##0" sourceLinked="0"/><c:majorTickMark val="none"/><c:minorTickMark val="none"/>'
      '<c:tickLblPos val="nextTo"/><c:spPr><a:ln><a:noFill/></a:ln></c:spPr>${txPr(900)}'
      '<c:crossAx val="111"/><c:crosses val="autoZero"/></c:valAx></c:plotArea>'
      '${g.series.length > 1 ? '<c:legend><c:legendPos val="t"/><c:overlay val="0"/>${txPr(900)}</c:legend>' : ''}'
      '<c:plotVisOnly val="1"/><c:dispBlanksAs val="gap"/></c:chart>'
      '<c:spPr><a:solidFill><a:srgbClr val="FFFFFF"/></a:solidFill>'
      '<a:ln w="9525"><a:solidFill><a:srgbClr val="E7E2DA"/></a:solidFill></a:ln></c:spPr></c:chartSpace>';
}

int _emu(double pontos) => (pontos * 12700).round();

String _xmlDesenho(Aba a) {
  final b = StringBuffer(_cab)
    ..write('<xdr:wsDr xmlns:xdr="http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing" '
        'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="$_nsRel">');
  var id = 1;
  final im = a.imagem;
  if (im != null) {
    b.write('<xdr:absoluteAnchor><xdr:pos x="${_emu(im.x)}" y="${_emu(im.y)}"/>'
        '<xdr:ext cx="${_emu(im.largura)}" cy="${_emu(im.altura)}"/>'
        '<xdr:pic><xdr:nvPicPr><xdr:cNvPr id="${++id}" name="Logo" descr="Logo da MilkDim"/>'
        '<xdr:cNvPicPr><a:picLocks noChangeAspect="1"/></xdr:cNvPicPr></xdr:nvPicPr>'
        '<xdr:blipFill><a:blip r:embed="rIdLogo"/><a:stretch><a:fillRect/></a:stretch></xdr:blipFill>'
        '<xdr:spPr><a:xfrm><a:off x="${_emu(im.x)}" y="${_emu(im.y)}"/>'
        '<a:ext cx="${_emu(im.largura)}" cy="${_emu(im.altura)}"/></a:xfrm>'
        '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></xdr:spPr></xdr:pic><xdr:clientData/></xdr:absoluteAnchor>');
  }
  String ponto(String n, int c, int l) =>
      '<xdr:$n><xdr:col>${c - 1}</xdr:col><xdr:colOff>0</xdr:colOff>'
      '<xdr:row>${l - 1}</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:$n>';
  for (final (i, g) in a.graficos.indexed) {
    b.write('<xdr:twoCellAnchor>${ponto('from', g.coluna, g.linha)}'
        // O ponto final é exclusivo: a célula seguinte à última.
        '${ponto('to', g.colunaFim + 1, g.linhaFim + 1)}'
        '<xdr:graphicFrame macro=""><xdr:nvGraphicFramePr>'
        '<xdr:cNvPr id="${++id}" name="Gráfico ${i + 1}" descr="${_x(g.titulo)}"/><xdr:cNvGraphicFramePr/>'
        '</xdr:nvGraphicFramePr><xdr:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/></xdr:xfrm>'
        '<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/chart">'
        '<c:chart xmlns:c="http://schemas.openxmlformats.org/drawingml/2006/chart" r:id="rIdG${i + 1}"/>'
        '</a:graphicData></a:graphic></xdr:graphicFrame><xdr:clientData/></xdr:twoCellAnchor>');
  }
  b.write('</xdr:wsDr>');
  return b.toString();
}

/// Monta o arquivo .xlsx.
Uint8List gerarXlsx(List<Aba> abas, {String titulo = '', String autor = ''}) {
  final zip = Archive();
  void texto(String nome, String s) {
    final b = utf8.encode(s);
    zip.addFile(ArchiveFile(nome, b.length, b));
  }

  final est = _Estilos();
  final tipos = StringBuffer();
  var nGraf = 0, nDes = 0;
  final imagens = <Uint8List>[];

  for (final (i, a) in abas.indexed) {
    texto('xl/worksheets/sheet${i + 1}.xml',
        _xmlAba(a, est, primeira: i == 0));
    tipos.write('<Override PartName="/xl/worksheets/sheet${i + 1}.xml" '
        'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>');
    if (a.imagem == null && a.graficos.isEmpty) continue;
    nDes++;
    texto('xl/worksheets/_rels/sheet${i + 1}.xml.rels',
        '$_cab<Relationships xmlns="$_nsPkg"><Relationship Id="rId1" Type="$_tipoRel/drawing" Target="../drawings/drawing$nDes.xml"/></Relationships>');
    texto('xl/drawings/drawing$nDes.xml', _xmlDesenho(a));
    tipos.write('<Override PartName="/xl/drawings/drawing$nDes.xml" '
        'ContentType="application/vnd.openxmlformats-officedocument.drawing+xml"/>');
    final rels = StringBuffer();
    if (a.imagem != null) {
      var k = imagens.indexWhere((x) => identical(x, a.imagem!.png));
      if (k < 0) {
        imagens.add(a.imagem!.png);
        k = imagens.length - 1;
        zip.addFile(ArchiveFile('xl/media/image${k + 1}.png',
            a.imagem!.png.length, a.imagem!.png));
      }
      rels.write('<Relationship Id="rIdLogo" Type="$_tipoRel/image" Target="../media/image${k + 1}.png"/>');
    }
    for (final (j, g) in a.graficos.indexed) {
      nGraf++;
      texto('xl/charts/chart$nGraf.xml', _xmlGrafico(g));
      tipos.write('<Override PartName="/xl/charts/chart$nGraf.xml" '
          'ContentType="application/vnd.openxmlformats-officedocument.drawingml.chart+xml"/>');
      rels.write('<Relationship Id="rIdG${j + 1}" Type="$_tipoRel/chart" Target="../charts/chart$nGraf.xml"/>');
    }
    texto('xl/drawings/_rels/drawing$nDes.xml.rels',
        '$_cab<Relationships xmlns="$_nsPkg">$rels</Relationships>');
  }

  texto('xl/styles.xml', est.xml());
  String aspas(String n) => "'${n.replaceAll("'", "''")}'";
  final nomes = [
    for (final (i, a) in abas.indexed) ...[
      if (a.filtro != null)
        '<definedName name="_xlnm._FilterDatabase" localSheetId="$i" hidden="1">'
            '${_x(aspas(a.nome))}!${a.filtro!.replaceAllMapped(RegExp(r'([A-Z]+)(\d+)'), (m) => '\$${m[1]}\$${m[2]}')}</definedName>',
      if (a.linhaRepetida != null)
        '<definedName name="_xlnm.Print_Titles" localSheetId="$i">'
            '${_x(aspas(a.nome))}!\$${a.linhaRepetida}:\$${a.linhaRepetida}</definedName>',
    ]
  ];
  texto(
      'xl/workbook.xml',
      '$_cab<workbook xmlns="$_nsMain" xmlns:r="$_nsRel"><bookViews><workbookView xWindow="0" yWindow="0" windowWidth="24000" windowHeight="12000"/></bookViews><sheets>'
          '${[
        for (final (i, a) in abas.indexed)
          '<sheet name="${_x(a.nome)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'
      ].join()}</sheets>'
          '${nomes.isEmpty ? '' : '<definedNames>${nomes.join()}</definedNames>'}'
          '<calcPr calcId="191029" fullCalcOnLoad="1"/></workbook>');
  texto(
      'xl/_rels/workbook.xml.rels',
      '$_cab<Relationships xmlns="$_nsPkg">'
          '${[
        for (var i = 1; i <= abas.length; i++)
          '<Relationship Id="rId$i" Type="$_tipoRel/worksheet" Target="worksheets/sheet$i.xml"/>'
      ].join()}'
          '<Relationship Id="rIdEstilos" Type="$_tipoRel/styles" Target="styles.xml"/></Relationships>');
  texto(
      'docProps/core.xml',
      '$_cab<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
          'xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>${_x(titulo)}</dc:title>'
          '<dc:creator>${_x(autor)}</dc:creator></cp:coreProperties>');
  texto('_rels/.rels',
      '$_cab<Relationships xmlns="$_nsPkg"><Relationship Id="rId1" Type="$_tipoRel/officeDocument" Target="xl/workbook.xml"/>'
      '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/></Relationships>');
  texto(
      '[Content_Types].xml',
      '$_cab<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/><Default Extension="png" ContentType="image/png"/>'
          '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
          '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
          '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>$tipos</Types>');

  return Uint8List.fromList(ZipEncoder().encode(zip));
}
