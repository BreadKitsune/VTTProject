# Notas do projeto

Hub bizarro de Tabuleiros Virtuais de Augusto: um VTT em Flutter para RPGs (D&D 5e, Pathfinder 2e, Starfinder 2e) e, depois, wargames. Este arquivo resume o que já está pronto, as decisões de design do José e o que está pendente. Ele é atualizado a cada mudança relevante.

Versão atual: **1.10.1.0** (baús no mapa, baú do viajante em espaços, correções da criação de ficha e da seleção de jogos). Antes: **1.10.0.0** (catálogos de itens, baú do grupo e recompensas; a 1.9.0.0 não chegou a ser publicada sozinha). Antes: **1.9.0.0** (José decidiu em 2026-12-08 que as habilidades x ações e as áreas entram na 1.8.1.0, não numa 1.9). A 1.8.0.0 está publicada.

## Funcionalidades prontas

### Base
- Intro, música, menu, configurações dentro do jogo (som, visual dos dados), créditos, PT e EN.
- Sistemas carregados de JSON (`games/`): o `system.json` original em inglês, mais `_actions.json` e `translations/<idioma>.json`.
- Saves com autosave a cada 5 min.
- O app confere a versão no GitHub e só atualiza com o consentimento do usuário.
- Builds para Windows, Android e Linux.

### Fichas e regras
- Fichas automatizadas para 5e, PF2e e SF2e, com classe, subclasse, multiclasse, habilidades de classe e magias.
- Criação 5e por compra de pontos, 4d6 ou valores manuais. Na 5e a CA vem da armadura; no PF2e e no SF2e, da proficiência.
- Proficiências da classe na criação e na ficha. Loja e kit inicial filtram pelo que a classe sabe usar.
- Loja da criação com os filtros "Valor" e "Só essenciais".
- Criação e level-up em etapas obrigatórias e em ordem (classe, habilidades, subclasse, talentos, aumentos, magias novas). `RulesEngine.spellsOnLevelUp` define quantas magias o conjurador aprende por nível.
- Ficha de magias mostra preparo/espontâneo por classe (`castingStyle`) e o limite de preparadas (`preparedLimit`); fora da exploração as preparadas ficam travadas.
- Inventário em grade com espaços (cabeça, capa, mãos, pés...) e tags.
- Menu do item com um clique (`_cellMenu` em `inventory_grid.dart`): consumir, equipar, arremessar (`RulesEngine.throwAttack` + `InventoryGrid.throwItem`, 1 ação, FOR, item gasto sempre), descartar, descrição e voltar; mestre: adicionar ao stack e remover.
- Equipáveis nunca empilham (`splitEquippableStacks`); duas mãos ocupa `mainHand` e `offHand` com o mesmo id (com até 2 braços) e desequipar devolve um item.
- O mestre cria itens customizados (runas, +X, efeitos ao acertar) e itens de leitura (notas, cartas, livros).
- Pop-up "Você recebeu X" quando o mestre dá um item.

### Ancestralidades estruturadas (PF2e Remaster)
- **Anão** (`anao`, 5 heranças, 31 talentos) e **Animal Desperto** (`animal_desperto`, 4 heranças, 25 talentos, 4 tamanhos, 11 ataques naturais) vêm de `games/pf2e/ancestries/<id>.json`, gerados das planilhas do José por `tools/ancestry_import/import_ancestry.py <xlsx>` + `overlays/<id>.json` (nomes EN e mecânicas). O importador também grava o PT em `translations/pt.json` e lista as inconsistências da planilha. Rodar de novo é seguro (idempotente).
- O arquivo substitui a ancestralidade antiga de mesmo ID/alias (`ancestry_data.dart`); fichas antigas (`dwarf`, `rock_dwarf`, talentos antigos) migram sozinhas ao abrir a campanha.
- Motor genérico em `lib/rules/ancestry_rules.dart`: concessões (`grants`) da ancestralidade, herança, variante, tamanho, habilidades (ligadas por `origin`) e talentos. Contínuas (recalculadas, nunca duplicam): deslocamento, sentido, resistência, PV, tamanho, traço, ataque natural, familiaridade/treino com arma, magia inata, Saber, CD de recuperação, queda de condição, ignorar penalidade de armadura, `actionMod`, notas. Únicas (`Character.grantLedger`): item e perícia; remover a origem desfaz.
- Escolhas em grupo persistidas (`Character.choices`; nas cópias de talento, dentro do próprio talento). Pré-requisitos em JSON (`all/any/not`, talento, herança, habilidade, sentido, perícia+grau, tamanho, traço, deslocamento, divindade = mestre confirma). Pré-requisito de aquisição ≠ requisito de uso ≠ gatilho.
- Interface: criação (tamanho, variante e ataque natural obrigatórios), seletor de talentos com pré-requisitos e raridade, aba Classe com resumo + escolhas, hotbar com ataques naturais no lugar do punho, frequência, movimento, teste simples, condição, magias inatas e reações fora do turno.

