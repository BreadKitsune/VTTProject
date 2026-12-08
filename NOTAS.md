# Notas do projeto

Hub bizarro de Tabuleiros Virtuais de Augusto: um VTT em Flutter para RPGs (D&D 5e, Pathfinder 2e, Starfinder 2e) e, depois, wargames. Este arquivo resume o que já está pronto, as decisões de design do José e o que está pendente. Ele é atualizado a cada mudança relevante.

Versão atual: **1.9.0.0** (em teste, não publicada). A 1.8.1.0 foi entregue para teste e não publicada; os comandos de publicação da 1.8.0.0 foram entregues ao José em 2026-12-06.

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
- **Habilidade x ação (1.9, `ability_actions.dart`):** a ficha guarda todas as habilidades; a hotbar mostra só `grantedActions` (lista de ações com `id`, `cost` e, conforme o tipo: `effects` + `until` (`nextRoll`/`nextTurn`), `selfHeal`, `gainActions`, `replaces`, ou mira `check: save`, `shape` cone/line/sphere, `size`, `range`, `saveAttribute`, `dc` (número, `spell` ou `{attribute}`), `damage`, `halfOnSave`, `onFail`, `recharge`). Benefício só numa situação = `situational` (perguntado na rolagem). Chave do atalho: `act:<habilidade>/<ação>`. Talentos Paizo com custo no campo `actions` viram ação sozinhos (menos reações).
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

## Decisões de design do José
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
- **Áreas (José, 1.9):** tudo que tem área usa a lógica do sopro: alcance e casas atingidas acesas na grade antes de confirmar.
- **Habilidades x ações (José, 1.9):** referência BG3. Toda habilidade fica na ficha; só ações escolhíveis vão para a hotbar. Classificação nos dados, nunca por palavras do texto. Passiva situacional fica na ficha e é confirmada na rolagem quando o VTT não sabe a condição. Habilidade com bônus permanente + ação = uma entrada na ficha e só a ação na hotbar. IDs estáveis ligam habilidade, ação e atalhos.
- Interpretações minhas (confirmar): o sopro da criatura de jogador (draconato) e habilidades de outras fichas sem dados continuam só na ficha até ganharem `grantedActions`; resistência 5e com 20/1 natural segue a regra já usada nas magias (20 = sucesso, 1 = falha).
- Interpretações minhas (confirmar): Descartar tira a pilha inteira (com confirmação; o "−" do cartão tira uma unidade); arremesso improvisado = 1d4 + FOR, alcance 6 m (5e) / 3 m (Paizo); só o mestre aumenta pilhas.
- **Habilidades:** formato "Nome, Passiva/Ativa/Reação/Extra, Condição, Efeito". Passivas mostram pop-up do que ativou e do que fez. RP só precisa de nome e descrição; vantagem em teste específico = RP. Reações só por gatilho.
- "Passada" do PF2e/SF2e se chama **Caminhar**.
- Interpretações minhas (confirmar): 2º ataque automático da 5e só com arma corpo a corpo na secundária; o ataque de oportunidade é resolvido logo depois do passo (o token já saiu).
- **Evolução de personagem (José):** o jogador escolhe cada talento, classe, subclasse e habilidade em ordem, porque uns dão ações e outros proficiências. Casters escolhem magias novas no level-up. Conjuradores de preparo trocam as preparadas à vontade em exploração; em turnos/combate fica travado.
- Cobertura no PF2e/SF2e só vale com a ação Pegar cobertura; sem linha livre do atirador não dá para pegar. Na 5e, criatura no caminho (do tamanho de quem atira ou maior) dá +2 automático.

## Pendências
- **Relevo em grade hexagonal:** ainda não desenha (só grade quadrada).
- **Pegar cobertura para criaturas do mestre:** por enquanto só na hotbar das fichas.
- **Objetos (baús, mesas):** vão contar como cobertura completa quando existirem.
- **Voo por magias:** os modos vêm dos textos da ficha e de `effects.speeds`; falta as magias (ex.: Voo) criarem esse efeito sozinhas.
- **Editor de ações e habilidades:** a base (`action_template.dart`, `abilities.dart`) está pronta; falta a tela do editor e os gatilhos além do início de combate e da saída de alcance.
- **Ataque de oportunidade de criaturas no PF2e:** depende do texto "Reactive Strike/Attack of Opportunity" nas habilidades do bestiário.
- **PDFs em `Assets/PDFs`:** esperando o José dizer o que aproveitar deles (o TXT de magias do SF2e ainda não foi usado).
- **Tradução PT:** 5e completo nas magias e habilidades de classe; SF2e completo nas ações. Faltam classes e magias do PF2e, rulesReference dos três sistemas, e itens, criaturas e talentos (bem grandes).
- **Multiplayer pela internet:** ainda não foi testado entre duas casas diferentes.
- **Ações de habilidade sem dados:** só 37 habilidades de classe da 5e, 8 do PF2e/SF2e e os 51 sopros do bestiário 5e têm `grantedActions`. As criaturas do PF2e/SF2e não têm texto nas habilidades, então ainda não ganharam ações. Não achei no SRD uma habilidade própria de "vantagem no próximo teste"; o mecanismo (`until: nextRoll`) está pronto e testado.
- **Limites conhecidos do combate:** vantagem e desvantagem fora do ataque com alvo; magias em círculo maior usam o dano base.
- **Linux com NVIDIA em Wayland:** o quadro sai deslocado. O contorno é abrir o app pela Steam, como jogo não Steam (está no README).
