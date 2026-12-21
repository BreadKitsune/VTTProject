# Pasta `games`: sistemas de jogo em JSON

Cada sistema é um arquivo `.json` (por convenção `games/<id>/system.json`).
O app procura sistemas em três lugares, nesta ordem:

1. `games/` empacotada no app (Pathfinder 2e, Starfinder 2e);
2. `Documentos/HubAugusto/games/` do usuário (criada automaticamente; botão de pasta na tela "Escolha um sistema");
3. `games/` ao lado do executável (só desktop).

Se dois arquivos tiverem o mesmo `id`, o da pasta do usuário vence, então dá
para copiar `pf2e/system.json`, mudar o que quiser e ter sua versão da casa.
Arquivos que começam com `_` são ignorados (use para rascunhos e modelos).
Erros de JSON ou campos faltando aparecem na própria tela, com o nome do arquivo.

## Campos

Textos traduzíveis aceitam uma string simples ou `{"pt": "...", "en": "..."}`.

| Campo | Obrigatório | Descrição |
|---|---|---|
| `schemaVersion` | sim | Versão do formato. Hoje: `1`. |
| `id` | sim | Identificador único: minúsculas, números, `-` ou `_`. |
| `type` | sim | `rpg`, `vtt` ou `wargame`. |
| `name` | sim | Nome completo (traduzível). |
| `shortName` | não | Nome curto mostrado no card. |
| `description` | não | Resumo (traduzível). |
| `publisher`, `license` | não | Créditos e licença das regras. |
| `theme.color` | não | Cor do card, ex.: `"#C0392B"`. |

### Campos de RPG (`type: "rpg"`)

| Campo | Obrigatório | Descrição |
|---|---|---|
| `dice` | sim | `types` (dados disponíveis), `check` (rolagem padrão), e extras como `advantage`, `critical`, `degreesOfSuccess`. |
| `attributes` | sim | Lista de `{id, abbr, name, description}`. |
| `attributeScore` | não | Faixa e fórmula de modificador. |
| `skills` | não | Lista de `{id, attribute, name, description}`; `attribute` aponta para um `id` de atributo. |
| `proficiency` | não | `ranks` (destreinado, treinado, especialista, mestre, lendário). |
| `progression` | não | `modes` (`xp`, `milestone`), `maxLevel`, `xpTable` ou `xpPerLevel`, `levelUpBlockedDuring`. |
| `combat` | não | `initiative` e `actions` (economia de ações por turno). |
| `movement` | não | Deslocamento padrão, unidade e tamanho do quadrado. |
| `conditions` | não | Lista de `{id, name, description}`; opcionais: `valued`, `stacks`, `levels`, `source`, `effects`. |

Os campos `effects` das condições ainda não são aplicados automaticamente;
a automação de fichas e combate entra na etapa 2. Campos desconhecidos são
mantidos e salvos junto com a campanha, então dá para ir adicionando dados
para as próximas etapas sem quebrar nada.

## Exemplo mínimo

```json
{
  "schemaVersion": 1,
  "id": "meu_sistema",
  "type": "rpg",
  "shortName": "Meu Sistema",
  "name": { "pt": "Meu Sistema Caseiro", "en": "My Homebrew System" },
  "dice": { "types": ["d6"], "check": "2d6" },
  "attributes": [
    { "id": "corpo", "abbr": "COR", "name": { "pt": "Corpo", "en": "Body" } },
    { "id": "mente", "abbr": "MEN", "name": { "pt": "Mente", "en": "Mind" } }
  ]
}
```

## Sobre direitos autorais

Os sistemas embutidos trazem só a estrutura de regras (atributos, perícias,
condições, progressão) com textos curtos escritos com palavras próprias,
baseados no SRD 5.1 (CC-BY-4.0) e na ORC License da Paizo. Não coloque
aqui textos copiados de livros. Os PDFs da pasta `Assets` servem só como
referência pessoal.
