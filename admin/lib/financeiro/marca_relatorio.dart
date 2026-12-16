// lib/financeiro/marca_relatorio.dart
//
// O que o PDF e a planilha do Financeiro têm em comum: cores da marca, logo,
// os dados do mês e os cartões do resumo. Os dois arquivos saem daqui, para
// mostrarem os mesmos números com a mesma cara.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as img;

import '../models/pedido.dart';
import 'modelos_financeiro.dart';
import 'painel_financeiro.dart';
import 'resumo_financeiro.dart';

/// Cores em RRGGBB. As do app vêm de `MdColors`; o amarelo é o fundo do logo.
abstract final class CorMarca {
  static const amarelo = 0xFFDE59;
  static const amareloClaro = 0xFFF4D1;
  static const creme = 0xFFFBF1;
  static const laranja = 0xE38A1D;
  static const laranjaEscuro = 0xA85C0C;
  static const cinzaBarra = 0xA8A29A;
  static const texto = 0x1F1B16;
  static const textoSuave = 0x6B645B;
  static const borda = 0xE7E2DA;
  static const verde = 0x1E8E4E;
  static const vermelho = 0xC9372C;
  static const branco = 0xFFFFFF;
}

/// Tudo o que os relatórios do mês mostram, como a tela já calculou.
class DadosFinanceiro {
  const DadosFinanceiro({
    required this.ano,
    required this.mes,
    required this.geradoEm,
    required this.mesAtual,
    required this.resumo,
    this.comparacao,
    this.serie = const [],
    this.clientes = const [],
    required this.saidas,
    required this.nomesCategorias,
    required this.entregues,
  });

  final int ano;
  final int mes;
  final DateTime geradoEm;
  final bool mesAtual;
  final ResumoMes resumo;
  final ComparacaoMes? comparacao;

  /// Os 12 meses que terminam neste.
  final List<MesSerie> serie;

  /// Melhores clientes do mês.
  final List<LinhaValor> clientes;

  /// Em ordem de data.
  final List<Saida> saidas;
  final Map<int, String> nomesCategorias;

  /// Em ordem de entrega; sem data vai para o fim.
  final List<Pedido> entregues;

  String categoriaDe(Saida s) =>
      nomesCategorias[s.categoriaId] ?? 'Sem categoria';

  int? get ticketMedioCentavos => resumo.pedidos == 0
      ? null
      : (resumo.vendasCentavos / resumo.pedidos).round();
}

/// Um cartão do resumo. [variacao] só existe em vendas, gastos e resultado.
typedef CartaoResumo = ({String rotulo, String valor, Variacao? variacao});

/// Os oito cartões, quatro por linha: os números do mês e, embaixo, os de
/// apoio.
List<CartaoResumo> cartoesDoResumo(DadosFinanceiro d) {
  final r = d.resumo;
  final margem = pctDe(r.resultadoCentavos, r.vendasCentavos);
  final ticket = d.ticketMedioCentavos;
  String primeiro(List<LinhaValor> l) => l.isEmpty ? '—' : l.first.rotulo;
  return [
    (
      rotulo: 'Vendas',
      valor: fmtCentavos(r.vendasCentavos),
      variacao: d.comparacao?.vendas
    ),
    (
      rotulo: 'Gastos',
      valor: fmtCentavos(r.saidasCentavos),
      variacao: d.comparacao?.saidas
    ),
    (
      rotulo: 'Resultado',
      valor: fmtCentavos(r.resultadoCentavos),
      variacao: d.comparacao?.resultado
    ),
    (rotulo: 'Margem', valor: margem == null ? '—' : '$margem%', variacao: null),
    (rotulo: 'Pedidos entregues', valor: '${r.pedidos}', variacao: null),
    (
      rotulo: 'Ticket médio',
      valor: ticket == null ? '—' : fmtCentavos(ticket),
      variacao: null
    ),
    if (d.mesAtual)
      (
        rotulo: 'A receber',
        valor: fmtCentavos(r.aReceberCentavos),
        variacao: null
      )
    else
      (
        rotulo: 'Melhor vendedor',
        valor: primeiro(r.porVendedor),
        variacao: null
      ),
    (rotulo: 'Maior gasto', valor: primeiro(r.porCategoria), variacao: null),
  ];
}

Uint8List? _logo;

/// O logo só com o traço laranja, recortado e com fundo transparente, para
/// ficar sobre a faixa amarela sem emenda. Null se o asset não carregar.
Future<Uint8List?> logoDaMarca() async {
  if (_logo != null) return _logo;
  try {
    final bytes = (await rootBundle.load('packages/milkdim_ui/assets/logo.jpg'))
        .buffer
        .asUint8List();
    return _logo = recortarLogo(bytes);
  } catch (_) {
    return null;
  }
}

/// Transforma a distância de cada ponto até a cor do canto em transparência.
Uint8List? recortarLogo(Uint8List bytes) {
  final o = img.decodeImage(bytes);
  if (o == null) return null;
  final f = o.getPixel(2, 2);
  double dist(img.Pixel p) => math.sqrt(math.pow(p.r - f.r, 2) +
      math.pow(p.g - f.g, 2) +
      math.pow(p.b - f.b, 2));
  var maior = 0.0;
  for (final p in o) {
    maior = math.max(maior, dist(p));
  }
  if (maior < 40) return null; // imagem de uma cor só
  var x0 = o.width, y0 = o.height, x1 = -1, y1 = -1;
  final s = img.Image(width: o.width, height: o.height, numChannels: 4);
  for (final p in o) {
    // Abaixo de 25% é ruído do JPEG em volta do traço.
    final a = ((dist(p) / maior - 0.25) / 0.5).clamp(0.0, 1.0);
    s.setPixelRgba(p.x, p.y, 0xF0, 0x82, 0x0F, (a * 255).round());
    if (a > 0.5) {
      x0 = math.min(x0, p.x);
      y0 = math.min(y0, p.y);
      x1 = math.max(x1, p.x);
      y1 = math.max(y1, p.y);
    }
  }
  if (x1 < x0) return null;
  return img.encodePng(img.copyCrop(s,
      x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1));
}

/// Largura sobre altura do logo recortado.
double proporcaoDoLogo(Uint8List png) {
  final i = img.decodePng(png)!;
  return i.width / i.height;
}