### Catálogos do compêndio no SF2e (09/12)
- `games/sf2e/_ancestries.json`, `_classes.json` e `_backgrounds.json` (exportados do Foundry) são irmãos do `system.json`, na pasta empacotada e na personalizada. `GameRepository.composeSystem` junta ações + ancestralidades + catálogos; o cliente do multiplayer usa a mesma função (impressão digital igual dos dois lados). Um catálogo de outro `systemId` é recusado.
- Adaptador: `lib/games/foundry_catalog.dart` (dedup por `pack:FoundryId`, IDs estáveis, validação de IDs duplicados, referências ambíguas, ciclos e regras desconhecidas; relatório em `catalogInfo.report`, também por `dart run tools/catalog/report.dart`). Texto do Foundry (@UUID, @Check, @Damage, tabelas) vira texto legível em `foundry_text.dart`.
- Só concessões reais mudam a ficha; referência em texto é explicação. Regras sem função testada ficam em "efeitos manuais" (mestre decide). Hoje: 950 automáticas, 116 escolhas, 1312 manuais, 138 cosméticas; 713 de 740 concessões com alvo resolvido.
- Assistente (`new_character_catalog.dart` + `lib/rules/catalog_build.dart`): rascunho `Character.build` com cada decisão; a ficha provisória é refeita do zero a cada mudança. Etapas: nome, ancestralidade (padrão ou dois livres), antecedente (divindade e Saber quando dependente), classe (eixos de escolha), atributos (4 livres distintos, máx. +4), perícias (substituta quando repete), talentos, magias, equipamento, resumo com a origem de cada alteração. Ficha salva só IDs (`backgroundId`, `build`).
- Level up no catálogo: níveis de talento da classe (Mystic/Technomancer: classe no 2º), 4 aumentos distintos em 5/10/15/20 com o parcial acima de +4 gravado em `build.levels`. Fichas antigas: `migrateLegacyCatalogSheet` guarda valor antigo ambíguo (ex.: subclasse antiga do Solarian) em `build.legacy` para revisão.

### Catálogos consolidados do PF2e (09/12)
- `games/pf2e/_ancestries.json`, `_classes.json` e `_backgrounds.json` (formato consolidado do José, chaves em português) são a fonte principal: 54 ancestralidades, 339 heranças (18 versáteis em todas, nunca como ancestralidade própria), 547 antecedentes, 29 classes, 3.753 talentos. `lib/games/pf2e_consolidated.dart` normaliza para o formato do adaptador (`foundry_catalog.dart`); documentos deduplicados por UUID (469 repetidos, 0 conflitos).
- Anão e Animal Desperto: os IDs públicos antigos (`anao`, `animal_desperto`, heranças, talentos) são adotados pelo nome EN; o slug do catálogo vira alias (`dwarf`, `awakened_animal`). A mecânica feita à mão dos arquivos `ancestries/*.json` vence a do catálogo (ex.: Invocar Sangue Ancestral, tamanhos do Animal Desperto).
- Concessão "treinado na perícia escolhida" (rank com alvo = perícia) vira treinamento comum, com substituta se repetir.
- Tabela da classe (progressão e espaços de magia por grau) aparece no assistente e na aba Classe, fechada por padrão.
- Testes: `test/pf2e_catalog_test.dart` (cenários 1–5) e `test/sheet_widget_test.dart` (assistente pela interface em 3 tamanhos, driver em `test/catalog_wizard_driver.dart`).

### Tradução PT-BR dos catálogos PF2e (09/12)
- Camada de apresentação: `lib/games/catalog_translation.dart`, memória em `games/pf2e/translations/catalog/pt.json` (`segments`: SHA-1[:16] da linha em inglês → tradução). Traduz linha a linha, depois das traduções por caminho; linha sem tradução fica em inglês; valores de regras (`grants`, `when`, IDs, traços) nunca mudam. Objetos compartilhados são traduzidos uma vez (antes inflava a memória).
- 22.087 textos únicos (21.584 elegíveis, fora 503 linhas técnicas); 21.383 traduzidos, 468 reaproveitados do glossário, 201 iguais ao inglês (nomes próprios, textos já em português).
- Ferramentas em `tools/catalog_tr/` (inventory → batches → validate → merge → export) e `tools/catalog/dump_display.dart`. Trabalho e memória completa: `/mnt/project-files/pf2e_tr/`. Termos para revisão: `REVISAO_TERMOS.md` (64 termos com mais de uma forma).

