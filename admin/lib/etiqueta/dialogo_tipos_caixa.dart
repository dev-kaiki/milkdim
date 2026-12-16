// Diálogo "Tipos de caixa": lista, cria e edita (não apaga).
import 'package:flutter/material.dart';
import 'package:milkdim_ui/milkdim_ui.dart';

import '../services/caixas_service.dart';
import '../services/supabase_service.dart' show RepoFailure;
import '../widgets/lista_adaptavel.dart' show TituloDialogo;
import 'volumes.dart';

Future<void> mostrarDialogoTiposCaixa(BuildContext context, FonteCaixas fonte) {
  return showDialog<void>(
    context: context,
    builder: (_) => _DialogoTiposCaixa(fonte: fonte),
  );
}

String _mensagemDe(Object e) => e is RepoFailure ? e.message : '$e';

/// O que o formulário de tipo de caixa devolve. [produtos] são os marcados em
/// "Produtos que vão nesta caixa".
class DadosTipoCaixa {
  final String nome;
  final int capacidade;
  final bool misturaSabores;
  final bool ativo;
  final List<String> produtos;

  const DadosTipoCaixa({
    required this.nome,
    required this.capacidade,
    required this.misturaSabores,
    this.ativo = true,
    this.produtos = const [],
  });
}

/// Formulário de criar ou editar ([tipo]) um tipo de caixa. Só fecha depois
/// que [salvar] dá certo; se falhar, mostra o erro e deixa corrigir. Devolve
/// null se cancelou.
///
/// - [produtos]: nomes oferecidos em "Produtos que vão nesta caixa".
Future<DadosTipoCaixa?> mostrarFormularioTipoCaixa(
  BuildContext context, {
  TipoCaixa? tipo,
  List<String> produtos = const [],
  required Future<void> Function(DadosTipoCaixa) salvar,
}) {
  return showDialog<DadosTipoCaixa>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        _FormularioTipoCaixa(tipo: tipo, produtos: produtos, salvar: salvar),
  );
}

class _FormularioTipoCaixa extends StatefulWidget {
  final TipoCaixa? tipo;
  final List<String> produtos;
  final Future<void> Function(DadosTipoCaixa) salvar;
  const _FormularioTipoCaixa(
      {required this.tipo, required this.produtos, required this.salvar});

  @override
  State<_FormularioTipoCaixa> createState() => _FormularioTipoCaixaState();
}

class _FormularioTipoCaixaState extends State<_FormularioTipoCaixa> {
  final _form = GlobalKey<FormState>();
  late final _nome = TextEditingController(text: widget.tipo?.nome ?? '');
  late final _capacidade =
      TextEditingController(text: widget.tipo?.capacidade.toString() ?? '');
  late bool _mistura = widget.tipo?.misturaSabores ?? true;
  late bool _ativo = widget.tipo?.ativo ?? true;
  final _marcados = <String>{};
  bool _salvando = false;

  @override
  void dispose() {
    _nome.dispose();
    _capacidade.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    if (_salvando || !_form.currentState!.validate()) return;
    final d = DadosTipoCaixa(
      nome: _nome.text.trim(),
      capacidade: int.parse(_capacidade.text.trim()),
      misturaSabores: _mistura,
      ativo: _ativo,
      produtos: [
        for (final p in widget.produtos)
          if (_marcados.contains(p)) p
      ],
    );
    setState(() => _salvando = true);
    try {
      await widget.salvar(d);
      if (mounted) Navigator.pop(context, d);
    } catch (e) {
      if (!mounted) return;
      setState(() => _salvando = false);
      showMdSnack(context, _mensagemDe(e), tipo: MdTipo.erro);
    }
  }

