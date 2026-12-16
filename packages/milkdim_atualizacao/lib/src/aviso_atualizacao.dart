import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:milkdim_ui/milkdim_ui.dart';

import 'atualizador.dart';

/// Faixa "Nova versão disponível" com o botão de atualizar. Sem versão nova,
/// não ocupa espaço.
///
/// Procura ao aparecer, a cada [intervalo] e quando o programa volta para a
/// frente (no máximo uma vez a cada 30 minutos). Versão obrigatória abre a
/// janela sozinha.
class AvisoAtualizacao extends StatefulWidget {
  const AvisoAtualizacao({
    super.key,
    required this.atualizador,
    this.intervalo = const Duration(hours: 4),
    this.margem = const EdgeInsets.only(bottom: MdSpace.md),
  });

  final Atualizador atualizador;
  final Duration intervalo;

  /// Espaço em volta da faixa, só quando ela aparece.
  final EdgeInsets margem;

  @override
  State<AvisoAtualizacao> createState() => _AvisoAtualizacaoState();
}

class _AvisoAtualizacaoState extends State<AvisoAtualizacao>
    with WidgetsBindingObserver {
  VersaoDisponivel? _versao;
  Timer? _relogio;
  DateTime? _ultima;
  bool _procurando = false;
  bool _aberta = false;

  /// Obrigatória que falhou e a pessoa escolheu seguir: não reabre sozinha até
  /// o programa ser aberto de novo.
  int? _adiada;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _relogio = Timer.periodic(widget.intervalo, (_) => _procurar());
    _procurar();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _relogio?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    final u = _ultima;
    if (s == AppLifecycleState.resumed &&
        (u == null ||
            DateTime.now().difference(u) > const Duration(minutes: 30))) {
      _procurar();
    }
  }

  Future<void> _procurar() async {
    if (_procurando || _aberta) return;
    _procurando = true;
    try {
      final v = await widget.atualizador.procurar();
      if (!mounted) return;
      _ultima = DateTime.now();
      // Sem internet não some o aviso que já estava na tela.
      if (v != null) setState(() => _versao = v);
    } finally {
      _procurando = false;
    }
    final v = _versao;
    // Só interrompe se esta tela está na frente: nunca no meio de um pedido.
    if (v != null &&
        v.obrigatoria &&
        _adiada != v.build &&
        mounted &&
        (ModalRoute.of(context)?.isCurrent ?? true)) {
      await _abrir(v);
    }
  }

  Future<void> _abrir(VersaoDisponivel v) async {
    if (_aberta) return;
    _aberta = true;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _JanelaAtualizacao(v: v, atualizador: widget.atualizador),
    );
    _aberta = false;
    _adiada = v.build;
  }

  @override
  Widget build(BuildContext context) {
    final v = _versao;
    if (v == null) return const SizedBox.shrink();
    return Padding(
      padding: widget.margem,
      child: MdBanner(
        tipo: MdTipo.info,
        icone: Icons.system_update_alt,
        texto: 'Nova versão disponível: ${v.versao}',
        acao: FilledButton(
          onPressed: () => _abrir(v),
          child: const Text('Atualizar'),
        ),
      ),
    );
  }
}

enum _Etapa { convite, baixando, permissao, instalando, falhou }

class _JanelaAtualizacao extends StatefulWidget {
  const _JanelaAtualizacao({required this.v, required this.atualizador});

  final VersaoDisponivel v;
  final Atualizador atualizador;

  @override
  State<_JanelaAtualizacao> createState() => _JanelaAtualizacaoState();
}