### Catálogos bilíngues: talentos gerais/perícia e ancestralidades SF2e (09/12)
- Fontes do José: `talentos_pericia_e_gerais_PF2e_SF2e_en_ptBR.json` (formato 2.1.0, PF2e 8.7.2 + SF2e 1.7.2) e `ancestralidades_SF2e_en_ptBR.json` (1.1.0, SF2e 1.7.2), com `traducoes['pt-BR']` (estado `revisao_editorial_parcial`). Ficam fora do repositório (16 MB); o patch de referência do autor não aplica neste checkout (base 68ba485, antes dos catálogos) e foi portado à mão.
- Rota única: `dart run tools/catalog/import_bilingual.dart <talentos.json> <ancestralidades.json> [relatorio.json]`. Idempotente (duas execuções = mesmos arquivos, byte a byte). Relatório da integração em `tools/catalog/relatorio_import_bilingual.json`.
- Talentos: 389 PF2e e 201 SF2e no `_feats.json`, ligados por `foundryUuid`; o ID local antigo fica (208 + 198 reconciliados pelo nome, 181 + 3 novos). Cada linha tem `categories` (perícia e/ou geral, uma entrada só), `prereqs` estruturados com as perícias do sistema (o seletor confere), `text`, `access` quando o acesso é específico (arquétipo/classe). Resumo = 1ª frase depois do bloco Requisitos/Gatilho.
- Seletor: categorias múltiplas (talento de perícia com traço General serve no espaço geral); pré-requisito conferido; talento padronizado mostra os parâmetros da ancestralidade da ficha e grava `params` na cópia.
- Fichas antigas: `lib/games/feat_refresh.dart` (`FeatTextRefresh`) troca nome/resumo/texto/pré-requisito da cópia salva pelo do idioma atual ao abrir a campanha (ID, nível e escolhas ficam).
- SF2e: o catálogo mecânico continua `_ancestries.json` (60 ancestralidades; heranças e concessões batem 100% com a versão 1.7.2). Do catálogo bilíngue vêm, em `system.json` → `catalogLinks`: 9 vínculos de talentos compartilhados que faltavam, 303 opções de talentos padronizados em 39 ancestralidades (nível + parâmetros; `standardParams` no talento e `standardFeats` na ancestralidade) e a página de diário de 57 (`journal`, seção "Ancestralidades" nas Regras).
- Tradução: chaves por caminho (mesmo mecanismo de antes), geradas comparando o sistema montado em inglês e em português, numa camada própria: `translations/imported/pt.json` (gerada, não editar à mão). O `translations/pt.json` fica só com as traduções manuais; o app junta as duas (`GameTranslations.mergeLayers`) e a manual vence. Chave manual nunca é gerada (652 nomes de talentos e 105 textos de ancestralidade do SF2e ficaram com a tradução manual). Tokens do Foundry conferidos (0 recusas); 4 campos com inglês diferente entre as versões ficam em inglês. `catalogImport` na camada importada guarda fontes e as chaves que passaram por revisão direta/glossário (o resto é tradução automática com 2ª checagem). "Saber" vira "Conhecimento" (regra da casa) nos textos gerados; "X Lore" nos pré-requisitos vira a perícia `lore`.
- `GameTranslations.apply` agora aceita mapas tipados (ex.: `{'text': ...}` dos pré-requisitos), como o `CatalogTranslation` já fazia.
- Subpastas de `translations/` (`catalog/`, `imported/`) não aparecem como idiomas na lista.
- Testes: `test/bilingual_catalog_test.dart` (verificador) e `test/bilingual_picker_ui_test.dart` (seletor em EN/PT, Novian).

### Mesa (VTT)
- Grade quadrada ou hexagonal. Tokens com tamanhos de 1x1 a 4x4, caminhos e retratos.
- Luz por níveis (15 a 0), névoa de guerra cortada exatamente pelos muros e portas, e visão no escuro.
- **Editor de mapas por camadas:**
  - **Chão:** pincel com bordas suaves, linha reta, retângulo, círculo e polígono.
  - **Muros:** reto, retângulo, polígono, círculo e curva.
  - **Objetos:** portas.
  - Desfazer os últimos 5 passos. Nada pode ser desenhado fora da grade.
