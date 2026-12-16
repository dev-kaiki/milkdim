// Procura, baixa, confere e instala. A tela fica em aviso_atualizacao.dart.
import 'dart:async';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Número e nome da versão instalada. Entram na compilação, pelo comando de
/// publicar; numa compilação comum ficam em 0 e o atualizador não faz nada.
const int buildInstalado = int.fromEnvironment('APP_BUILD');
const String versaoInstalada = String.fromEnvironment('APP_VERSAO');

/// "Versão 1.2.0"; vazio numa compilação de desenvolvimento.
String get textoVersao =>
    versaoInstalada.isEmpty ? '' : 'Versão $versaoInstalada';

class VersaoDisponivel {
  const VersaoDisponivel({
    required this.build,
    required this.versao,
    required this.notas,
    required this.obrigatoria,
    required this.arquivo,
    required this.tamanho,
    required this.sha256,
  });

  final int build;
  final String versao;

  /// O que mudou desde a versão instalada, uma linha por item.
  final String notas;
  final bool obrigatoria;

  /// Caminho no bucket.
  final String arquivo;
  final int tamanho;
  final String sha256;
}

/// A versão mais nova que a instalada, ou null. As [linhas] são de
/// `app_versoes`, já só deste app e desta plataforma.
///
/// - É obrigatória se qualquer versão pulada também era.
/// - As notas juntam as de todas as versões que a pessoa ainda não tem.
VersaoDisponivel? escolherVersao(
    List<Map<String, dynamic>> linhas, int instalado) {
  int n(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
  final novas = linhas.where((l) => n(l['build']) > instalado).toList()
    ..sort((a, b) => n(b['build']).compareTo(n(a['build'])));
  if (novas.isEmpty) return null;
  final u = novas.first;
  return VersaoDisponivel(
    build: n(u['build']),
    versao: '${u['versao']}',
    notas: [
      for (final l in novas)
        if ('${l['notas'] ?? ''}'.trim().isNotEmpty) '${l['notas']}'.trim(),
    ].join('\n'),
    obrigatoria: novas.any((l) => l['obrigatoria'] == true),
    arquivo: '${u['arquivo']}',
    tamanho: n(u['tamanho']),
    sha256: '${u['sha256']}'.toLowerCase(),
  );
}

/// O nome usado em `app_versoes.plataforma`, ou null onde não há atualização.
String? plataformaAtual() {
  if (Platform.isWindows) return 'windows';
  if (Platform.isAndroid) {
    return switch (Abi.current()) {
      Abi.androidArm64 => 'android-arm64',
      Abi.androidArm => 'android-arm',
      _ => null,
    };
  }
  return null;
}

/// Falha com texto pronto para a tela.
class FalhaAtualizacao implements Exception {
  const FalhaAtualizacao(this.mensagem);
  final String mensagem;
  @override
  String toString() => mensagem;
}

/// O que a tela precisa; nos testes entra um falso.
abstract class Atualizador {
  /// Null quando já está na última, sem internet ou sem login: procurar nunca
  /// atrapalha quem está trabalhando.
  Future<VersaoDisponivel?> procurar();

  /// Baixa e confere. [progresso] vai de 0 a 1.
  Future<File> baixar(VersaoDisponivel v, void Function(double) progresso);

  /// O Android só instala depois que a pessoa permite, uma vez.
  Future<bool> podeInstalar();
  Future<void> pedirPermissao();

  /// No Windows, fecha o programa: o instalador o abre de novo no fim.
  Future<void> instalar(File arquivo);
}

/// Baixa [origem] para [destino], conferindo o tamanho e o SHA-256 antes de
/// deixar o arquivo com o nome final. Arquivo incompleto ou trocado é apagado.
Future<File> baixarConferindo({
  required http.StreamedResponse origem,
  required File destino,
  required int tamanho,
  required String sha256Esperado,
  required void Function(double) progresso,
  Duration semDados = const Duration(seconds: 30),
}) async {
  if (origem.statusCode != 200) {
    throw const FalhaAtualizacao(
        'A atualização não está disponível agora. Tente mais tarde.');
  }
  final parte = File('${destino.path}.parte');
  final saida = parte.openWrite();
  final resultado = _UmDigest();
  final conta = sha256.startChunkedConversion(resultado);
  var recebido = 0;
  try {
    await for (final bloco in origem.stream.timeout(semDados)) {
      recebido += bloco.length;
      if (recebido > tamanho) break;
      conta.add(bloco);
      saida.add(bloco);
      progresso(recebido / tamanho);
    }
    await saida.flush();
  } finally {
    await saida.close();
    conta.close();
  }
  if (recebido != tamanho || '${resultado.valor}' != sha256Esperado) {
    if (parte.existsSync()) parte.deleteSync();
    throw const FalhaAtualizacao(
        'O arquivo chegou com defeito e foi descartado. Tente de novo.');
  }
  return parte.rename(destino.path);
}

/// Se [arquivo] já é exatamente o que se quer baixar.
Future<bool> arquivoConfere(File arquivo, int tamanho, String sha) async {
  try {
    return arquivo.existsSync() &&
        arquivo.lengthSync() == tamanho &&
        '${await sha256.bind(arquivo.openRead()).first}' == sha;
  } on FileSystemException {
    return false;
  }
}

class _UmDigest implements Sink<Digest> {
  Digest? valor;
  @override
  void add(Digest d) => valor = d;
  @override
  void close() {}
}

class AtualizadorSupabase implements Atualizador {
  /// [app]: 'controle' ou 'vendedor'.
  AtualizadorSupabase(this.app, {SupabaseClient? cliente})
      : _sb = cliente ?? Supabase.instance.client;

  final String app;
  final SupabaseClient _sb;

  static const _bucket = 'atualizacoes';
  static const _canal = MethodChannel('milkdim_atualizacao');
  static const _semInternet = FalhaAtualizacao(
      'Não deu para baixar. Confira a internet e tente de novo.');

  @override
  Future<VersaoDisponivel?> procurar() async {
    final plataforma = plataformaAtual();
    if (buildInstalado <= 0 || plataforma == null) return null;
    try {
      final linhas = await _sb
          .from('app_versoes')
          .select('build, versao, notas, obrigatoria, arquivo, tamanho, sha256')
          .eq('app', app)
          .eq('plataforma', plataforma)
          .gt('build', buildInstalado)
          .timeout(const Duration(seconds: 15));
      return escolherVersao(
          [for (final l in linhas) Map<String, dynamic>.from(l)],
          buildInstalado);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<File> baixar(
      VersaoDisponivel v, void Function(double) progresso) async {
    final temp = await getTemporaryDirectory();
    final pasta =
        Directory('${temp.path}${Platform.pathSeparator}milkdim_atualizacao');
    final extensao = Platform.isWindows ? 'exe' : 'apk';
    final destino = File(
        '${pasta.path}${Platform.pathSeparator}milkdim_${app}_${v.build}.$extensao');
    // Alguns Androids fecham o app quando a pessoa dá a permissão de instalar:
    // na volta, usa o que já foi baixado.
    if (await arquivoConfere(destino, v.tamanho, v.sha256)) {
      progresso(1);
      return destino;
    }
    // Esta pasta é só do atualizador: limpa o que sobrou de antes.
    if (pasta.existsSync()) {
      try {
        pasta.deleteSync(recursive: true);
      } catch (_) {
        // Arquivo ainda em uso: será trocado na próxima.
      }
    }
    pasta.createSync(recursive: true);
    final cliente = http.Client();
    try {
      final url =
          await _sb.storage.from(_bucket).createSignedUrl(v.arquivo, 3600);
      final r = await cliente
          .send(http.Request('GET', Uri.parse(url)))
          .timeout(const Duration(seconds: 30));
      return await baixarConferindo(
        origem: r,
        destino: destino,
        tamanho: v.tamanho,
        sha256Esperado: v.sha256,
        progresso: progresso,
      );
    } on FalhaAtualizacao {
      rethrow;
    } on FileSystemException {
      throw const FalhaAtualizacao(
          'Não deu para guardar o arquivo. Veja se há espaço livre.');
    } catch (_) {
      throw _semInternet;
    } finally {
      cliente.close();
    }
  }

  @override
  Future<bool> podeInstalar() async =>
      !Platform.isAndroid ||
      (await _canal.invokeMethod<bool>('podeInstalar') ?? false);

  @override
  Future<void> pedirPermissao() => _canal.invokeMethod('pedirPermissao');

  @override
  Future<void> instalar(File arquivo) async {
    try {
      if (Platform.isAndroid) {
        await _canal.invokeMethod('instalar', {'caminho': arquivo.path});
        return;
      }
      await Process.start(arquivo.path, argumentosInstalador,
          mode: ProcessStartMode.detached);
    } catch (_) {
      throw const FalhaAtualizacao(
          'Não deu para abrir a instalação. Tente de novo.');
    }
    // Libera os arquivos do programa para o instalador trocar.
    exit(0);
  }
}

/// Mostra só a barra de progresso e, no fim, abre o programa de novo.
const argumentosInstalador = [
  '/SILENT',
  '/SUPPRESSMSGBOXES',
  '/NORESTART',
  '/CLOSEAPPLICATIONS',
  '/REABRIR=1',
];