class _JanelaAtualizacaoState extends State<_JanelaAtualizacao>
    with WidgetsBindingObserver {
  _Etapa _etapa = _Etapa.convite;
  double _progresso = 0;
  String _erro = '';
  File? _arquivo;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Voltou da tela de permissão do Android: se permitiu, segue sozinho.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed && _etapa == _Etapa.permissao) {
      _instalar();
    }
  }

  void _falhar(Object e) {
    if (!mounted) return;
    setState(() {
      _etapa = _Etapa.falhou;
      _erro = e is FalhaAtualizacao
          ? e.mensagem
          : 'Não deu para atualizar. Tente de novo.';
    });
  }

  Future<void> _atualizar() async {
    setState(() {
      _etapa = _Etapa.baixando;
      _progresso = 0;
    });
    try {
      _arquivo ??= await widget.atualizador.baixar(widget.v, (p) {
        // De 1 em 1%: cada bloco recebido redesenhando a tela seria demais.
        if (mounted && (p - _progresso >= 0.01 || p >= 1)) {
          setState(() => _progresso = p);
        }
      });
      if (!mounted) return;
      await _instalar();
    } catch (e) {
      _falhar(e);
    }
  }

  Future<void> _instalar() async {
    try {
      if (!await widget.atualizador.podeInstalar()) {
        if (mounted) setState(() => _etapa = _Etapa.permissao);
        return;
      }
      if (!mounted) return;
      setState(() => _etapa = _Etapa.instalando);
      await widget.atualizador.instalar(_arquivo!);
    } catch (e) {
      _falhar(e);
    }
  }

  Future<void> _permitir() async {
    try {
      await widget.atualizador.pedirPermissao();
    } catch (e) {
      _falhar(e);
    }
  }

  List<Widget> _conteudo(TextTheme tt) => switch (_etapa) {
        _Etapa.convite => [
            if (widget.v.notas.isNotEmpty) ...[
              Text('O que mudou', style: tt.titleSmall),
              const SizedBox(height: MdSpace.sm),
              Text(widget.v.notas),
              const SizedBox(height: MdSpace.md),
            ],
            Text(
              widget.v.obrigatoria
                  ? 'Esta atualização é necessária para continuar.'
                  : 'Leva poucos minutos. Seus dados não se perdem.',
              style: tt.bodyMedium!.copyWith(color: MdColors.textMuted),
            ),
          ],
        _Etapa.baixando => [
            LinearProgressIndicator(value: _progresso == 0 ? null : _progresso),
            const SizedBox(height: MdSpace.md),
            Text('Baixando… ${(_progresso * 100).floor()}%'),
          ],
        _Etapa.permissao => const [
            Text('Falta uma permissão, só desta vez.'),
            SizedBox(height: MdSpace.sm),
            Text('Toque em "Permitir", ligue a opção de instalar por este '
                'aplicativo e volte para cá.'),
          ],
        _Etapa.instalando => const [
            Text('Confirme a instalação na tela que abriu.'),
            SizedBox(height: MdSpace.sm),
            Text('Se o Google oferecer uma verificação de segurança, aceite. '
                'Se deu erro, toque em "Tentar de novo".'),
          ],
        _Etapa.falhou => [
            Text(_erro, style: const TextStyle(color: MdColors.danger)),
          ],
      };

  List<Widget> _acoes() {
    void fechar() => Navigator.of(context).pop();
    return switch (_etapa) {
      _Etapa.convite => [
          if (!widget.v.obrigatoria)
            TextButton(onPressed: fechar, child: const Text('Depois')),
          FilledButton(
              onPressed: _atualizar, child: const Text('Atualizar agora')),
        ],
      _Etapa.baixando => const [],
      _Etapa.permissao => [
          TextButton(onPressed: fechar, child: const Text('Agora não')),
          FilledButton(onPressed: _permitir, child: const Text('Permitir')),
        ],
      _Etapa.instalando => [
          TextButton(onPressed: fechar, child: const Text('Fechar')),
          FilledButton(onPressed: _instalar, child: const Text('Tentar de novo')),
        ],
      // Mesmo obrigatória, uma falha não pode parar o trabalho da pessoa.
      _Etapa.falhou => [
          TextButton(
              onPressed: fechar, child: const Text('Continuar sem atualizar')),
          FilledButton(
              onPressed: _atualizar, child: const Text('Tentar de novo')),
        ],
    };
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return PopScope(
      canPop: _etapa == _Etapa.falhou ||
          _etapa == _Etapa.permissao ||
          _etapa == _Etapa.instalando ||
          (_etapa == _Etapa.convite && !widget.v.obrigatoria),
      child: AlertDialog(
        title: Text('Nova versão ${widget.v.versao}'),
        content: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: _conteudo(tt),
            ),
          ),
        ),
        actions: _acoes(),
      ),
    );
  }
}