- O tile **Vazio** mostra o espaço com estrelas em parallax, e ninguém entra numa casa de Vazio.
- Mapas novos começam cobertos de grama.
- Terreno especial casa a casa (água, lava, abismo e tiles próprios), desenhado por cima do chão.
- **Líquidos** (camada própria acima do chão, animada numa camada de desenho separada): água rasa, funda, oceano, pântano, lava e ácido, com a ferramenta **Rio** (correnteza do primeiro ao último ponto). Desenhos da mesma textura que se tocam viram um corpo só. Lava (luz 10) e ácido (luz 5) ficam sempre claros.
- **Relevo** de -3 a +3 por casa, pintado junto com o chão ("Relevo atual"), paredes de relevo automáticas com quinas diagonais (naturais onduladas, concreto e aço retas), pontes (+3 sobre negativo), **rampas** (camada própria) e **abismo** (-4, mortal).
- Gerador "Gerar novo": Cidade (casas com sala e quartos), Masmorra (ilhas de abismo, salas secretas), Caverna (relevo, abismos, rios de água/ácido/lava), Laboratório, Gruta, Tundra e Deserto (cânions). Rampas ligam todos os níveis.
- Combate com relevo (sem corpo a corpo entre níveis, vantagem do alto à distância, relevo tapa a linha de tiro) e cobertura (5e: +2 por criatura no caminho; PF2e/SF2e: ação Pegar cobertura, +2 parcial ou +4 completa).
- Pop-up de tiles próprios com propriedades (difícil, sólido, intransitável em terra, opaco, morte), luz e tags/subtags. **Tonalidade** por textura com roda de cores.
- **Régua e alerta** para todos (Alt ou botão; clique/toque duplo marca o ponto para todos, com setas para quem não vê).
- Mestre: **Trapaças** (mover sem regras), **seleção múltipla** em caixa com movimento em formação, **modo de edição** (borda RGB, X para sair, tempo parado).
- Token "Voando / levitando" (chave manual) e ação Voar da hotbar.
- Ícone de interação ao lado do mouse (PC) sobre porta ao alcance.
- Gerador aleatório de mapas: Cidade, Masmorra, Caverna e Laboratório.
- Mapa-mundi e mapa estelar com pontos celestes, rotas e buracos de minhoca.
- Playlists com arquivos e links diretos de áudio, tocando para todos.

### Turnos e combate
- Modos de exploração, turnos e combate. A ordem de turnos tem a entrada "Mundo" para as criaturas.
- Ataque com alvo e chance de acerto, linha de visão, magias com área, flanqueio, MAP automático, esconder-se, ataque surpresa e desfazer.
- Hotbar estilo BG3 com ícones (assets/icons: actions/ 142, spells/ 138, frames/, cost/). Ícone principal na frente e auxiliar atrás, combinados por palavras-chave em `action_icon.dart` (`icon`/`auxIcon` no JSON vencem). Moldura pelo tipo (quadrada ação, redonda magia, hexagonal classe, divina dourada). Cor do ícone: magias pelo dano (`damageColor`), ações pelo efeito (`effectColors`).
- Abas da hotbar: Padrão, Ataques, Classe, Magias e **Custom** (atalhos salvos em `Character.hotbar`; arrastar no PC, + para escolher, botão direito/segurar remove).
- Modos de movimento (`movement_modes.dart`): um botão "Movimentação" na hotbar (`move_mode_menu.dart`). Trocar é ação livre; cada modo guarda o seu limite por turno em `actionsUsed['moveLeft:<modo>']` (`switchMovePool`). 5e: modo ainda não usado começa cheio; Paizo: começa em 0 e Caminhar dá o deslocamento do modo atual.
- Custos de magias e habilidades em ícones (`cost_icons.dart`, `costKinds`).
- **Habilidade x ação (1.8.1, `ability_actions.dart`):** a ficha guarda todas as habilidades; a hotbar mostra só `grantedActions` (lista de ações com `id`, `cost` e, conforme o tipo: `effects` + `until` (`nextRoll`/`nextTurn`), `selfHeal`, `gainActions`, `replaces`, ou mira `check: save`, `shape` cone/line/sphere, `size`, `range`, `saveAttribute`, `dc` (número, `spell` ou `{attribute}`), `damage`, `halfOnSave`, `onFail`, `recharge`). Benefício só numa situação = `situational` (perguntado na rolagem). Chave do atalho: `act:<habilidade>/<ação>`. Talentos Paizo com custo no campo `actions` viram ação sozinhos (menos reações).
- Mira de área (`TargetRequest.areaShape`: burst/square/cone/line; `SpellInfo.areaShape/areaSquares`): casas acesas pela `_areaCells` (table_view), alvos = token com qualquer casa dentro. Prévia segue o cursor (`_areaHover`) até o 1º clique; 2º no mesmo ponto confirma. Alcance só aparece em área posicionada/alvo único. Resolução de área com resistência em `_abilityArea` (campaign_screen): dano rolado 1 vez, resistência por alvo, recarga em `creature['spent']`/`rechargeRolls`.
- Ataque de oportunidade por gatilho (sair do alcance sem Desengajar/Passo). PF2e/SF2e: só com Golpe Reativo/Ataque de Oportunidade. Pedido para jogador remoto vai em `campaign['reactions']`; de jogador para o mestre, `provoke` nas ações de combate.
- Mãos: duas mãos bloqueia escudo, versátil/duas mãos muda o dano, braços extras (`arms` na ancestralidade), 5e mão secundária encadeia ataque bônus, equipar em turnos/combate custa 1 ação.
- Mestre arrasta valor da barra de dados para token (Danificar/Curar).
- Passivas de início de combate com pop-up (`abilities.dart`); padrão de ação do futuro editor em `action_template.dart`.
- Relógio de turno sempre rodando: uma volta a cada 6 s na exploração, e um anel por participante em turnos e combate. O mestre também vê o relógio no canto da mesa.