  @override
  Widget build(BuildContext context) {
    final novo = widget.tipo == null;
    return AlertDialog(
      title: TituloDialogo(
        icone: novo ? Icons.add_box : Icons.edit,
        texto: novo ? 'Novo tipo de caixa' : 'Editar tipo de caixa',
      ),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: _nome,
                  autofocus: novo,
                  decoration:
                      const InputDecoration(labelText: 'Nome da caixa *'),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Informe o nome'
                      : null,
                ),
                const SizedBox(height: MdSpace.md),
                TextFormField(
                  controller: _capacidade,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: 'Quantos produtos cabem *'),
                  validator: (v) {
                    final n = int.tryParse((v ?? '').trim());
                    return (n == null || n <= 0)
                        ? 'Informe um número maior que zero.'
                        : null;
                  },
                ),
                const SizedBox(height: MdSpace.sm),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Misturar sabores na mesma caixa'),
                  value: _mistura,
                  onChanged: (v) => setState(() => _mistura = v),
                ),
                if (!novo)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Ativo'),
                    value: _ativo,
                    onChanged: (v) => setState(() => _ativo = v),
                  ),
                if (widget.produtos.isNotEmpty) ...[
                  const SizedBox(height: MdSpace.sm),
                  Text('Produtos que vão nesta caixa',
                      style: Theme.of(context).textTheme.titleSmall),
                  for (final p in widget.produtos)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      dense: true,
                      title: Text(p.trim()),
                      value: _marcados.contains(p),
                      onChanged: (v) => setState(() =>
                          v == true ? _marcados.add(p) : _marcados.remove(p)),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: _salvando ? null : () => Navigator.pop(context),
            child: const Text('Cancelar')),
        FilledButton.icon(
          icon: const Icon(Icons.save),
          label: const Text('Salvar'),
          onPressed: _salvando ? null : _salvar,
        ),
      ],
    );
  }
}

class _DialogoTiposCaixa extends StatefulWidget {
  final FonteCaixas fonte;
  const _DialogoTiposCaixa({required this.fonte});

  @override
  State<_DialogoTiposCaixa> createState() => _DialogoTiposCaixaState();
}

class _DialogoTiposCaixaState extends State<_DialogoTiposCaixa> {
  List<TipoCaixa> _tipos = const [];
  bool _carregando = true;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  void _erro(Object e) {
    if (!mounted) return;
    showMdSnack(context, _mensagemDe(e), tipo: MdTipo.erro);
  }

  Future<void> _carregar() async {
    try {
      final t = await widget.fonte.tiposCaixa();
      if (!mounted) return;
      setState(() {
        _tipos = t;
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _carregando = false);
      _erro(e);
    }
  }

  Future<void> _editar([TipoCaixa? tipo]) async {
    final d = await mostrarFormularioTipoCaixa(
      context,
      tipo: tipo,
      salvar: (d) => tipo == null
          ? widget.fonte.criarTipo(d.nome, d.capacidade, d.misturaSabores)
          : widget.fonte.alterarTipo(TipoCaixa(
              id: tipo.id,
              nome: d.nome,
              capacidade: d.capacidade,
              misturaSabores: d.misturaSabores,
              ativo: d.ativo,
            )),
    );
    if (d == null || !mounted) return;
    setState(() => _carregando = true);
    await _carregar();
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return AlertDialog(
      title: const TituloDialogo(icone: Icons.inventory, texto: 'Tipos de caixa'),
      content: SizedBox(
        width: 420,
        child: _carregando
            ? const SizedBox(
                height: 80, child: Center(child: CircularProgressIndicator()))
            : _tipos.isEmpty
                ? const Text('Nenhum tipo de caixa cadastrado.')
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final t in _tipos)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            t.ativo ? t.nome : '${t.nome} (desativado)',
                            style: tt.bodyLarge!.copyWith(
                                fontWeight: FontWeight.w600,
                                color: t.ativo ? null : MdColors.textMuted),
                          ),
                          subtitle: Text(
                              '${t.capacidade} por caixa • ${t.misturaSabores ? 'mistura sabores' : 'um sabor por caixa'}'),
                          trailing: IconButton(
                            tooltip: 'Editar ${t.nome}',
                            icon: const Icon(Icons.edit),
                            onPressed: () => _editar(t),
                          ),
                        ),
                    ],
                  ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('Fechar')),
        FilledButton.icon(
          icon: const Icon(Icons.add),
          label: const Text('Novo tipo'),
          onPressed: () => _editar(),
        ),
      ],
    );
  }
}
