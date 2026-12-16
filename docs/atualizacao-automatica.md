# Atualização automática

O Controle (Windows e Android) e o app do vendedor procuram versão nova ao
abrir a tela inicial, a cada 4 horas e quando voltam para a frente. Se houver,
mostram "Nova versão disponível" com o botão **Atualizar**.

- **Windows:** baixa, fecha, instala e abre de novo sozinho.
- **Android:** baixa e abre a instalação do sistema, que a pessoa confirma. Na
  primeira vez o Android também pede a permissão de instalar por este app.
  O Play Protect do Google às vezes pede para verificar o app antes: a pessoa
  aceita a verificação e a instalação continua.
- Sem internet, nada muda: a pessoa continua trabalhando na versão que tem.
- Os pedidos guardados no celular continuam lá: a atualização instala por cima.

## Publicar uma versão

```powershell
pwsh scripts/publicar.ps1 -App ambos -Notas "- O que mudou"
```

O comando compila, envia os arquivos e só no fim avisa os programas.

| Opção | Para que serve |
|---|---|
| `-App controle`, `vendedor` ou `ambos` | qual programa sai |
| `-Notas "..."` | o texto que a pessoa lê, uma linha por item |
| `-Versao 1.2.0` | sem ela, soma 1 no último número |
| `-Obrigatoria` | a pessoa não consegue deixar para depois |
| `-SoCompilar` | gera os arquivos para instalar à mão e não envia nada |

Depois, guarde no Git o número novo que ficou nos `pubspec.yaml`.

## Preparar o computador que publica (uma vez)

1. Aplicar `supabase/migrations/20261216000001_atualizacoes.sql`.
2. No painel do Supabase, em Settings > API Keys, criar uma *secret key* só
   para isto, com o nome `publicar`.
3. Criar o arquivo `.env.publicar` na raiz do projeto com uma linha:

   ```
   SUPABASE_SECRET_KEY=sb_secret_...
   ```

   O Git ignora esse arquivo. A chave passa por cima de todas as permissões do
   banco: não mande por mensagem e não copie para outro lugar. Se vazar, apague
   a chave no painel e crie outra.
4. Ter o `debug.keystore` original em `%USERPROFILE%\.android`. O Android só
   aceita atualização assinada com a mesma chave; o comando confere isso e para
   se a chave for outra. Guarde uma cópia desse arquivo.

## Primeira vez em cada aparelho

As versões antigas não sabem procurar atualização. Gere com `-SoCompilar`,
instale à mão uma última vez por cima da que já existe, e dali em diante o
programa se atualiza.

## Se uma versão sair com defeito

Corrija e publique outra por cima: o número só cresce, e não há como voltar um
aparelho para uma versão anterior. Para parar de oferecer uma versão enquanto a
correção não sai, apague a linha dela em `app_versoes`, no painel do Supabase.

## Como funciona

- `packages/milkdim_atualizacao`: procura, baixa, confere e instala.
- `app_versoes`: uma linha por arquivo publicado. O vendedor só enxerga as do
  app dele; o Controle é só para admin. Ninguém publica pelo aplicativo.
- Bucket privado `atualizacoes`: guarda os arquivos das duas últimas versões.
  O limite do plano grátis é 50 MB por arquivo.
- O programa só instala se o tamanho e o SHA-256 do arquivo baixado baterem com
  os da tabela.
- O número da versão entra na compilação (`APP_BUILD`). Numa compilação comum
  ele é 0 e o programa não procura atualização.