### Multiplayer
- O mestre é o servidor. Funciona em rede local e pela internet com código e senha (túnel UDP e DHT pública).
- Cache dos arquivos da campanha no jogador. Na reconexão, o mestre manda só o que é novo.
- Reconexão automática.
- A sala mostra o ping de cada um.
- Fichas: a ficha é de quem a criou. O mestre pode entregá-la, e o jogador pode pedir uma ficha que já usou.
- Versões diferentes do app não conectam entre si.

### Desempenho (09/12)
- Arrastar token não reconstrói a mesa: a posição vive num `ValueNotifier` que só o token e a régua escutam; o caminho da régua só é recalculado ao trocar de casa.
- A tela da campanha reaproveita o widget da mesa enquanto nada das fichas que aparece nela muda (assinatura sem magias, notas, hotbar, dinheiro); a mesa se atualiza sozinha pelo controlador.
- Seleção de magias: lista do assistente com cache por classe/escolhas e camada própria; seletor da ficha com lista preguiçosa.
- `campaign_screen.dart` dividido: widgets auxiliares em `campaign_panels.dart`.

### Itens dos catálogos, baú do grupo e recompensas (09/12, 1.10.0.0)
- Fontes do José: `itens-pf2e.json` (Foundry pf2e 8.7.2), `itens-sf2e.json` (sf2e 1.7.2), `caracteristicas-itens.json`, `regras-itens-recompensas.json`. Importador idempotente: `python3 -I tools/items_import/import_items.py <pf2e> <sf2e> <caracteristicas> <regras>`; relatórios em `tools/items_import/relatorio_<s>.json`, cobertura por `dart run tools/items_import/coverage.dart` (`cobertura.json`).
- `_items.json` fica leve (lista do compêndio, com `uuid`, `catalogRelease`, `traitIds`, raridade, grau, `per`, `consumable`, `effectsPending`); textos completos em `_items_detail.json`, carregado sob demanda (`lib/games/item_data.dart`, isolate). Regras e traços compartilhados em `games/_shared/item_rules.json`.
- IDs: entrada local que bate com o catálogo (exato, mapeamento explícito, slug, depois sufixo de grau) mantém o ID antigo e ganha o UUID; entradas só do VTT (equipamento de nave etc.) ficam como `src: local`. Instância de pilha tem ID próprio; o item guarda `uuid` + versão do catálogo.
- Preço: PF2e em pc, SF2e 1 pp = 1 crédito, sem arredondar. Conflito de preço: o local (que bate com o texto) vence e o do Foundry fica em `priceFoundry`. Sem preço = `priceUnknown` (mestre avalia). Granada com traço consumível é consumível.
- PT: nomes em `translations/pt.json` (`items/<id>/name`); descrições por memória de hash (SHA-1[:16] da linha) em `translations/items/pt.json` + memória do catálogo. Sem descrição traduzida: resumo PT + inglês completo. Lotes e instruções de tradução em `/mnt/project-files/itens_tr/`; juntar com `python3 -I tools/items_import/merge_tr.py <itens_tr> <raiz>`. Cobertura (10/12): 100% dos nomes (6.177 PF2e, 1.438 SF2e) e das linhas de descrição (15.407 + 1.875 únicas).
- Baú do grupo (`campaign['stash']`, `lib/rules/shared_stash.dart`): um por campanha, salvo no save, só na exploração (interface e servidor; a troca de modo entre abrir e confirmar invalida). Operações atômicas com `opId` idempotente, revisão do inventário por ficha (`Character.invRev`) e do baú; o mestre aplica, jogadores pedem pela rede (`stashOps`). Desfazer/snapshot antigo não devolve transferências (`protectTransfersOnRestore`); ficha velha de jogador é mesclada (`mergeIncomingInventory`). Histórico no baú.
- Menu do item: Separar pilha, Dar a um jogador, Dividir entre jogadores, Enviar ao baú; no baú: Retirar para a ficha, dinheiro (depositar/retirar), recompensa (mestre). Divisão padrão: inteira e igual, resto na origem, editável.
- Criação: "Criar a partir deste item" / "Criar em branco" com prévia bilíngue, dois comparáveis e campos sem referência marcados; salvar o modelo não dá o item. Manufatura (`lib/rules/crafting.dart`, `craft_dialog.dart`): talentos exigidos por sistema, CD, materiais e decisão do mestre visíveis; comando separado para fabricar uma unidade.
- Recompensas (`lib/rules/treasure.dart`, `reward_dialog.dart`): linha do sistema/nível com semente, cotas restantes por nível (`stash['treasure']`), raridades permitidas, prévia editável, confirmação única para o baú ou uma ficha.

