// Salva um relatório e o abre no programa do computador (ou compartilha, no
// celular).
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Salva e abre. Devolve onde ficou, para a tela avisar; null quando não há
/// pasta para citar (celular).
typedef SalvarArquivo = Future<String?> Function(Uint8List bytes, String nome);

/// O primeiro nome livre na pasta: `a.pdf`, `a (2).pdf`, `a (3).pdf`… Nunca
/// grava por cima: a pessoa pode ter mexido na planilha de antes.
File arquivoLivre(Directory pasta, String nome) {
  final ponto = nome.lastIndexOf('.');
  final base = ponto < 0 ? nome : nome.substring(0, ponto);
  final ext = ponto < 0 ? '' : nome.substring(ponto);
  var f = File('${pasta.path}${Platform.pathSeparator}$nome');
  for (var i = 2; f.existsSync(); i++) {
    f = File('${pasta.path}${Platform.pathSeparator}$base ($i)$ext');
  }
  return f;
}

/// No computador, grava em Downloads e abre com o programa padrão. Se não
/// houver programa para abrir, o arquivo fica salvo do mesmo jeito.
Future<String?> salvarEAbrir(Uint8List bytes, String nome) async {
  if (Platform.isAndroid || Platform.isIOS) {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}${Platform.pathSeparator}$nome');
    await f.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles([XFile(f.path)]);
    return null;
  }
  final pasta =
      await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
  final f = arquivoLivre(pasta, nome);
  await f.writeAsBytes(bytes, flush: true);
  try {
    await launchUrl(Uri.file(f.path));
  } catch (_) {
    // Salvo, mas sem programa para abrir: o aviso da tela diz onde está.
  }
  return f.path;
}
