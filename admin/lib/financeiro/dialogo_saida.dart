// lib/financeiro/dialogo_saida.dart
import 'package:flutter/material.dart';
import 'package:milkdim_ui/milkdim_ui.dart';

import '../services/supabase_service.dart' show RepoFailure;
import 'dialogo_categorias.dart' show pedirNomeCategoria;
import 'modelos_financeiro.dart';

/// Recusa data depois de `hoje + 365 dias`; null quando aceita.
String? validarDataSaida(DateTime data, DateTime hoje) {
  final limite = DateTime(hoje.year, hoje.month, hoje.day + 365);
  final d = DateTime(data.year, data.month, data.day);
  return d.isAfter(limite) ? 'Data muito no futuro.' : null;
}

String _dataBr(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String _valorEditavel(int centavos) {
  final reais = centavos ~/ 100;
  final cent = (centavos % 100).toString().padLeft(2, '0');
  return '$reais,$cent';
}

/// Diálogo de lançar/editar gasto (na tela é "gasto"; no código e no banco,
/// saída). Devolve a saída preenchida ou null.
///
/// Com [criarCategoria], aparece "Nova categoria": a função cria a categoria
/// com o nome dado e devolve a lista atualizada.
Future<Saida?> mostrarDialogoSaida(
  BuildContext context, {
  required List<CategoriaSaida> categorias,
  Saida? editar,
  required DateTime hoje,
  Future<List<CategoriaSaida>> Function(String nome)? criarCategoria,
}) {
  return showDialog<Saida>(
    context: context,
    builder: (_) => _DialogoSaida(
        categorias: categorias,
        editar: editar,
        hoje: hoje,
        criarCategoria: criarCategoria),
  );
}

class _DialogoSaida extends StatefulWidget {
  final List<CategoriaSaida> categorias;
  final Saida? editar;
  final DateTime hoje;
  final Future<List<CategoriaSaida>> Function(String nome)? criarCategoria;
  const _DialogoSaida(
      {required this.categorias,
      required this.editar,
      required this.hoje,
      this.criarCategoria});

  @override
  State<_DialogoSaida> createState() => _DialogoSaidaState();
}

class _DialogoSaidaState extends State<_DialogoSaida> {
  late final TextEditingController _valor = TextEditingController(
      text: widget.editar == null
          ? ''
          : _valorEditavel(widget.editar!.valorCentavos));
  late final TextEditingController _descricao =
      TextEditingController(text: widget.editar?.descricao ?? '');
  late DateTime _data = widget.editar?.data ??
      DateTime(widget.hoje.year, widget.hoje.month, widget.hoje.day);
  late List<CategoriaSaida> _categorias = widget.categorias;
  int? _categoriaId;
  bool _criando = false;
  String? _erroValor;
  String? _erroCategoria;
  String? _erroData;

  @override
  void initState() {
    super.initState();
    _categoriaId = widget.editar?.categoriaId;
  }

  @override
  void dispose() {
    _valor.dispose();
    _descricao.dispose();
    super.dispose();
  }

  /// Ativas, mais a categoria atual da saída em edição (mesmo desativada).
  List<CategoriaSaida> get _opcoes => [
        for (final c in _categorias)
          if (c.ativa || c.id == widget.editar?.categoriaId) c,
      ];

  Future<void> _escolherData() async {
    final base = DateTime(widget.hoje.year, widget.hoje.month, widget.hoje.day);
    final p = await showDatePicker(
      context: context,
      initialDate: _data,
      firstDate: DateTime(2020),
      lastDate: DateTime(base.year, base.month, base.day + 365),
    );
    if (p != null) setState(() => _data = p);
  }

  Future<void> _novaCategoria() async {
    final nome = await pedirNomeCategoria(context, 'Nova categoria');
    if (nome == null || !mounted) return;
    setState(() {
      _criando = true;
      _erroCategoria = null;
    });
    try {
      final novas = await widget.criarCategoria!(nome);
      if (!mounted) return;
      final chave = nome.trim().toLowerCase();
      setState(() {
        _categorias = novas;
        _categoriaId = novas
                .where((c) => c.ativa && c.nome.trim().toLowerCase() == chave)
                .firstOrNull
                ?.id ??
            _categoriaId;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _erroCategoria =
          e is RepoFailure ? e.message : 'Não foi possível criar a categoria.');
    } finally {
      if (mounted) setState(() => _criando = false);
    }
  }

  void _salvar() {
    final cent = parseValorCentavos(_valor.text);
    final erroData = validarDataSaida(_data, widget.hoje);
    setState(() {
      _erroValor = cent == null ? 'Valor inválido.' : null;
      _erroCategoria = _categoriaId == null ? 'Escolha a categoria.' : null;
      _erroData = erroData;
    });
    if (cent == null || _categoriaId == null || erroData != null) return;
    Navigator.pop(
      context,
      Saida(
        id: widget.editar?.id,
        data: _data,
        categoriaId: _categoriaId!,
        descricao: _descricao.text.trim(),
        valorCentavos: cent,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text(widget.editar == null ? 'Lançar gasto' : 'Editar gasto'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<int>(
                // Categoria criada aqui: a lista muda e ela já fica escolhida.
                key: ValueKey(('categoria', _categorias.length, _criando)),
                initialValue: _categoriaId,
                isExpanded: true,
                decoration: InputDecoration(
                    labelText: 'Categoria', errorText: _erroCategoria),
                items: [
                  for (final c in _opcoes)
                    DropdownMenuItem(value: c.id, child: Text(c.nome)),
                ],
                onChanged: (v) => setState(() {
                  _categoriaId = v;
                  _erroCategoria = null;
                }),
              ),
              if (widget.criarCategoria != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _criando ? null : _novaCategoria,
                    icon: const Icon(Icons.add),
                    label: const Text('Nova categoria'),
                  ),
                ),
              const SizedBox(height: MdSpace.md),
              TextField(
                controller: _valor,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration:
                    InputDecoration(labelText: 'Valor', errorText: _erroValor),
              ),
              const SizedBox(height: MdSpace.md),
              TextField(
                controller: _descricao,
                decoration: const InputDecoration(labelText: 'Descrição'),
              ),
              const SizedBox(height: MdSpace.md),
              OutlinedButton.icon(
                onPressed: _escolherData,
                icon: const Icon(Icons.calendar_today, size: 18),
                label: Text('Data: ${_dataBr(_data)}'),
              ),
              if (_erroData != null)
                Padding(
                  padding: const EdgeInsets.only(top: MdSpace.xs),
                  child: Text(_erroData!,
                      style: tt.bodySmall!.copyWith(
                          color: Theme.of(context).colorScheme.error)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar')),
        FilledButton(onPressed: _criando ? null : _salvar, child: const Text('Salvar')),
      ],
    );
  }
}