### Baús no mapa e baú do viajante em espaços (10/12, 1.10.1.0)
- Objetos do mapa: `objectCatalog` em `lib/table/map_layers.dart` (`chest/scifi`, `chest/scifi_weapons`; texturas em `assets/objects/chest/`, com `_open` mostrada enquanto o baú está aberto). Novos objetos: só imagem + `ObjectDef`. O baú (`ChestObj`) fica em `TableMap.chests`, ocupa a casa (bloqueia passagem, exceto voo) e guarda itens, dinheiro, revisão e nome.
- Editor: camada Objetos com ferramenta "Objeto" e amostras; Editar abre o baú; Apagar remove.
- Mesa: mestre abre qualquer baú; jogador só com token seu corpo a corpo (qualquer casa de um token grande), também em combate. Contorno branco no selecionado. Interface: `lib/ui/items/chest_ui.dart` (16 espaços, 4 colunas).
- Operações dos baús usam o mesmo motor do baú do grupo (`StashPlace.chest`, opId idempotente, revisão por baú, conferência de alcance e de espaços no mestre). O mestre grava o mapa quando um baú muda (`touched` contém `chest`).
- Geradores do mestre: recompensa por nível (o diálogo de recompensa com destino fixo no baú, cortado nos espaços livres) e `lib/rules/chest_loot.dart` (valor médio 60–140%, compra até o orçamento, aleatório), todos com semente e prévia.
- Baú do viajante: grade de espaços como o inventário (`lib/ui/items/item_slot.dart` compartilhado); o mestre não gera mais itens nele, só distribui.
- Criação de ficha: o rascunho do modo catálogo não é mais apagado ao validar a etapa de magias; perícias/magias/escolhas que deixaram de existir saem da seleção ao trocar classe/ancestralidade.
- Seleção de jogos: `GameRepository.loadAll` lê os arquivos na tela, monta os sistemas num isolate e guarda cache por idioma (recarregar força); lista de campanhas lida num isolate.

## Decisões de design do José
- **Conhecimento único (José, 09/12):** Saber/Lore não se separa por especialidade. Toda origem de Saber (antecedente, talento, Saber à escolha, divindade) treina a perícia única **Conhecimento** (`lore`), com o maior grau entre as origens; não há mais campo de nome de Saber no assistente. Vale para PF2e e SF2e.
- **Versionamento X.Y.W.Z:** X é uma adição extrema (sistema ou jogo novo), Y uma adição grande, W uma adição notável e Z correção ou mudança pequena.
- O changelog lista sempre as principais adições primeiro.
- Todo texto novo existe em PT e no original EN.
- **Publicação:** o repositório no GitHub é público. Push e release são feitos pelo José.
- **Conteúdo dos sistemas:** só estrutura e textos próprios (SRD 5.1 CC-BY e ORC da Paizo). Nada é copiado dos PDFs. A 5e só tem conteúdo do SRD.
- Só o mestre importa imagens para tokens. Imagens que um jogador importa para a própria ficha vão para a campanha do mestre e aparecem para os dois.
- **Muros e portas:** uma casa coberta em 40% ou mais por muro fica sólida. Vidro bloqueia a passagem, mas deixa ver.
- **Quem passa por uma porta** depende da área dela em relação a uma casa:
  - 5%: criaturas minúsculas.
  - 10%: pequenas.
  - 20%: médias.
  - Grandes precisam de uma porta de 2 casas. Criaturas maiores não usam portas.
- Jogadores a 1 casa abrem e fecham portas, inclusive clicando na imagem da porta aberta.
- **Gerador de cidade:** não mura a borda, porque a muralha da vila fica além do mapa. O piso das casas é sempre de pedra ou de madeira.
- A grade continua sendo a estrutura do movimento dos tokens. As camadas desenhadas são livres, mas ficam dentro dela.
- Música por streaming (YouTube, Spotify) foi removida, porque exige navegador. Ficam arquivos e links diretos.
- Monstros do compêndio entram hostis, e os NPCs entram neutros.
- O desempenho é prioridade: evitar lag na mesa.
- As janelas de teste só são abertas quando o lote inteiro estiver pronto.
- **Relevo:** "Relevo atual" é opção do chão (o José pediu); rampas ficam numa camada separada. A parede de relevo fica na casa de baixo. O relevo só esconde a visão de quem está ao lado de um penhasco mais alto, e o alcance escondido é igual à diferença de altura. A ponte fica no nível das margens.
- **Mortes por queda:** só quando o mestre empurra. O jogador não entra sozinho no abismo nem em tile de morte. Criatura vai a 0 PV; personagem de jogador morre na hora.
- Seleção múltipla só pega tokens que não são de jogador e não usa hotbar.
- Modo de edição = editor de mapas aberto: o tempo para para todos.
- Régua: no computador, clicar e arrastar mede (ao soltar some) e um clique sem arrastar faz o ping; com Alt, o mesmo. No celular, toque A e toque B mede; dois toques no mesmo ponto fazem o ping. Alt segurado liga a régua. O mestre só vê seta de ping para fora da tela. A régua só mede (José). PF2e/SF2e: Caminhar sai do clique no contador de movimento da hotbar.
- **Fora da tela não desenha nem anima** (o José pediu): `view_cull.dart` (`TableViewport` = retângulo visível; `GatedTick` = batida que só corre com algo animado à vista). Líquidos e fundo de espaço usam isso; tokens fora da vista (com folga de 160 px) não são montados. O `ClockTick` para com a janela minimizada. A imagem do chão (TablePainter) continua inteira em cache, porque refazê-la a cada arrasto custaria mais.
- **Ícones (1.8):** sem diferença entre principal e auxiliar; combinar dois quando um não basta (ex.: Ataque Furtivo = ataque + esconder-se). Magias coloridas pelo tipo de dano principal; ações coloridas pelo efeito (vermelho ataque, azul recuperação...).
- **Movimentos especiais são ações que gastam movimento**, não ações do turno. Trocar de modo é ação livre e cada modo tem o seu limite por turno (José, 1.8.1).
- **Inventário (José, 1.8.1):** equipáveis nunca empilham; duas mãos aparece nas duas mãos e desequipar devolve um item; clique abre menu do item; arremessar custa 1 ação, ataque à distância com FOR, dano do item, item sempre gasto.
- Custos de ação aparecem como ícones, não por extenso.
- **Áreas (José, 1.8.1):** tudo que tem área usa a lógica do sopro: alcance e casas atingidas acesas na grade antes de confirmar.
- **Habilidades x ações (José, 1.8.1):** referência BG3. Toda habilidade fica na ficha; só ações escolhíveis vão para a hotbar. Classificação nos dados, nunca por palavras do texto. Passiva situacional fica na ficha e é confirmada na rolagem quando o VTT não sabe a condição. Habilidade com bônus permanente + ação = uma entrada na ficha e só a ação na hotbar. IDs estáveis ligam habilidade, ação e atalhos.
- Interpretações minhas (confirmar): o sopro da criatura de jogador (draconato) e habilidades de outras fichas sem dados continuam só na ficha até ganharem `grantedActions`; resistência 5e com 20/1 natural segue a regra já usada nas magias (20 = sucesso, 1 = falha).
- Interpretações minhas (confirmar): Descartar tira a pilha inteira (com confirmação; o "−" do cartão tira uma unidade); arremesso improvisado = 1d4 + FOR, alcance 6 m (5e) / 3 m (Paizo); só o mestre aumenta pilhas.
- **Habilidades:** formato "Nome, Passiva/Ativa/Reação/Extra, Condição, Efeito". Passivas mostram pop-up do que ativou e do que fez. RP só precisa de nome e descrição; vantagem em teste específico = RP. Reações só por gatilho.
- "Passada" do PF2e/SF2e se chama **Caminhar**.
- Interpretações minhas (confirmar): 2º ataque automático da 5e só com arma corpo a corpo na secundária; o ataque de oportunidade é resolvido logo depois do passo (o token já saiu).
- **Evolução de personagem (José):** o jogador escolhe cada talento, classe, subclasse e habilidade em ordem, porque uns dão ações e outros proficiências. Casters escolhem magias novas no level-up. Conjuradores de preparo trocam as preparadas à vontade em exploração; em turnos/combate fica travado.
- **Ancestralidades (José, 1.8.1):** IDs da planilha são os IDs internos; 5 ft = 1,5 m; raridade fica com o mestre (jogador não vê incomum/raro na criação; o mestre libera por ficha na aba Classe); heranças versáteis, Legacy e regras da PFS fora do escopo; não inventar regra, sinalizar ambiguidade.
- Interpretações minhas (confirmar): Passada Selvagem trata "mão livre" como requisito de uso; nome EN "Water Dweller" (Habitante das Águas) e "Slow Descent" (Descida Controlada) não verificados; frequência "por minuto" zera no descanso; magia inata usa a CD/ataque de conjuração da ficha.
- Cobertura no PF2e/SF2e só vale com a ação Pegar cobertura; sem linha livre do atirador não dá para pegar. Na 5e, criatura no caminho (do tamanho de quem atira ou maior) dá +2 automático.

- Itens (09/12, interpretações minhas a confirmar): baú se chama "Baú do grupo" (alternativa "Baú do viajante" nos textos); investido continua marcado ao transferir; sobrecarga avisa e não bloqueia; grupo menor que 4 reduz o dinheiro pela coluna de PJ extra; redução de dias extras da Manufatura é digitada pelo mestre; grau Paragon do SF2e continua "Paragão" (o pacote usa "Exemplar").

- Baús do mapa (10/12, pedido do José): mestre abre a qualquer momento, jogador só corpo a corpo; máximo 16 espaços; o mestre põe itens arrastando do compêndio ou escolhendo, e gera por nível, valor médio, compra a partir de um valor ou aleatório. O baú do viajante é o inventário compartilhado dos jogadores: o mestre não gera itens nele.

## Pendências
- **Builds iOS:** precisam de um Mac com Xcode; o PC de desenvolvimento é Windows (Linux e Android saem do container, Windows no PC).
- **Relevo em grade hexagonal:** ainda não desenha (só grade quadrada).
- **Pegar cobertura para criaturas do mestre:** por enquanto só na hotbar das fichas.
- **Objetos (baús, mesas):** baús já existem, mas ainda não contam como cobertura.
- **Voo por magias:** os modos vêm dos textos da ficha e de `effects.speeds`; falta as magias (ex.: Voo) criarem esse efeito sozinhas.
- **Editor de ações e habilidades:** a base (`action_template.dart`, `abilities.dart`) está pronta; falta a tela do editor e os gatilhos além do início de combate e da saída de alcance.
- **Ataque de oportunidade de criaturas no PF2e:** depende do texto "Reactive Strike/Attack of Opportunity" nas habilidades do bestiário.
- **PDFs em `Assets/PDFs`:** esperando o José dizer o que aproveitar deles (o TXT de magias do SF2e ainda não foi usado).
- **Tradução PT:** 5e completo nas magias e habilidades de classe; SF2e completo nas ações. Faltam classes e magias do PF2e, rulesReference dos três sistemas, e itens, criaturas e talentos (bem grandes).
- **Multiplayer pela internet:** ainda não foi testado entre duas casas diferentes.
- **Ações de habilidade sem dados:** só 37 habilidades de classe da 5e, 8 do PF2e/SF2e e os 51 sopros do bestiário 5e têm `grantedActions`. As criaturas do PF2e/SF2e não têm texto nas habilidades, então ainda não ganharam ações. Não achei no SRD uma habilidade própria de "vantagem no próximo teste"; o mecanismo (`until: nextRoll`) está pronto e testado.
- **Limites conhecidos do combate:** vantagem e desvantagem fora do ataque com alvo; magias em círculo maior usam o dano base.
- **Linux com NVIDIA em Wayland:** o quadro sai deslocado. O contorno é abrir o app pela Steam, como jogo não Steam (está no README).
- **Catálogos SF2e, lacunas:** falhas voluntárias desligadas (texto do Player Core não verificado); posto da CD de classe sem campo na ficha; aumentos de proficiência específicos de armas de fogo ficam manuais; traços/grupo/tipo de dano da arma do Solarian ainda sem escolha própria; idiomas em texto livre; só Pharasma vem como divindade (as outras o mestre digita); campanha de sistema personalizado ainda usa as regras atuais (não o snapshot); o save guarda o sistema inteiro (~3,4 MB).
- **Catálogos PF2e, decisões do mestre/motor:** Invocar Sangue Ancestral: o catálogo dá +1 só em salvamentos contra efeitos mágicos, a implementação antiga dá +1 em todos os salvamentos até o fim do turno (decidir qual vale); 4.824 regras ficam manuais; 36 concessões com alvo dinâmico (`{item|...}`) não resolvidas; chaves de regra desconhecidas: DexterityModifierCap, CraftingAbility, SpecialStatistic; 64 termos da tradução com formas diferentes esperam escolha do José.
- **Catálogos bilíngues:** revisão editorial linha a linha pendente (8.172 campos automáticos, segundo o autor; ex.: "Penas de ancestralidade padronizadas" por "Talentos ancestrais padronizados"). Regenerar tudo pelo `import_foundry_catalogs.py` do autor exige os catálogos consolidados SF2e 1.7.2 de classes e antecedentes (os daqui são de outro formato/revisão). Religious Talisman (SF2e) passou do nível 7 para o 1, como no Foundry 1.7.2. A camada importada do SF2e tem 2,5 MB (400 KB são as heranças versáteis repetidas nas 60 ancestralidades). Os parâmetros padronizados são só exibidos; a escolha de perícia/magia que eles definem ainda é feita pelo jogador/mestre.
- **Ancestralidades, partes sem sistema por trás (ficam como texto/nota):** sucesso→crítico em salvamentos, dano situacional, movimento forçado, terreno por tipo, CD de dano persistente/fumaça, dureza de objetos, efeitos de especialização crítica, dano de queda, respiração/afogamento, rituais, filtro de armas incomuns de anão, gatilho de iniciativa do Corra!, grupos de bomba/arma de fogo quase vazios, redução de penalidade de deslocamento (fora a de armadura). Próximas ancestralidades: só planilha + overlay.
- **Itens dos catálogos:** 1.650 itens com efeitos (regras do Foundry) marcados como manuais (1.430 PF2e, 220 SF2e); 14 conflitos de ID no PF2e (IDs genéricos antigos, ex.: `acid_flask` x Lesser) e 1 no SF2e (`mobility_enhancer`); 6 + 8 conflitos de preço guardados em `priceFoundry`. Tudo listado em `tools/items_import/relatorio_<s>.json`.
- **Tradução das descrições de itens:** feita por agentes, sem revisão humana. Lore nos textos virou "Conhecimento de X"; alguns nomes de magia fora do glossário foram traduzidos livremente (ex.: Impending Doom = Perdição Iminente); restos "|options:area-damage" do Foundry aparecem em poucos textos.
