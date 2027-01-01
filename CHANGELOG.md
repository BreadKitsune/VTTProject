# Changelog

## 1.13.4.2

### Multiplayer mais estável
- **Conexão direta por mais caminhos:** o mestre e o jogador descobrem o próprio endereço público por 5 servidores STUN gratuitos (Google, Cloudflare, Twilio, Nextcloud) e tentam a conexão direta por IPv4 além do IPv6. Se a direta não sair, segue pelo relay.
- **Relay por dois servidores ao mesmo tempo:** a conexão pela internet usa dois servidores públicos de uma vez (EMQX, HiveMQ, Mosquitto e EMQX CN). Se um cair, a partida continua pelo outro e o app reconecta o que caiu sozinho.
- **Correções:** a confirmação de entrada perdida faz o mestre responder de novo (antes a entrada podia travar), e uma queda de servidor no meio do envio não derruba mais o app.

### Idioma e magias
- **Uma opção de idioma só:** o idioma do app vale também para os textos dos sistemas (magias, talentos, itens, bestiário), dentro e fora do jogo. Em inglês, tudo aparece no original (ex.: Charm); em português, traduzido (Encantar).
- **Descrição completa das magias:** ao abrir uma magia, aparece o texto inteiro do livro (629 magias do PF2e e 495 do SF2e), com sucesso/falha, gatilhos e intensificações. Em português, o texto completo, a descrição curta e o alvo de todas as magias e habilidades de foco (PF2e e SF2e) aparecem traduzidos, com distâncias em metros.
- **Graus de sucesso em blocos:** no texto completo, Sucesso Crítico e Sucesso aparecem em blocos verdes e Falha e Falha Crítica em blocos vermelhos; clique para abrir o que acontece. As 5 magias do SF2e que não têm texto no Foundry (as quatro de nave e Junk Form) usam o texto do próprio app, então nenhuma magia fica sem descrição completa.
- **Traços de magia traduzidos e clicáveis:** os traços (Concentração, Manuseio, Convocação, Maldição...) aparecem no idioma escolhido, e o clique abre a descrição completa do traço (texto do Foundry/Archive of Nethys). O compêndio de regras ganhou a seção "Traços de magia" com todos eles (77 no PF2e, 65 no SF2e). O alcance e a área da magia aparecem em metros no português.
- **"No VTT":** cada magia diz o que o VTT faz sozinho com ela (rola ataque, pede salvaguarda, aplica dano ou cura, desenha a área, invoca, transforma, disfarça, aumenta o dano no grau maior) ou avisa que é só de narração.
- **Magias de cura no VTT:** Cura, Dano, Acalmar, Sopro de Vida, Curar Animal, Curar Companheiro, Névoa Calmante e Infusão (SF2e) agora rolam e aplicam a cura no alvo escolhido, e quem conjura pode se curar. Cura e Névoa Calmante ferem mortos-vivos, e Dano fere os vivos, com salvaguarda básica de Fortitude. A cura sobe com o grau, e as habilidades de foco são conjuradas no grau de metade do nível (arredondado para cima), como manda a regra.
- **Alvos inválidos marcados com X:** magias que só servem para certos alvos (Curar Animal só em animal vivo, Cura não funciona em constructos, magias de tecnologia só em alvos com o traço tecnológico...) mostram um X vermelho sobre os tokens que não podem ser alvo durante a mira; clicar neles avisa e não conjura. Na área, eles ficam de fora.
- **Magias marcadas na ficha:** na aba Ações, a lista "Ações e ataques" mostra uma varinha antes do nome de cada magia e uma estrela antes de cada habilidade (classe, ancestralidade, talento, forma), para separar dos ataques e ações. Golpes desarmados vindos de talentos e ancestralidades (ex.: Claw das Garras Retráteis) agora aparecem com o nome do ataque traduzido (Garra, Bico, Chifres, Ferrão, Tentáculo...), separados do Punho.
- **Talentos concedidos na ficha:** talentos dados pela classe, ancestralidade ou outro talento (ex.: Empatia Animal ou Empatia Vegetal pela Voz da Natureza do druida, e os talentos iniciais das outras classes) aparecem em "Talentos escolhidos" e em "Talentos de classe", com "concedido por ...". A lista ganhou busca pelo nome e filtros por tipo (Ancestralidade, Classe, Perícia, Geral, Outros e Concedidos), cada um com a contagem.
- **Tabelas de classe legíveis:** a nota de rodapé ("* ...") e o título ("Grau de magia") saem da grade e quebram linha na largura da tela, então a primeira coluna não estica mais e empurra as outras para fora. Colunas de texto (Habilidades de classe) quebram linha; tabelas só de números que não cabem no celular rolam para o lado, com a barra visível. Cabeçalho destacado e linhas alternadas.
- **Proficiências atuais (PF2e e SF2e):** a seção "Armadura e ajustes" virou "Proficiências atuais". Ela mostra o grau e o bônus em cada categoria de armadura (marcando a que está vestida) e de arma, as armas avulsas da classe, magia e CD de classe, tudo calculado pela classe e pelo nível. Um toque abre como a proficiência funciona nos dois sistemas. Os campos à mão ficaram em "Ajustes manuais", recolhidos.
- **Idiomas por seleção:** na criação e na aba RP, os idiomas são escolhidos numa lista com busca (80 do PF2e, 84 do SF2e, em português), com os sugeridos pela ancestralidade primeiro. Os da ancestralidade aparecem com cadeado. A aba RP mostra os idiomas falados; o jogador só vê, e o mestre pode mudar.

### Compêndio de magias, ícones e ficha em PDF
- **Compêndio de magias na barra lateral (PF2e e SF2e):** todos na mesa podem buscar pelo nome (português ou inglês), traço ou alvo e filtrar por tipo (magias ou de foco), grau, tradição, raridade e traço. Um toque abre a magia completa. No celular, os filtros ficam recolhidos.
- **Ícones de tradição mágica e de tipo de criatura:** arcana, divina, ocultista e primal aparecem nos traços e numa linha "Tradições" nos detalhes da magia, no compêndio e nas magias inatas da ficha. Os tipos de criatura (morto-vivo, dragão, constructo, tecnológico...) aparecem nos traços, na lista e na ficha do bestiário, como os ícones de dano.
- **Selo de jogador na cor do jogador:** o selo com bonequinho no canto do token de jogador agora usa a cor que o dono escolheu no perfil do multiplayer (todos veem a mesma cor). Sem perfil ou sem cor, continua azul.
- **Habilidades de classe em português:** as ações que classes, talentos, antecedentes e ancestralidades concedem (ex.: Drenar Item Vinculado do mago, Fúria do bárbaro, Golpe Mágico do magus, Liderar pelo Exemplo do enviado) tinham 724 linhas em inglês: 538 no PF2e e 186 no SF2e. Todas foram traduzidas, e as ações de classe passam pela tradução também na hotbar.
- **Dado RGB:** novo estilo nas configurações de dado. O interior e a aresta giram pelo arco-íris sem parar, e o número fica sempre na cor oposta à do interior, para dar para ler.
- **Ícones das invocações:** 140 imagens novas de token para invocações e companheiros. Elas também valem para as criaturas parecidas do bestiário: 277 do PF2e e 41 do SF2e (ex.: lobo, elementais, besouros, zumbis espaciais). Ficam na galeria do criador de NPC, no grupo "Invocações e companheiros".
- **Invocação onde você escolher:** invocar criatura ou companheiro mostra o alcance e um quadrado do tamanho da criatura. O primeiro clique posiciona e o segundo confirma. Se a casa estiver ocupada quando o mestre receber, a criatura vai para a casa livre mais perto, como antes. Funciona no multiplayer, porque a casa vai junto do pedido.
- **Kit inicial com munição:** flechas, virotes e balas de funda tinham saído do catálogo quando a munição virou por família, e os kits que dependiam delas vinham sem munição. Eram 9 classes do PF2e: patrulheiro, alquimista, bardo, investigador, oráculo, feiticeiro, espadachim, bruxa e mago. O kit agora compra a munição comum da família da arma. As classes com kit montado pelo VTT (ex.: animista com besta pesada) também ganham munição.
- **Antecedentes com filtro de atributo:** a busca por nome e os novos chips de atributo ficam sempre no topo da lista (a lista rola sozinha). Os chips mostram só antecedentes cujo aumento fixo inclui um dos atributos marcados. Um seletor de perícia mostra só quem treina a perícia escolhida (ou um Conhecimento). Cada nome aparece em destaque, com uma frase curta sobre o antecedente e os atributos que ele dá (ex.: "Destreza ou Inteligência").
- **Ações que trocam de lugar na hotbar:** caído, Caminhar vira Rastejar e Deitar vira Levantar-se, no mesmo lugar, e Passo e Saltar somem. Escondido, Caminhar vira Esgueirar-se (metade do Deslocamento, continua escondido) e Esconder-se vira Revelar-se. Fora do modo escondido, Esgueirar-se não aparece.
- **Magias simples causam dano no VTT:** Arco Elétrico, Atordoar, Lança Divina, Rajada de Vento, Garra Dilacerante e Pedra Arremessada (foco) ganharam o dano que faltava, com intensificação. 30 magias (16 do PF2e e 14 do SF2e) cuja salvaguarda era básica no texto, mas não nos dados, agora dão metade do dano no sucesso (ex.: Atordoar, Queimadura de Gelo, Relâmpago em Cadeia).
- **Hotbar do Pathfinder:** a barra de rolagem embaixo dos grupos ficou vermelha (cor das varas do pergaminho), em vez de branca sobre o papel.
- **Classes com ícones na criação:** no PF2e e no SF2e, a etapa de classe virou uma grade com o ícone de cada classe e o nome embaixo. Tocar numa classe mostra um resumo (o que ela faz, atributo favorecido e PV) e o botão Continuar. Ele abre a tela completa da classe com a subclasse e o atributo, e "Escolher outra classe" volta para a grade.
- **Seleção de talentos:** filtros numa linha de chips, com o novo "Só os que posso escolher" ligado por padrão. Ele esconde talentos de outra herança, sem pré-requisito, já escolhidos ou travados pelo mestre (desligado, eles aparecem bloqueados e com o motivo). Pré-requisitos em texto que citam heranças ("irongut goblin or razortooth goblin heritage") agora conferem a herança da ficha e os talentos citados. Dedicações e talentos de arquétipo só aparecem no espaço de talento de classe ou de perícia, pela chave de arquétipos, e nunca no de ancestralidade nem em "todos os tipos".
- **Correção (zoom):** ao ampliar ou afastar a vista, os tokens pareciam andar e voltar. Quando um token saía da vista, os outros herdavam a animação dele. Agora cada token tem a própria animação, que só roda quando ele muda de casa. Um token que anda para fora da vista termina a animação antes de sumir.
- **Tradição elemental:** nome traduzido (antes aparecia a chave "npcSpell.trad.elemental") e ícone próprio.
- **Correção:** o retrato da hotbar de criaturas e invocações mostrava só o nível (ex.: "-1") em vez da arte do bestiário que o token usa.
- **Trocar magias conhecidas (só o mestre):** na aba de magias, ao lado de Adicionar magia, o mestre tem "Trocar magias conhecidas". Abre a lista com busca, por círculo (truques incluídos), com as magias da ficha e as da tradição até o maior círculo dela, e mostra quantas há agora e quantas havia em cada círculo para trocar uma por uma. As de foco e as personalizadas ficam. Como é regra da casa, os jogadores não veem o botão.
- **Magias de vários alvos:** magias como Arco Elétrico (2 alvos), Medo elevado (5) e dezenas de outras do PF2e e do SF2e mostram no topo da mesa "Alvos selecionados: x/N". Cada clique marca um alvo (clicar de novo desmarca), e Confirmar lança. Na Rajada de Força, cada ação vira um fragmento (mais um por ação a cada 2 graus), o mesmo alvo pode ser escolhido de novo (aparece ×2) e o dano dos fragmentos no mesmo alvo é somado antes das resistências, como manda a regra.
- **Imagem do token por forma:** quem tem Mudar de Forma (kitsune, tanuki...) toca na imagem do token da ficha e escolhe uma imagem para a forma natural e uma para cada forma alternativa. Forma sem imagem usa a arte padrão do VTT (animal do bestiário ou arte da ancestralidade). Vai junto no multiplayer, como a imagem do token.
- **Compêndio de regras:** nova seção "Atitudes dos PdMs" (PF2e e SF2e), com Prestativo, Amistoso, Indiferente, Inamistoso e Hostil em detalhe, um exemplo de cada e como mudar atitudes (Causar Boa Impressão, Pedido e Coagir).
- **Compêndio de magias:** cada magia da lista mostra o ícone dela (o mesmo da hotbar) e o grau vem antes do nome, como "[1] Dreno Mental" (truques com "[T]").
- **Companheiros em português:** os 113 companheiros (animais do PF2e e do SF2e e os chassis do drone) têm nome, descrição, benefício de apoio e manobra traduzidos, e a ficha, a escolha e a criação mostram ataques, dano, tamanho e sentidos no idioma escolhido, com o deslocamento em metros. Na criação do PF2e e do SF2e, quem ganha drone ou companhia animal (pela subclasse ou por um talento) escolhe o companheiro na etapa de talentos.
- **Membros do corpo (regra de casa):** os nomes por extenso deram lugar aos ícones de cada parte, montados como um corpo. A cor vai do verde ao vermelho conforme os PV do membro e fica preta quando ele está quebrado ou decepado. Tocar numa parte mostra o nome, os PV, a chance de ser acertada e o dano mínimo para chegar até ela; o mestre restaura o membro dali.
- **Exportar a ficha para o PDF oficial (PF2e e SF2e):** no menu da ficha (lista de fichas e Editor de fichas), "Exportar para o PDF da ficha" gera a ficha oficial do Starfinder 2e com os campos preenchidos: atributos, CA, salvaguardas, PV, perícias com os graus marcados, Percepção, idiomas, deslocamento, golpes, proficiências, CD de classe, talentos e habilidades por nível, inventário, Volume, créditos, ações e reações, magias, espaços por grau e magias inatas. No SF2e o PDF continua editável. A ficha do PF2e Remaster não tem campos, então as informações são escritas por cima da página, cada uma no seu lugar (com moedas PC/PP/PO/PL e armas junto dos itens vestidos).
- **Graus de proficiência corrigidos:** as habilidades de classe agora sobem os graus que os livros mandam (magia de especialista a lendário, armas e armaduras de especialista). Mudaram Bardo, Comandante, Druida, Guardião, Cinético, Magus, Necromante, Oráculo, Psíquico, Patrulheiro, Ladino, Runesmith, Feiticeiro, Invocador, Espadachim, Taumaturgo, Bruxa e Mago no PF2e, e o Operativo no SF2e. Fichas existentes se atualizam ao abrir.
- **Correção:** abrir os detalhes de algumas magias (ex.: Curar) travava a janela.

### Régua e barra lateral
- **Opção da régua (PC):** "Só tecla de atalho" (padrão: segure Alt), "Desligada" ou "Ligada" (botão na barra lateral, como antes). Correção: a régua não fica mais presa quando o Alt "gruda" (AltGr, trocar de janela).
- **Ícone ativo piscando:** o que estiver ativo na barra lateral (régua, peão, filtro, painéis, trapaças) pisca devagar.

### Fichas
- **Mestre edita o XP:** novo botão "Editar XP" na ficha (ao lado do +XP) para digitar o total certo quando o XP for entregue errado, e um botão para tirar um Marco entregue por engano. Editar não baixa o nível; para isso existe o Resetar Nível.

### Chat
- **Chat fixo no canto inferior direito** de todos os jogos, sempre aberto no PC, para mestre e jogadores digitarem na partida. Com o painel de dados aberto, o chat fica embaixo dele e o histórico de rolagens encolhe para caber. No celular, abre por um botão. Ações, magias e avisos vão para o chat; o histórico de rolagens fica só com as rolagens de dados.
- **Chat e rolagens são da sessão:** ficam num arquivo temporário e começam vazios toda vez que o jogo é aberto, sem encher o save.

## 1.13.4.0

### Ações das subraças e subclasses
- **Ações "sem definição" agora funcionam:** as 131 ações que heranças, talentos e habilidades de classe do PF2e e do SF2e concedem (ex.: Veneno Anadi, Mira do Autômato, Brilho Ofuscante) aparecem com nome, custo, frequência e texto completo na ficha. As que custam ações vão para a hotbar; reações e passivas ficam na ficha para ler. Na criação do personagem, a concessão aparece como "Ação: nome", com o texto ao passar o mouse.

- **Habilidades de ancestralidade em português:** 298 textos que ainda apareciam em inglês no PF2e e no SF2e (ex.: Asas do strix, Núcleo de Autômato, Benefícios Básicos de Morto-Vivo, Cápsula Viva) agora aparecem traduzidos na criação, na ficha e na hotbar.
- **Mudar de Forma (kitsune, tanuki, yaoguai...):** nova ação "Mudar de Forma" (1 ação) na hotbar. Ela oferece as formas da ancestralidade (ex.: kitsune sem cauda, raposa) e a forma natural, e troca a arte do token. As formas saíram das "Escolhas" da criação, onde não faziam nada.
- **Truques de talento com "escolha A, B ou C":** talentos como Familiaridade com Magias Kitsune agora pedem qual truque você quer (aparece na etapa de talentos da criação e na ficha) e ele vai para as magias inatas e a hotbar. Antes davam todos de uma vez, ou nenhum quando a magia tinha nome antigo (ex.: Ghost Sound, agora Ilusão Sonora/Figment).
- **Talento na criação mostra o texto inteiro**, não só a primeira frase. Regras que o mestre aplica deixaram de aparecer como código (ex.: "ActiveEffectLike" virou "Habilidades de familiar por dia: 2"), e o Orbe Estelar do kitsune libera o familiar na ficha.
- **Magias na exploração:** em vez de sumirem, as magias aparecem numa seção "Magias" própria da hotbar no modo exploração, com os truques junto (truques, depois por grau, foco e inatas). A aba "Magias" mostra a mesma lista em qualquer modo.
- **Correção: hotbar travava ao ter "Invocar" ou forma ativa.** O ícone das ações Invocar familiar/companhia/drone, Dispensar forma, Desfazer disfarce e Mudar de Forma procurava uma ação que não existe e derrubava a hotbar inteira, bloqueando todas as ações. Agora cada uma tem ícone próprio.
- **Tempo das invocações:** o selo dourado em cima do token invocado (e de quem está em forma com duração) mostra as rodadas que faltam, como a contagem do movimento. Na exploração as invocações não acabam mais por tempo; a contagem só corre nos modos por turnos e combate.
- **Transferir Vitalidade (Místico do SF2e):** nova ação especial na hotbar. Ela mostra a Rede de Vitalidade (6 + 4 PV por nível), deixa escolher você ou um aliado no mapa e a quantidade (até 10, +10 no 5º, 10º, 15º e 20º) e cura pelo caminho normal da mesa (funciona para jogador e mestre). A rede recarrega 4/6/8 PV no começo de cada turno em combate e enche ao Refocar. As alterações de conexão nessa ação deixaram de aparecer como código na criação.
- **Queda pela ancestralidade:** as asas do strix e do dragonete anulam o dano de queda, e Cair de Pé (ex.: felinídeo) corta o dano pela metade e não deixa Caído. O registro diz qual habilidade valeu.

### Magias em grau maior
- **Conjurar acima do grau:** 393 magias (PF2e e SF2e) melhoram o dano ou a cura ao serem conjuradas num grau maior (ex.: Bola de Fogo +2d6 por grau). A hotbar e o botão de conjurar da ficha usam o grau escolhido.
- **Opção do jogo "Perguntar o grau ao conjurar":** ligada, abre um seletor no centro da tela com os graus que ainda têm espaço. Desligada (padrão), usa o menor grau possível.

### Celular
- **Token em branco:** no celular, abre em tela cheia. Deitado, fica em duas colunas (forma e tamanho de um lado, cores e imagem do outro), com Confirmar no topo; o seletor de cores não fica mais amassado.
- **Janelas que estouravam a tela:** mais 20 janelas pequenas passam a rolar quando não cabem (no PC, nada muda).

### Disfarces, transformações e invocações
- **Seletor no centro da tela:** botões redondos com imagem, em dois arcos, com setas, busca pelo nome e descrição (no celular, o primeiro toque mostra e o segundo escolhe). Usado no grau da magia, no disfarce, nas formas, nas invocações e nos companheiros.
- **Disfarce (Disfarce Ilusório, Manto do Enganador, Forma Humanoide):** escolhe uma das ancestralidades que têm imagem. O token mostra a imagem dela e uma máscara, e a hotbar ganha "Desfazer disfarce" (ação livre). Visão verdadeira desfaz o disfarce, como antes.
- **Transformações (Forma Animal, de Inseto, Aérea, de Dinossauro, Elemental, de Planta, de Dragão, Monstruosa, Forma Indomada e outras):** escolhe uma criatura do bestiário com os traços da magia e nível de acordo com o grau. O token usa a imagem e o tamanho da forma, a ficha mostra um quadro com a forma e as rodadas, e a hotbar troca armas e magias pelos golpes e habilidades da criatura. A CA é a da forma ou a sua, a maior; os PV continuam os seus. Volta no fim da duração, com "Dispensar forma" (1 ação) ou ao cair a 0 PV.
- **Invocações (Invocar Animal, Constructo, Fada, Elemental, Morto-vivo, Dragão, Robô e as outras):** escolhe a criatura (nível pela tabela de invocação do grau) e ela aparece num espaço livre a até 9 m de quem invocou. O jogador move o próprio token e o da invocação, e a hotbar da invocação aparece ao selecioná-la. Ela não entra na iniciativa: age no turno de quem invocou, com até 2 ações, e cada ação dela gasta uma de quem invocou. Dura 1 minuto (10 rodadas); invocar de novo pela mesma magia dispensa a anterior; "Dispensar invocação" fica na hotbar dela. As magias de invocação continuam na parte de magias, com o nome da magia.
- **Familiar, companhia animal e drone:** a aba de classe mostra os companheiros que a ficha permite (pelos talentos e habilidades: Familiar, Animal Companion, ordem animal, drone do Mecânico), com escolha da criatura no seletor, nome, PV, CA, salvaguardas e golpes. O familiar segue a regra (PV 5 por nível, CA e salvaguardas do mestre). Na hotbar, cada um tem a sua ação especial: "Invocar familiar", "Invocar companhia animal", "Invocar drone".
- **Multiplayer:** a forma vai na ficha; a invocação é criada pelo mestre a pedido do jogador (como soltar um item), e o mestre confere o dono. O movimento do token invocado segue o mesmo caminho do token do jogador.

- Iniciar jogo no celular deitado: os cartões Criar e Carregar mesa ganharam o formato de duas teclas Enter viradas uma para a outra, com o Jogo rápido no vão de baixo, no meio (sem rolar a tela).

### Drone e companhia animal pelas regras
- **Mecânico com exocórtex Drone:** na criação, logo abaixo da subclasse, escolhe o chassis do drone (Ágil, Imitador, Poderoso, Vigilância ou Tanque). A ordem Animal do druida escolhe o animal do mesmo jeito.
- **Números pela regra do companheiro:** PV, CA, salvaguardas, Percepção e golpes saem do chassis ou do animal e acompanham o nível da ficha. O talento de companheiro maduro ou de drone tático aumenta o tamanho, dobra os dados e soma +1 nos atributos. A aba de classe mostra o benefício de apoio.
- **Invocar drone:** com o drone escolhido, a hotbar ganha "Invocar drone", que põe o token ao lado do Mecânico com os números atuais.
- **Dados oficiais:** 5 chassis de drone (Tech Core), 4 animais do SF2e e 104 do PF2e.

### Jogo rápido: Editor de fichas
- **Iniciar jogo → Jogo rápido → Editor de fichas:** escolhe um dos sistemas instalados e abre uma lista de fichas como a da barra lateral, sem mesa. Cria personagens pelo assistente, abre a ficha completa (as ações aparecem para leitura, para mesa física), sobe de nível pelo assistente de nível, exporta, importa (ficha do Hub ou do Pathbuilder) e apaga. As fichas ficam em Documentos/HubAugusto/sheets/<sistema>.

## 1.13.3.0

### Celular
- **Mesa em tela cheia:** sem o cabeçalho da campanha, do modo da mesa e do nome do mapa. Uma engrenagem no canto abre e fecha a barra lateral, que agora traz a campanha, o modo da mesa, salvar e a sala.
- **Toque na mesa:** o token só se arrasta depois de selecionado (um toque seleciona). A tela só se move com dois dedos (pinça continua aproximando e afastando), e há botões de aproximar e afastar ao lado do centralizar.
- **Hotbar:** fica por cima da mesa, um pouco transparente, e some enquanto se escolhe o alvo de um ataque, habilidade ou magia. Segurar o relógio (ou tocar no botão do modo) abre os modos de movimento em botões redondos no meio da tela.
- **Ficha:** abas com ícones (o nome aparece ao segurar), nome do personagem numa linha só e CA e nível embaixo dele, menos espaço nas bordas.
- **Tamanho:** a interface começa em 85% no celular (ajustável em Configurações) e os botões e campos ficam compactos.
- **Telas que estouravam:** perfil com o teclado aberto (agora rola), aviso "Aguardando o mestre..." (texto em cima, botões embaixo), Novo personagem em tela cheia com as etapas numa linha que rola de lado, e a lista de fichas com mais espaço para o nome e o jogador ("Abrir" foi para o menu ⋮).
- **Colocar no grid:** o mestre tem um peão ao lado dos três pontos de cada ficha e de cada monstro do bestiário. Tocar no peão (ou no peão do token em branco, na barra lateral) fecha o painel e o próximo toque no mapa põe o token ali; um aviso no alto permite cancelar. Também dá para arrastar o peão até o mapa.
- **Giro da tela (Configurações do hub):** Travar em paisagem (padrão: tudo em paisagem, fichas e listas em tela cheia), Automático (como antes: a mesa deitada e fichas e listas giram para em pé) ou Manual (todo o VTT acompanha o celular). Em pé, a faixa da campanha passa o modo da mesa para uma segunda linha.
- **Aviso de erro:** no alto, ao lado da engrenagem (embaixo cobria a hotbar).

### Multiplayer (todas as versões: Windows, Linux e Android)
- **Ping menor:** cada comando sai na hora. O jogador manda o pacote e o PC do mestre confirma o recebimento, e as mudanças do mestre também saem na hora para todos (antes esperavam até 2,5 s).
- **Verificação a cada 1 s como reforço:** o jogador reenvia o que o mestre ainda não confirmou (sem aplicar duas vezes, e um comando atrasado não desfaz um mais novo), e o mestre manda a impressão de cada parte da mesa para o jogador pedir de novo o que não bater.

### Correções
- "Usar ficha anterior" dava erro (lista do cache não podia ser ordenada).
- Celular sem IPv6 (comum no 4G) registrava erro de rede a cada 90 s ao tentar a conexão direta. Agora o IPv6 só é tentado quando o aparelho tem endereço IPv6 global.

## 1.13.2.0

### Principais adições
- **Munição em todas as armas à distância:** arcos, bestas, fundas, armas de fogo e armas de energia do catálogo usam munição sempre. Sem munição na mochila, a arma fica vazia (antes atirava sem contar).
- **Deslocamento na ficha:** clicar mostra todos os tipos de movimento do personagem (andar, voo, natação, escalada, escavação).
- **Escalada automática:** não é mais um botão. Quem tem deslocamento de escalada sobe os desníveis andando, e cada nível subido custa 1,5 m a mais; quem não tem precisa de rampa.
- **Ler anotações:** o menu do item de leitura tem "Ler", e a anotação dada pela biblioteca da mesa chega com as páginas (as que já tinham perdido recuperam do modelo).
- **Ícones novos de combate:** Verificar munição tem ícone próprio (medieval no Pathfinder, sci-fi no Starfinder), e o ataque à distância do Starfinder usa o ícone sci-fi.
- **Caixa de seleção:** só aparece sem nenhum token selecionado; com grid ou sem grid, arrastar com um token na mão não abre mais a caixa.
- **Animação de salto:** o token pula seguindo o arco e solta poeira ao chegar, visível para todos.
- **Barras laterais por sistema:** Pathfinder e Starfinder têm cada um a sua (painéis, ícones e tamanhos), para serem editadas à parte.
- **NPCs com sentidos e defesas:** no criador de NPC, escolha os sentidos e ajuste, para cada tipo de dano e para efeitos e condições, uma escala de − (fraqueza) a + (resistência e depois imunidade). Imunidade bloqueia o dano e a condição (aparece "Imune").
- **Dano arrastado escolhe o tipo:** ao soltar um resultado de dados num token, o mestre escolhe o tipo de dano num seletor em círculo (como o anel do token). No meio fica o "Dano Genérico". Resistências, fraquezas e imunidades valem na hora.
- **Movimento na hotbar:** criaturas com mais de um jeito de se mover ganham botões redondos ao lado do relógio. O botão escolhido pisca, e cada um escurece em sentido horário conforme o movimento daquele modo é gasto (passe o mouse para ver quanto resta). Caminhar dá movimento a todos os modos da criatura. Do voo, é preciso pousar (andar) antes de escavar, nadar ou escalar. Subir para o voo custa 1 casa e descer também; sem isso, a troca não é permitida. Na exploração, a troca é livre.
- **Fichas de criaturas traduzidas:** tamanho, traços, idiomas, perícias, imunidades, resistências, fraquezas, nomes dos ataques (com as runas) e as habilidades mais comuns, além dos nomes de todas as criaturas do PF2e. As variações de cada criatura ficam (as garras de um gato e as de um dragão têm o mesmo nome traduzido, mas cada uma mantém o próprio dano).
- **Compêndio de regras maior:** seções novas (ícones de ação, movimento, visibilidade, dano, cobertura, aflições, distância e munição, encontros), cada regra com um exemplo prático e as ações básicas traduzidas com ícone e custo. As ações de perícia, de exploração e de tempo livre agora estão em português, e cada perícia diz para que serve, com um exemplo de quando usar.
- **Munição refeita:**
  - Cinco tipos: Cinética Primitiva (fundas), Flechas (arcos e bestas), Cinética de Pólvora (armas de fogo), Cinética Magnética (railguns) e Energética (baterias). A munição de uma arma só (balas de cada pistola do PF2e) saiu do compêndio, e um filtro "Munição" separa por tipo.
  - Arcos e fundas tiram da reserva a cada disparo. Armas com recarga guardam o que está carregado (capacidade 1, 3 ou 5).
  - Atirar com a arma vazia gasta a ação para recarregar e mostra "Recarregando" sobre o token para todos; é preciso usar a ação de novo para atirar. Quem tem uma ação de recarregar e golpear (ex.: Golpe Recarregado) recebe um pop-up perguntando se quer usá-la.
  - Recarregar e Verificar munição ficam na hotbar (e Verificar munição também no menu da arma no inventário).
  - Contador de munição ao lado do relógio, como em jogo de tiro: carregado/máximo e a reserva. Some sem arma à distância na mão.
  - A munição comum é a que carrega as armas e não aparece em Itens na hotbar. A mágica funciona como consumível: aparece em Itens, e cada clique é um disparo da arma à distância equipada da mesma família, com o dano trocado pelo dela e o efeito, sem mexer na munição carregada; ela só sai ao confirmar o ataque. No inventário, a munição não tem mais "Consumir", e a especial tem "Disparar com a arma equipada". Armas mágicas que geram a própria munição não gastam a comum, mas usam a mágica.
  - Cinco munições elementais para cada tipo, com aura, raridade e preço: Fogo (+1d6 no alvo e 1d4 nas casas em volta), Gelo (frio e terreno difícil de gelo por 2 turnos), Ácido (+2d6 e −2 na CA por 2 turnos), Sônica (+2d6 e empurra 1 casa, com queda e dano de queda) e Elétrica (+2d6 e 1d6 em todos a até 2 casas, aliados também).
  - Seletores de cor (mapa estelar, zonas, dados, perfil e token em branco) com 30 cores a mais (tons escuro, médio e claro) e um botão de roda de cores, com brilho e código hexadecimal, para escolher qualquer cor.
  - Abertura nova: aviso "WARNING" (passa em 8 s ou com qualquer clique/tecla) e tela de carga. A carga verifica os sistemas, os jogos e os mods. Cada sistema ganha um resumo de verificação (tamanho, data e hash de cada arquivo), e nas aberturas seguintes só o que mudou é relido. Se um arquivo do app não confere com o manifesto da versão, o app avisa e pergunta se repara baixando os originais do GitHub (no celular, pede para reinstalar). No multiplayer, o resumo guarda a impressão do sistema montado, e o jogador não remonta tudo a cada conexão.
  - Munições mágicas e tecnológicas dos livros (PF2e e SF2e): 71 das 175 têm o efeito aplicado pela mesa ao acertar. Isso inclui dano extra, troca ou substituição do tipo de dano, respingo, explosão em área com salvaguarda, salvaguarda com condições por grau (com prazo), dano persistente (com teste simples CD 15 no fim do turno do alvo), condições no crítico, munição não letal e o bônus por distância da munição aceleradora. As demais mostram só a descrição, para o mestre aplicar. Toda munição dos livros agora vale como munição especial da família certa ("qualquer" serve em arco, funda e armas de fogo).
  - Munições mágicas e tecnológicas dos livros (PF2e e SF2e): 71 das 175 têm o efeito aplicado pela mesa ao acertar: dano extra, troca ou substituição do dano, respingo, explosão em área com salvaguarda, salvaguarda com condições por grau (com prazo), dano persistente (teste simples CD 15 no fim do turno do alvo), condições no crítico, munição não letal e o bônus por distância da munição aceleradora. As demais mostram a descrição para o mestre aplicar. Toda munição dos livros vale como munição especial da família certa (games/_shared/ammo_effects.json).
  - Recarregar põe o carregador ou a bateria dentro da arma: não aparece mais um item novo na mochila. Carregador vazio trocado é jogado fora; bateria vazia volta para ser recarregada.
  - Arrastar munição comum para a arma (na mochila ou no espaço de equipamento) carrega a arma; em combate gasta 1 ação.
  - A regra da casa "Munição infinita" agora poupa só a munição comum.
- **Ícones novos:** mochilas (comum, de aventureiro, militar e mágica), munições e textos (notas, papiros, manuscritos e livros).
- **Criar item pergunta o que é:** item, munição (tipo e efeito) ou anotação. A anotação abre um editor de páginas com o ícone escolhido entre os de texto/livro ou importado. O seletor de ícones ganhou filtros (textos e livros, mochilas, munição).

## 1.13.1.1

Esta publicação inclui também a 1.13.1.0 e a 1.13.0.0 (abaixo), que não chegaram a ser publicadas.

### Principais adições
- **Pop-up das ações no computador:** passar o mouse num atalho da hotbar mostra um cartão no estilo do BG3: nome e categoria, dano com mínimo~máximo e os dados com o tipo (ícone), descrição, alcance, teste (ataque ou resistência), recarga, usos e o custo embaixo (verde para ações, laranja para reação, azul para livre). Quando a ação está indisponível, o motivo aparece em vermelho. O cartão só fica aberto com o mouse em cima do atalho e não bloqueia os outros atalhos. No celular continua o toque longo.
- **Fogueira ao lado do relógio de turnos (PF2e e SF2e, só nas fichas de personagem):** abre a janela de descanso (pedir ao mestre ou fazer o descanso curto/longo, como no painel lateral).
- **Ações sem efeito na mesa saem da hotbar:** Apontar, Perceber Intenções, Recordar Conhecimento, Desviar o Olhar, Ajudar, Preparar, Atrasar, Soltar e Interagir continuam na aba Ações da ficha, mas não ocupam mais a hotbar (campo `"hotbar": false` em `_actions.json`).
- **Grid invisível (movimento sem grid):** nova chave "Grid invisível" no editor do mapa (no desenho com tiles e no modo imagem). As linhas da grade somem e o movimento e o alcance passam a contar em linha reta (duas diagonais = 3 casas, como no 5-10). No modo imagem, em vez de pixels por quadrado, o mestre diz quantos pixels da imagem valem quantos metros ou pés (ex.: pixel art, 1 pixel = 5 m; mapa grande, 30 pixels = 1 m). Ao importar um mapa, o app pergunta "Grid comum ou sem grid?". No desenho, cada tile continua valendo uma casa. Sem grid, os tokens se movem livremente e param exatamente onde são soltos. O custo é a distância em linha reta, e a sobra fracionária do passo fica guardada para o próximo passo do turno. A régua mostra a distância exata (ex.: 4,2 m), e os tokens se esbarram pelo corpo, não pela casa. A posição livre vai para todos na rede.
- **Ícone novo do app:** o D20 roxo e dourado com "HUB" substitui o ícone padrão do Flutter no Windows (executável e barra de tarefas), no Android (atalho) e na janela do Linux.
- **Mestre escolhe as ações da hotbar de cada personagem ou criatura:** um botão novo nas abas da hotbar (só o mestre vê) abre a lista de todas as ações daquela ficha, com uma chave para cada uma. Dá para tirar qualquer ação ou pôr de volta as que ficam só na ficha (como Apontar). O clique direito ou o toque longo num atalho também tem "Tirar da hotbar (mestre)". O ajuste vai junto com a ficha para todos, e a ação incluída pelo mestre aparece em qualquer modo de jogo.
- **Hotbar no celular:** além de ocultar e mostrar, um botão põe a barra de ações em tela cheia, com as ações em grade rolando na vertical (sem rolagem lateral); outro botão a devolve ao rodapé. A mesa continua do jeito que estava por baixo. As abas da barra rolam de lado em telas estreitas em vez de estourar.
- **Desenhar a casa do grid pergunta "Centralizar o grid no desenho?"** (em "Calibrar com um quadrado" e "Selecionar grid à mão"). Nos dois casos, o quadrado desenhado vira exatamente uma casa do grid, e a grade cresce ou encolhe para cobrir a imagem inteira depois de esticá-la. Sim: o encaixe é feito pelo centro do desenho. Não: pelo canto superior esquerdo do desenho. Nos dois casos, as casas que a borda da imagem corta ficam escurecidas e riscadas, e nenhum token entra nelas (nem voando, atravessando paredes ou movido pelo mestre com as trapaças ligadas).
- **Escavação durante o movimento:** fora do combate, o token que escava fica no lugar enquanto é arrastado (um monte de terra segue o dedo) e, ao soltar, cava, anda oculto por baixo da terra e sai no destino, tudo no mesmo movimento.
- **Escalada com o deslocamento normal:** todo personagem e criatura que anda pode escalar, usando o deslocamento de andar (ou o de escalada, se for maior). Escalando, o token sobe e desce desníveis do relevo (ex.: de 0 para 12) pagando só as casas andadas.
- **Muros que barram o voo:** quem voa passa por cima de muros, a não ser os marcados como "Bloqueia voo" (nova opção ao desenhar muros, na barra e no painel do editor). Portas fechadas presas num desses muros também barram. Na geração de mapas, cavernas, masmorras e laboratórios têm muros até o teto; na cidade e ao ar livre quem voa passa por cima das casas. Mapas antigos: os muros não barram o voo.
- **Árvores:** quem voa e quem escava passa pelos troncos sólidos.

## 1.13.1.0

Inclui tudo da 1.13.0.0 (que não chegou a ser publicada).

### Principais adições
- **Imagens nos tokens do bestiário (PF2e e SF2e):** 54 ilustrações (criaturas, humanoides e peões) aparecem no token e na lista do bestiário das criaturas que elas representam (ex.: kobolds, mímico, grifo, trolls, zumbis; goblins espaciais, robôs de segurança, gosmas, dragões). Na criação de criatura customizada, "Galeria do bestiário" escolhe qualquer uma delas para o token. As imagens vêm com o app, então funcionam no multiplayer sem enviar arquivos.
- **Criatura customizada com tamanho e movimentação:** na criação rápida e na completa, escolha o tamanho (minúsculo a colossal) e marque todos os jeitos que a criatura se move (terra, voo, natação, escalada, escavação), cada um com o próprio deslocamento. O modo é trocado no mapa em "Movimentação" na hotbar, como nas criaturas do livro.
- **Animações de movimento:** voando, o token balança de leve de um lado para o outro, um pouco acima do chão, com uma sombra embaixo. Escavando, ele treme, afunda num buraco soltando poeira e some, deixando só um monte de terra; ao terminar, sai do solo com outra nuvem de poeira. Na exploração isso acontece a cada movimento; em turnos e no combate ele fica embaixo da terra até o fim do turno (ou até trocar de modo), ocultado: quem o ataca faz o teste simples CD 5. O mestre e o dono veem o token apagado embaixo da terra; os outros jogadores só veem o monte. Nadando nada muda (só ignora o terreno difícil de líquidos). As animações ficam num arquivo próprio para receber depois as de ações e ataques.
- **Correção: corpo a corpo com criaturas grandes.** O alcance era medido do canto do token: um token pequeno só alcançava uma criatura grande por um dos lados, e a criatura grande não alcançava quem estava do outro lado do espaço dela. Agora vale a casa mais próxima dos dois espaços, para ataques, alvos, áreas e reações, e o círculo de alcance sai da borda do token. Criaturas sem alcance escrito no golpe usam o do tamanho (grande 10 pés, enorme 15, colossal 20).
- **Ancestralidades ilustradas:** na criação de personagem, logo abaixo do nome da ancestralidade, aparecem imagens de membros dela (PF2e e SF2e), com as variantes (como a forma humana de kitsune e anadi). Toque numa imagem para ampliar.
- **Classes ilustradas:** a etapa de classe também mostra a imagem da classe (todas as do PF2e e do SF2e), com as versões alternativas de algumas (bárbaro, campeão, exemplar, guerreiro, pistoleiro e agente).
- **Árvores:** novo objeto com copa e tronco, cada um com a sua textura (dá para misturar, como copa de pinheiro com neve sobre um tronco de carvalho). O tronco pode ser sólido (só quem voa passa) e a copa cobre o que está embaixo; o jogador com um token sob a copa a vê semitransparente. Ferramentas Árvore e Pincel de árvores (tamanho e densidade) na camada de objetos, com variação de copa, giro e posição.
- **Filtro de visão do mestre:** botão na barra lateral para ver dentro das copas e escolher a altitude (manual, sempre o solo, sempre o ponto mais alto ou o ponto mais alto onde há jogadores). Em turnos e combate, a altitude acompanha o jogador da vez para todos, mestre incluído.
- **Geração de mapas melhorada:**
  - Casas em caixote, com cantos chanfrados ou em L, e com baús.
  - Baús também em masmorras (as salas secretas quase sempre têm um), laboratórios (sci-fi) e cavernas.
  - Bosques na gruta, na tundra (pinheiros com neve) e na cidade, com copas de tamanhos variados, sem fechar passagens.
  - O mapa gerado vem em camadas de desenho (Terreno, Construções, Vegetação) que o mestre pode esconder.
- **Novos baús:** madeira (o novo padrão), aço e real.
- **Descanso curto individual (10 minutos):** na janela de descanso (ícone Zzz), cada personagem pode fazer um descanso curto na exploração, sem o mestre aprovar e sem gastar suprimento. Como nas regras do PF2e e do SF2e: Refocar devolve 1 ponto de foco, habilidades de "1 vez a cada X minutos" voltam e o amedrontado acaba; não cura PV nem devolve espaços de magia ou usos por descanso, e pode ser repetido. O mestre pode fazer para qualquer personagem; no multiplayer o pedido do jogador vai ao mestre e vale só para os personagens dele. Fica no registro da mesa.
- **"Usos por dia" virou "Usos por descanso"** em itens, hotbar, frequências ("1/descanso") e textos de recuperação.
- **Correção:** os usos de magias e habilidades dadas por itens não voltavam no descanso; agora voltam.
- **Kit inicial da classe na compra inicial:** botão "Comprar o kit inicial da classe" na etapa de equipamento faz as compras na hora; "Refazer compras" abre a loja com o kit no carrinho para trocar itens (ou esvaziar e escolher à mão), e a loja também tem o botão do kit. PF2e: os pacotes rápidos de equipamento do Player Core 1 e 2 (16 classes), com a melhor opção de arma que couber; itens que o catálogo não tem (kits de ferramentas, gancho) ficam de fora e o pacote de aventureiro vira mochila, tochas e pederneira. SF2e e as classes do PF2e sem pacote oficial: kit montado com a melhor armadura e armas que a classe usa, munição, mochila, luz e cura, sem passar do dinheiro.
- **Compra inicial:** compras repetidas viram uma pilha só e munição vendida em pacote (flechas, balas) vem com a quantidade do pacote. Filtros e lista da loja rolam juntos (não estouram mais em telas estreitas).
- **Casas mobiliadas na geração de cidade:** toda casa gerada ganha um quarto com cama e uma sala com mesa (redonda ou retangular, às vezes servida) e cadeira virada para ela; às vezes uma segunda cadeira e uma poltrona ou pufe. Os cômodos saem das paredes internas; casa sem dois cômodos fica com cama, mesa e cadeira no mesmo. Nada encosta nas portas nem fecha a passagem dentro da casa, e os baús desviam da mobília.
- **Mobília no editor de mapas:** nova ferramenta Mobília na camada de objetos, com 9 peças medievais e 9 sci-fi (cadeira, poltrona, pufe, pedestal, cama, mesas redonda e retangular, vazias ou servidas). Cada peça ocupa as casas do tamanho dela (cama 1×2, mesa redonda 2×2, mesa retangular 3×2), gira de 90 em 90 graus e pode bloquear a passagem (mesas, camas e pedestais começam bloqueando; quem voa passa). A prévia mostra as casas e fica vermelha se a peça não couber. Jogadores só veem a mobília à vista ou já explorada. Apagar remove a peça.
- **Ações que são um Golpe (PF2e e SF2e):** ações como Mirar (Atirador de precisão do operativo), Golpe Brutal, Demolir Defesas, Golpe Megaton e as finalizações do espadachim agora fazem um ataque comum com a arma equipada (a distância ou corpo a corpo, como a ação pede; sem arma corpo a corpo, o punho), com dano normal ao acertar e o dano extra da ação somado (ex.: +1d4 de precisão do Mirar, que sobe para 2d4, 3d4 e 4d4 nos níveis 5, 11 e 17). Mira, alcance, munição e penalidade de ataques múltiplos funcionam como no ataque normal. Ações com um Golpe e outro efeito também simulam o ataque; o efeito extra fica para o mestre. Talentos com custo em número no catálogo ("2") agora aparecem como ações na hotbar.
- **Compra inicial com mais filtros:** "Proficientes" (só armas e armaduras em que a classe é proficiente; substitui o interruptor "Mostrar todos os itens"), dano mínimo pelo dado (1d4 a 2d8 ou mais) e tipo de dano (fogo, ácido, perfurante...), que vale para armas e consumíveis como granadas.
- **Recompensa em grupo (mestre):** no painel de Fichas, "Dar XP ou marco" entrega XP ou um marco para várias fichas de uma vez. O mestre marca quem recebe (quem está presente no jogo, conectado ou não), com atalhos Todas / Fichas de jogadores / Só conectados / Nenhuma. A seleção fica salva para a próxima sessão, e a entrega vai para o histórico.
- **Reações com gatilho (PF2e e SF2e):** o gatilho de cada reação ("Gatilho: um ataque contra você erra") é lido do texto e ligado a um evento da mesa: ser alvo, ataque errado, ser atingido, crítico, sofrer dano, aliado perto atingido, sair do alcance, magia conjurada perto, começo/fim do turno, iniciativa, cair a 0 PV, salvaguarda, acertar/crítico/derrubar um inimigo. Quando acontece, quem tem a reação livre recebe o pedido (ou ela é usada sozinha, se estiver em "sempre usar"); gasta a reação da rodada e fica no histórico. Funciona em multiplayer: cada jogador responde no próprio aparelho, e o mestre pelas criaturas. Gatilhos que a mesa não detecta ficam para usar pela hotbar.
- **Aba "Ações" na ficha:** reúne as reações (com o gatilho e o interruptor "Usar automaticamente": desligado, a mesa pergunta se quer usar; toda reação nova, de nível ou talento, começa desligada; vale também para o ataque de oportunidade), as passivas que ligam e desligam, as passivas com gatilho, as ações e ataques e as ações básicas.
- **Magias inatas de talentos (PF2e e SF2e):** talentos que dão magias pelo texto ("você pode conjurar X como magia inata...", "escolha um truque da lista...") agora concedem a magia de verdade: fixa ou à escolha, com tradição, grau e usos por dia. Truque Ancestral e Magia Ancestral (SF2e) usam a lista de cada ancestralidade, e a Magia Ancestral sobe de grau conforme o nível em que o talento foi pego. Listas longas abrem uma busca. A aba Magias mostra a CD e o ataque das magias inatas (Carisma, no mínimo treinado), e a conjuração pela hotbar usa esses valores. "Cantrip" virou "truque" nos textos em português (Truque Ancestral).
- **Classes do SF2e traduzidas por completo:** especializações e subclasses (descrição, resumo e efeitos), características de classe, tabelas de progressão e linguagens de programação do tecnomante. Eram 898 linhas no inglês. O rótulo "(prof.rank.1)" nas perícias concedidas agora aparece como "(treinado)".
- **Baú (mestre): adicionar itens com filtros.** Novo botão "Adicionar itens" no baú abre ao lado a lista de itens do sistema com os mesmos filtros do compêndio (busca, categoria, traço, tipo de dano, nível, raridade, só consumíveis) e o nome legível (antes aparecia `{en: ..., tr: ...}`). Toque em + ou arraste para um espaço.
- **Esconder-se na folhagem:** uma criatura inteira embaixo das copas fica em meia-luz num mapa claro (mirar nela pede teste simples CD 5) e oculta num mapa em penumbra ou escuro (some para os jogadores, a não ser para quem está ao lado; mirar pede CD 11). Falhar o teste perde a ação. Quem voa fica fora.
- **Texturas de objetos na hotbar de desenho:** o painel de texturas segue a ferramenta escolhida: portas mostram portas, baús mostram baús e árvores mostram copa e tronco, cada parte com a sua textura.

### Melhorias
- **Criação de personagem:** na tela larga, a lista de ancestralidades, antecedentes e classes fica sempre à vista; só o texto ao lado rola.
- **Carregar jogo:** um pop-up mostra o que está carregando (sistema, save, bestiário, itens, talentos e mesa) antes de abrir a campanha.
- **Imagens mais leves:** as imagens embutidas encolheram (as ancestralidades de 55 MB para 7,9 MB) e as que o mestre importa são reduzidas e compactadas (JPEG quando não têm transparência).
- **Rios:** a textura da água fica sempre reta, sem girar pelo percurso do rio.
- **Rampas:** a parede de relevo ao lado da rampa cresce da base até o topo, e o piso da rampa clareia na subida.

## 1.12.9.0

### Principais adições
- **Hotbar por sistema:** cada sistema tem o próprio visual de hotbar, com a lógica compartilhada. No Pathfinder 2e ela parece um pergaminho, com rolos de madeira e as cores da ficha. No Starfinder 2e ela é um console de aço rebitado com uma tela verde de fósforo e linhas de varredura. Sistemas futuros entram pelo mesmo registro, cada um com o próprio visual.
- **Hotbar por modo de jogo:** na exploração somem magias, consumíveis e ações só de turno (Atrasar, Preparar, Erguer Escudo). Ficam movimento, furtividade, percepção e ataques, para ataques surpresa. No modo por turnos somem só os consumíveis. No combate tudo aparece. O botão "Mostrar tudo" desliga o filtro, e os Favoritos ignoram o modo.
- **Hotbar pela pesquisa:** o PAM (penalidade de ataques múltiplos) aparece no topo depois do primeiro golpe. Atalhos bloqueados ganham um símbolo (sem ações, esperando, recarga, bloqueado), não só a cor. Esc volta um passo. Há uma aba Magias, e "Personalizados" virou "Favoritos": tirar um atalho não tira a habilidade do repertório.
- **Ataque padrão do Starfinder 2e:** o ataque desarmado padrão agora é sempre o corpo a corpo (punho). Antes vinha o Lançador de Discos, que era a primeira arma "desarmada" nos dados do SF2e. Se faltar o punho nos dados, entra um "Golpe com o corpo" (1d4 contundente, ágil, acuidade, não letal), para qualquer criatura.
- **"Customizado" no bestiário:** NPCs e criaturas customizados ficam numa aba só. "Criar NPC ou criatura" abre o assistente, que pergunta se é um NPC (pessoa) ou uma criatura. A lista marca cada um com um ícone.
- **Editor de habilidades estendido:**
  - A frase "Quando [evento], se [condições], aplique os efeitos a [alvo]" aparece no rodapé.
  - Filtros por toque: todos exigidos, basta um ou nenhum pode valer. Fatos: alvo vivo, ferido, desprevenido, inimigo ou aliado; golpe corpo a corpo ou à distância; próprio turno; ela ferida.
  - Auras contínuas (bônus enquanto estiver dentro, ex.: Aura de Coragem) ou de pulso (rola no começo ou no fim do turno de quem está nela).
  - Limite de usos por turno, por rodada ou por alvo no turno. Imunidade depois de resistir (no sucesso ou só no sucesso crítico, por X horas) por origem e alvo.
  - Dano que dobra no crítico, só no crítico ou nunca dobra, e dano de precisão (some contra quem é imune). Crítico = (normal) × 2 + partes só de crítico.
  - Dados pelo nível ({level}, {halfLevel}).
  - Modelos prontos: aura contínua, aura de pulso, aura com imunidade de 24 h, dano extra 1 vez por turno, efeito ao acertar, dano só no crítico e reação.
  - Simulador dos 4 graus de sucesso e avisos de lógica incompleta.
- **Habilidades conhecidas atualizadas:** Presença Aterradora e Fedor dão imunidade de 24 h a quem resiste. Fedor e Aura Radioativa só afetam seres vivos. Ataque Furtivo é dano de precisão. Novas: Calor, auras de calor e de frio, Golpe Preciso.
- **Gatilho "no fim do turno"** para passivas e auras.
- **Hotbar de fichas novas:** ancestralidades com golpe próprio do compêndio (sem arma base no sistema) quebravam a hotbar ao calcular o bônus de ataque. Agora o golpe leva os próprios dados, e na falta deles entra o golpe com o corpo.
- **Granadas e bombas:** nunca aparecem como "consumir" (nem na hotbar, nem no inventário). Com dano, viram golpe com o dado e o tipo do próprio item (antes todas as granadas do SF2e usavam o dano da base "granada", 1d8 ácido, e o grau somava dados a mais). Sem dano (fumaça, antimagia), só arremessam e não ferem. Bomba e granada não somam Força ao dano.
- **Ícone da arma na hotbar:** ataques com armas do inventário e poderes dados por itens mostram o ícone do próprio item, com a aura do tier, como os consumíveis.
- **Prevenção de erros nas fichas:** arma sem base no sistema (ou com base apagada) usa o golpe com o corpo em vez de quebrar. Um teste novo monta fichas de todas as ancestralidades, heranças e classes, com armas, armaduras, escudos e granadas aleatórias do catálogo, nos três modos.
- **Recarga fora do combate:** na exploração, no modo por turnos sem ordem e para criaturas fora do combate, a recarga 1d6 das habilidades rola a cada volta de 6 s do relógio de turno (antes só rolava no turno da criatura em combate).
- **Munição e baterias (SF2e):** armas de energia usam bateria e as analógicas usam carregador (editável no item: tipo de munição e gasto por ataque). O saldo fica na própria bateria: trocar não copia cargas, e reinstalar uma usada mantém o que sobrou. Bateria de grau maior que o da arma não serve. Cada ataque gasta uma vez, mesmo errando ou em área, e cancelar a mira não gasta. A hotbar mostra "saldo/capacidade · gasta n · k disparos", bloqueia sem saldo explicando o motivo e oferece Recarregar com a reserva mais cheia. Ficha sem nenhuma bateria ou carregador compatível segue no controle manual, como antes. A regra de casa Munição infinita continua valendo. Capacidade padrão por grau (10, 20, 40, 80, 100, 200, 400) é valor do VTT, editável no item.
- **Investimento diário (PF2e/SF2e):** limite de 10 por dia. Tirar um item investido não devolve o uso do dia, e o descanso longo (preparação diária) zera a contagem. O inventário mostra quantos foram usados hoje.
- **Runas de propriedade (PF2e):** uma por ponto de potência, com prévia "1d4 → 2d4 · ataque +1" no editor e aviso das que ficariam sem espaço ao reduzir a potência (essas não valem até o mestre resolver). Runas de energia (flamejante, congelante, elétrica, corrosiva, trovejante) somam 1d6 do tipo ao dano.
- **Transferências:** dar ou guardar um item desfaz o investimento e tira a bateria de uma arma do antigo dono; as cargas vão junto. Bateria e munição não aparecem mais como "consumir".
- **Remover efeitos:** o X de remover efeito não fazia nada (nem as edições ficavam) nas habilidades de NPCs e criaturas customizados, no editor e no assistente de itens (dano extra, efeitos ao acertar, perícias, poderes, conjuntos) e nos efeitos de golpe do assistente de NPC. Cada leitura da lista fazia uma cópia nova; agora a lista é a mesma que é salva.
- **Menu do token mais limpo:** o token selecionado mostra só um "+". Ele abre o círculo de opções, que ganha um "−" para fechar. Trocar de token fecha o círculo.
- **Efeitos novos nas habilidades:** deslocamento extra (casas, até o próximo turno), próximo ataque sem penalidade de ataques múltiplos, empurrar e puxar X casas (move o token de verdade e para em muro, terreno intransponível, borda ou outro token).
- **Gatilhos novos:** ao andar (uma vez por deslocamento, quando o token para), ao errar um ataque, ao ser atingido por uma magia (acertou ou falhou na salvaguarda) e ao passar numa salvaguarda.
- **Filtros nas habilidades:** quem é afetado (qualquer um no alcance, só quem usa, aliados, aliados e quem usa, inimigos) e filtros de criatura: tipo (humanoide, morto-vivo...), grupo, faixa de nível e condições (só quem tem / nunca quem tem). Valem em ações de área e de alvo, auras, gatilhos, reações e passivas de golpe.
- **Ações dos itens customizados com regras:** cada ação dada por um item ganha o mesmo editor das habilidades (efeitos, alvo, checagem, filtros). Usada na hotbar, a mesa mira e resolve como nas criaturas, também para jogadores em rede. Ações sem regras continuam só como texto.
- **Efeito "ações extras":** dá ações a mais; vale no turno atual se for a vez de quem recebe, senão no próximo.
- **Tudo é criatura:** o assistente não separa mais NPC e criatura. No início escolhe-se o tipo (humanoide, aberração, animal, fera, constructo, dragão, morto-vivo...), que vira o traço de tipo. Humanoide mantém o comportamento do antigo NPC (atitude neutra ao entrar no mapa) e pode, opcionalmente, ter uma ancestralidade jogável (vira traço) ou ficar como humanoide genérico; o tipo e a ancestralidade aparecem no título do assistente e na ficha final. Criaturas já salvas continuam iguais.
- **Invisibilidade e percepção por observador:** tokens com a condição Invisível ou com ocultação configurada pelo mestre são vistos de forma diferente por cada personagem. Dentro do alcance (6 casas por padrão) e com linha de visão, a mesa resolve uma única vez por contato: valor fixo (10 + Percepção) ou rolagem secreta contra a CD (18 ou a Furtividade da ficha). Quem detecta vê o token; quem falha vê um vulto de vidro fosco (perfil leve), só uma pista de região que não segue o token (parcial) ou nada (profundo). Fora do alcance ou atrás de parede, o vulto some. O teste não se repete por arrastar, zoom ou reconexão; rearma na rodada seguinte (combate) ou após 10 s sem contato (exploração). Buscar na hotbar rola de novo. Vulto e alvo não detectado não podem ser mirados diretamente, mas áreas no chão ainda os atingem, e a prévia da área não os entrega. Painel no menu do token: perfil, alcance, CD, método (fixo, secreto, manual), exigir visão, "atacar ou conjurar encerra" e prévia do que cada personagem vê. Visão verdadeira e sentidos precisos identificam. O "Escondido (só mestre)" continua à parte e nunca é revelado.
- **Traduções:** os 170 antecedentes do Starfinder 2e têm nome e descrição em português. "Dragonkin" agora é "Povo-Dragão" (era "Pele de dragão"), com heranças, sopro e conhecimento. Visão na Penumbra e Visão no Escuro nas ancestralidades do catálogo ganharam o texto de explicação.

## 1.12.8.0

### Principais adições
- **Regras de Casa (Pathfinder 2e e Starfinder 2e):** ao criar a mesa, um pop-up pergunta quais regras ligar. Sem nenhuma, a mesa é criada igual, e a aba nova da barra lateral (martelo) continua oferecendo as regras. As regras de início ficam com cadeado e só aparecem se foram escolhidas na criação. As outras têm um botão de ligar e desligar a qualquer hora. Cada regra tem a própria tela de configuração.
  - **Vida por membros (início):** os PV se dividem em cabeça, tronco, braços e pernas, com a porcentagem de cada parte definida pelo mestre. Nos níveis baixos só o dano que passa de um limiar (padrão 15% dos PV, sumindo até o nível 6) chega ao membro, o membro tem uma chance de escapar (padrão 25%) e críticos sempre atingem o membro; tudo configurável. Membro zerado dá +1 Ferido e rola 1d10: 1 decepa, 2 a 9 quebra, 10 recupera 1 PV. Pernas cortam o deslocamento, braços tiram a mão e carga, cabeça deixa Ofuscado e -5 no ataque, tronco deixa Enjoado e Drenado. Cabeça ou tronco zerados derrubam na hora (Morrendo), e decepados matam. Membro decepado só volta quando o mestre restaura. Vale só para personagens de jogador.
  - **Armadura com PV (início):** sem PV de classe e com metade dos PV da ancestralidade por nível. A armadura tem PV próprios, que absorvem o dano primeiro e crescem com o nível e o peso da armadura. Zerada, ela quebra e o dano passa para os PV.
  - **Movimentação sem custo:** no começo do turno, uma parte do deslocamento (porcentagem do mestre, em quadrados de 1,5 m) é livre, sem gastar ação.
  - **Descanso individual:** na exploração, o jogador descansa gastando o próprio suprimento, sem o mestre confirmar para todos.
  - **Cicatrizes:** ferimentos viram texto de roleplay na aba Roleplay da ficha, com estilos aleatórios. Curar a quantidade de dano que causou a cicatriz tira ela. Ferimentos de quem caiu Morrendo ficam permanentes até o mestre apagar.
  - **Munição infinita:** armas à distância não gastam munição nem recarregam (preparado para o sistema de munição).
  - **Permitir ancestralidades raras (início):** jogadores escolhem ancestralidades e heranças incomuns, raras ou únicas sem a liberação do mestre, até a raridade que ele definir.
  - **Banimento de ancestralidades (início):** ancestralidades banidas somem da criação dos jogadores. Filtros prontos (Monstros, Não humanoides, Não bípedes, Complexas) e exceções marcadas uma a uma pelo mestre.
  - **Trapaças de jogadores:** personagens sempre acertam, com crítico mais fácil, e inimigos sempre erram. A opção mascarar faz os inimigos rolarem só números abaixo do necessário, ou dano mínimo quando não der.
- **Criação de itens em etapas:** como a criação de ficha, com um arquivo para Pathfinder e outro para Starfinder. Armas com quantidade e tipo de dado, tipo de dano, corpo a corpo ou à distância, alcance, arremesso e volta ao inventário. Também há efeitos ao acertar (dar ou tirar condição, no alvo ou em quem atacou), habilidades especiais de conjunto (dano extra, sem penalidade de ataques seguidos, bônus no ataque, sem gastar munição com X peças ou o conjunto todo), nome, lore e ícone (imagem importada ou ícone do VTT).
- **Item chave:** não pesa, não pode ser jogado fora, arremessado, dado ou gasto. Fica no inventário até o mestre tirar.
- **Itens no chão:** descartar com o token no mapa larga o item na casa, e o item arremessado cai perto do alvo, numa casa livre. Os itens aparecem como uma estrela branca brilhante girando, e dá para andar por cima. Quem estiver a até 1,5 m toca na casa e abre o "baú" do quadrado. O mestre arrasta itens do compêndio e dos itens da campanha para o mapa, move as pilhas e pode bloquear a retirada (os jogadores só olham).
- **Criação de NPCs em etapas:** rápida, por perguntas (o que faz na luta, nível do NPC com a ameaça para o grupo, resistência, movimento, tamanho), ou completa. Ações próprias (bônus, dados, tipo de dano, alcance, efeitos ao acertar) e ações especiais em área ou com salvaguarda; habilidades especiais e de roleplay; magias; itens. No fim, nome, grupo de criaturas (ex.: "Bandidos da Babilônia", novo ou existente), token, imagem por extenso e Roleplay (História, Descrição Física e Função). No compêndio personalizado, tocar na imagem por extenso escolhe, troca ou mostra aos jogadores, num pop-up "Aparência de X".
- **Habilidades por perguntas:** ativa ou passiva, custo, o que ativa, em si ou num alvo ou área (explosão, cone, linha, emanação), ataque ou salvaguarda, e efeitos (dano, cura, condição, bônus e especiais como cair para 1 PV, drenar vida, ficar com 1 PV, empurrar e recarregar). Passivas podem ser aura, por gatilho (ao sofrer dano, acertar, crítico, começo do turno, cair a 0 PV), bônus de matilha (X aliados da mesma criatura ou grupo a Y metros, ou o alvo com uma condição), cargas e sempre ativas. O botão "Completar automaticamente" preenche o que ficou sem resposta, balanceado pelo nível. Habilidades de roleplay só têm nome e descrição.
- **Habilidades na mesa:** ativas viram ações na barra da criatura (com área, salvaguarda, recarga 1d6); auras, gatilhos, matilha, cargas e reações rodam sozinhos. As habilidades conhecidas das criaturas do PF2e e do SF2e (Ataque em Bando, Ataque Furtivo, sopros, Presença Aterradora, Fedor, Ferocidade, Agarrar, Derrubar, Constrição, Pisotear, Engolir, Dilacerar, Regeneração e outras) já vêm com essa lógica.
- **Seletor de habilidades de criatura:** pop-up com filtros por nome, criatura, nível típico e tipo (característica de criatura, sentidos, ativa, passiva, reação, movimento, diálogo, diversas), com as habilidades do compêndio ou as criadas nesta mesa.
- **Magias de NPC balanceadas:** o nível e a função do NPC definem os graus, os espaços, a CD e o ataque; o mestre só escolhe as magias da tradição. Na mesa, cada magia é uma ação que gasta o espaço.
- **Compêndio de criaturas maior:** janela larga com filtros (nome, traço, grupo, nível, tamanho, raridade, traço, livro) e os NPCs e criaturas da mesa por grupos. A ficha mostra a lógica das habilidades, as magias e o roleplay.
- **Fichas de criatura só para o mestre:** jogadores não abrem a ficha das criaturas (nem pelo token, nem pelo compêndio), só veem o nome de quem está no mapa.
- **Itens customizados no compêndio de itens:** a aba lateral de itens da campanha saiu. No compêndio de itens (janela maior, com filtros de nível, raridade, tipo de dano e consumíveis), o mestre tem a aba "Customizados", com filtros, vista por grupos, editar, entregar, fabricar, apagar e arrastar ao mapa. "Criar novo item" pergunta se parte de um item de origem (do sistema ou da mesa, que preenche as lacunas do assistente) ou do zero.
- **Tokens em branco:** peão na barra lateral do mestre. Arraste para o mapa e escolha círculo, quadrado ou hexágono, título, cor, imagem e tamanho: 1×1 a 5×5 prontos ou largura e altura livres (2×3, 1×4...), até 5 casas, uma a mais que a maior criatura. Representam objetos: ficam fora do combate e só o mestre move.
- **Compêndios reduzidos:** o botão "—" das janelas do compêndio de criaturas e do compêndio de itens reduz a janela a uma coluna estreita, só com ícone e nome, sem os filtros, para arrastar à mesa. O mesmo botão restaura.
- **Nomes aleatórios:** a lista ganhou nomes completos em homenagem a JoJo's Bizarre Adventure (os protagonistas), Devil May Cry, Resident Evil e Critical Role (o elenco e os personagens das campanhas). Quem já tinha a lista em Documentos recebe os nomes novos sem perder os seus.
- **Ícones dos tipos de dano:** cada tipo de dano tem o próprio ícone, sempre depois do texto (ex.: "1d8+1 cortante" + ícone) no registro, nas fichas, no compêndio, nas magias, no bestiário e na barra de ações.

### Correções
- **Criação de personagem travada:** a escolha de um talento concedido pela classe (ou pela ancestralidade, ou por outro talento) era cobrada na etapa do antecedente, que já tinha passado e não mostrava essa escolha. Agora ela aparece e é cobrada na etapa de quem concedeu. O Psíquico do Pathfinder estava sem atributo-chave e não passava da classe. Se uma etapa já concluída ficar incompleta, o chip dela ganha um alerta e o resumo diz qual reabrir.
- **Itens no chão:** a pilha vazia some do mapa (por qualquer forma de retirada) e não brilha mais; arrastar a pilha move a pilha, sem abrir a seleção de vários tokens.

## 1.12.5.4

### Principais adições
- **Fichas do Pathfinder 2e e do Starfinder 2e com a cara das fichas oficiais:** cada sistema tem a própria aparência, em arquivo separado. Pathfinder: fundo pergaminho, faixas azul-marinho nos títulos e detalhes marrom-avermelhados. Starfinder: fundo claro, bordas roxas, linhas azul-petróleo e detalhes em magenta. Os demais sistemas seguem com a aparência do app.
- **Ícones das fichas:** CA no escudo com fita (Pathfinder) ou na camiseta (Starfinder), nível na faixa (Pathfinder) ou na estrela de quatro pontas (Starfinder), coração nos PV, lupa na Percepção, seta larga no deslocamento e caveiras em Morrendo (Starfinder), e proficiência em caixinhas T/E/M/L.
- **Fichas no modo escuro:** opção nas configurações do jogo. As fichas do Pathfinder e do Starfinder ficam com fundo escuro e as cores trocadas pelas complementares. Vale só para quem ligou, naquele aparelho; não muda nada para a mesa nem para os outros jogadores.
- **Ícones novos dos itens do Starfinder:** 96 ícones novos substituem os antigos e agora cobrem todos os itens do catálogo (armas, armaduras, escudos, granadas, aumentos, aprimoramentos, itens médicos e mágicos). Variações do mesmo item (graus, versões de plasma, reskins) usam o mesmo ícone.
- **Golpes na ficha:** as armas nas mãos aparecem com o bônus de ataque na moldura de corpo a corpo ou à distância e o dano; clique rola o ataque.
- **Multiplayer mais leve:** o mestre manda só o que mudou, item a item. Um token que anda manda só a posição dele, e uma ficha que perde PV manda só o PV, não o mapa inteiro nem todas as fichas.
- **Envio em intervalo fixo:** as mudanças do mestre vão aos jogadores juntas, a cada 2,5 s (metade de um turno de 6 s). Mudanças seguidas não atrasam mais o envio.
- **Arquivos em ordem:** imagens, músicas e PDFs chegam um de cada vez, na ordem em que fazem falta: primeiro o mapa aberto (fundo e tokens), depois as fichas, os outros mapas e por fim músicas e documentos.
- **Imagens com tamanho máximo:** ao importar, imagens grandes demais são reduzidas (mapas e mapa-mundi até 8192 px, retratos e tokens até 2048 px, demais até 4096 px, até 24 MB). Mapas largos continuam cabendo.
- **Queda sem sair da mesa:** se a conexão com o mestre cair, a mesa continua aberta com um aviso e o jogo tenta voltar sozinho por cerca de 45 s antes de desistir. Antes, a mesa fechava na hora.
- **Conexão direta como principal:** ao entrar pela internet, o jogo espera um pouco mais pela conexão direta antes de usar o servidor reserva. E quem entrou pelo reserva passa para a direta sozinho durante a partida, assim que ela abrir (tenta a cada 90 s), sem sair da mesa.

### Correções
- **Nomes no lugar do ID:** o pedido de descanso, o aviso de jogador esperando ficha e as anotações dos jogadores mostravam o ID escondido; agora mostram o nome de usuário. O nome novo de um jogador só vale quando ele sai e entra de novo na partida.

## 1.12.3.4

### Adições
- **Registro da conexão ao entrar no multiplayer:** a tela de entrada mostra, ao vivo, cada passo da rede: procura na rede local, conexão direta pelo endereço, túnel pela internet, IPv6, servidores reserva, resposta do mestre, regras e mesa recebida, com o tempo de cada um e os erros em vermelho. Um botão copia o registro para mandar a quem for ajudar, e ele também aparece na tela de erro de conexão.

### Correções
- **Multiplayer pela internet ("SocketException: closed" ao entrar):** quando a conexão direta não abre, o jogo passa pelos servidores públicos gratuitos, e eles às vezes perdem um pedaço da mesa no caminho. Antes, um pedaço perdido derrubava a entrada. Agora cada pedaço é confirmado e o que se perde é reenviado sozinho, também durante o jogo. Se a conexão ainda cair na entrada, o jogo tenta de novo sozinho (até 2 vezes) e, se não der, mostra uma mensagem explicando o que houve.
- **Entrada direta (rede local, Hamachi, IPv6) caindo com o mestre ocupado:** se o computador do mestre ficasse alguns segundos ocupado montando a mesa (campanha grande ou computador mais lento), o jogador desistia da conexão e a entrada caía ou travava. Agora a conexão espera até 15 s antes de dar o mestre como desconectado, e uma queda no meio da entrada nunca deixa a tela presa.

## 1.12.3.3

### Principais adições
- **Perfil e ID por aparelho no multiplayer:** na primeira abertura o app gera um ID secreto único e guarda num arquivo de usuário. Ao entrar numa partida vai só um resumo dele, e as fichas, anotações e rolagens ficam presas a esse ID, não ao nome: dá para trocar de nome e voltar à campanha com tudo. Na primeira entrada no multiplayer aparece o perfil (foto, nome de usuário e cor favorita), que substitui o campo de nome. A cor favorita pinta a régua, os alertas no mapa e o nome nas rolagens de dados. Saves antigos migram sozinhos (os dados do nome passam ao ID na primeira entrada). Jogador offline com ficha aparece com o nome cinza e um ícone de offline. Nas Configurações: perfil e lista de campanhas visitadas (nome e imagem). Na aba de configurações da mesa, o mestre vê quem já entrou e pode remover os dados de um jogador ou de todos (com confirmação).
- **Iniciar Jogo com três caminhos:** "Criar nova mesa" (escolha do jogo, nome e agora uma imagem da campanha; sem imagem, o ícone do jogo, Pathfinder 2e ou Starfinder 2e), "Carregar mesa anterior" (imagem, nome, última abertura e quantos jogadores já entraram; carregar e apagar pedem confirmação; sem mesas salvas, só o botão de voltar) e "Jogo Rápido" (por enquanto avisa que ainda não há jogos de início rápido).
- **Confirmações:** fechar o app pelo X da janela ou pelo Sair do menu, o mestre sair da mesa e o jogador sair da partida multiplayer pedem confirmação. Com a mesa aberta, o mestre salva a campanha antes de fechar.
- **Armas dos catálogos completas:** 244 armas do PF2e (armas de fogo como bacamarte, pistola de pederneira, arcabuz e mosquete, e exóticas como katana e bengala-espada) e 23 do SF2e ganharam as regras de ataque que faltavam. Toda arma com dano vira ataque, nunca "consumir": a bengala-espada não é mais consumível, e bombas e granadas atacam pelo Golpe e gastam uma unidade. Armas mágicas que estavam como equipamento sem dano (ex.: Acessório do Infiltrador) viraram armas. As fichas antigas são corrigidas ao abrir a mesa.
- **Desempenho e FPS:** novas opções em Configurações > Desempenho: limite de quadros das animações (sem limite com VSync, 60 ou 30) e contador de FPS no canto da tela. As animações e o relógio da mesa andam pelo relógio do sistema, nunca pelo FPS.

## 1.12.1.1

### Principais adições
- **Multiplayer pela internet mais resistente (CGNAT, firewall, roteador sem UPnP):** quando a conexão direta pelo código falha, o jogo passa por um retransmissor público gratuito (MQTT, três servidores diferentes, um assume se outro cair), com tudo criptografado de ponta a ponta pela senha da sala. Ao mesmo tempo tenta IPv6 direto e o túnel UDP; usa o caminho direto quando abre em até 12 s e o retransmissor nos outros casos (ping mais alto, mas conecta). A janela do mestre mostra o estado do retransmissor. Também: ao entrar com o endereço e falhar, tenta pelo código; mesmo nome reconectando substitui a conexão antiga em vez de ser recusado; envio de arquivos espera a fila esvaziar em qualquer caminho.
- **Talentos de Arquétipo (PF2e e SF2e):** na escolha de talento de classe da subida de nível, "Talentos de arquétipo" troca a lista para os talentos de arquétipo (multiclasse e especialidades: 51 Dedicações no PF2e, 22 no SF2e); no talento de perícia mostra os de arquétipo com o traço Perícia. Cada talento diz de qual arquétipo é, e as regras são conferidas: precisa da Dedicação, outra Dedicação só depois de dois talentos do arquétipo atual, sem multiclasse da própria classe. Nomes, resumos e pré-requisitos traduzidos para PT. Nova seção "Arquétipos" no compêndio de regras.
- **Resetar Nível (mestre):** botão no canto superior direito da ficha, ao lado do nível. Volta a ficha ao nível anterior com as escolhas de antes (classe, talentos, perícias, atributos, magias); inventário, dinheiro, condições e anotações ficam. Depois o mestre dá um marco e o jogador escolhe de novo. Vale para subidas feitas a partir desta versão.
- **Escolhas travadas na ficha (PF2e e SF2e):** o que se escolhe na criação ou na subida de nível não muda mais na ficha do jogador: atributos, graus de perícia, escolhas da ancestralidade/herança, magias e habilidades próprias. O mestre continua podendo editar.
- **Aumentos de perícia na subida de nível:** novo passo "Perícias" (níveis 3, 5, 7...; ladino e investigador todo nível a partir do 2º), com o limite de grau por nível e a perícia extra quando a Inteligência sobe.

## 1.12.0.0

### Principais adições
- **Descanso:** ícone Zzz na barra lateral. Na exploração, jogadores pedem descanso e todos veem quem e quantos querem (outros podem entrar ou desistir); o mestre aceita ou recusa. Cada personagem gasta 1 suprimento; quem não tem não recebe o descanso. O mestre também pode forçar o descanso com suprimentos, dar um descanso sem suprimentos ou um descanso supremo (PV cheios e sem condições negativas, até em turnos e combate, para todos os personagens da campanha, com ou sem jogador). Os outros descansos valem só para personagens de jogadores que estão no jogo. O descanso recupera PV (Con × nível), espaços de magia, foco e usos diários, tira fatigado e reduz drenado e condenado. O resultado aparece no histórico. Jogadores não recuperam mais recursos à mão (descanso longo da ficha, recuperar espaços/foco e o botão Cura agora são só do mestre): só com descanso ou consumível dado pelo mestre. No editor de itens, consumíveis ganharam "Ao consumir, recupera": espaços/foco/usos diários, como um descanso ou como um descanso supremo.
- **Anotações:** novo painel Anotações na barra lateral. Cada jogador escreve as próprias, que ficam salvas na campanha entre as sessões; o mestre lê as de todos os jogadores e escreve anotações gerais (todos leem) e escondidas (só ele, nunca vão aos jogadores).
- **Objetivos:** novo painel Objetivos em forma de checklist. O mestre cria cada objetivo com título, descrição e recompensas, marca os concluídos (todos veem) e pode mostrar o objetivo atual na tela de todos ou tirar. Cada pessoa fecha a faixa só na própria tela com o X do canto superior esquerdo (e pode reabrir pelo painel). Objetivo secreto só o mestre vê. Concluir não entrega nada: as recompensas são dadas à mão pelo mestre.
- **Rolagem oculta do mestre:** no painel de dados, "Rolagem oculta" faz as rolagens do mestre só aparecerem para ele (com um olho riscado no histórico); os jogadores não as recebem. O valor pode ser arrastado para um token como dano ou cura, como as outras.
- **Sentidos e movimentos das criaturas explicados e funcionando:** no bestiário e na ficha (ancestralidade), cada sentido e deslocamento (visão no escuro, faro, sentido sísmico, sentir vida, ecolocalização, voo, natação, escalada, escavação, movimento desimpedido, andar sobre a água e outros, cerca de 30) abre com um toque o que é e o que faz no VTT. Na mesa: sentidos imprecisos (faro, sentido sísmico, sentir vida, sentir pensamentos...) mostram um contorno pulsando onde está a criatura que não se vê, respeitando quem cada um alcança (sentido sísmico não pega quem voa, sentir vida não pega constructos); ecolocalização e percepção às cegas mostram as criaturas no alcance mesmo no escuro; criatura sem visão não revela o mapa; movimento desimpedido não paga terreno difícil e andar sobre a água ignora a água como terreno difícil.
- **Mapa-mundi com zonas e mapas dentro de mapas (PF2e):** as zonas ganharam o visual e as ferramentas dos setores do Starfinder (contorno brilhante, formas retângulo/círculo/semicírculo/polígono, ímã nas zonas vizinhas, escolha de quem corta quem). Cada zona tem cor, ícone acima do nome (coroa, castelo, cidade, vila, floresta, árvore, montanha, vulcão, água, porto, deserto, neve, planície, templo, ruínas, perigo, acampamento, tesouro, destaque) e descrição. Zona com mapa próprio abre com dois cliques e pode ter sub-zonas, sem limite de níveis; zona sem mapa mostra a descrição. Caminho (Mundo › Zona › Sub-zona) e hierarquia completa compacta no canto do mapa. O mapa que o mestre abre é aberto para todos; jogadores podem descer mais, mas não subir acima de onde o mestre está.
- **Pontos de interesse:** o mestre põe pontos com ícone, nome e descrição em qualquer mapa; dois cliques (mestre ou jogador) mostram o que é.
- **Importar ficha do Pathbuilder 2e:** o JSON exportado pelo site (Export JSON) entra direto pelo "Importar ficha": ancestralidade, herança, antecedente, classe, atributos, proficiências, perícias, talentos, armas, armaduras, escudos, itens, dinheiro e magias. O que não existe nos catálogos do VTT entra como texto/item solto e aparece numa lista ao final.
- **Documentos (PDF):** novo painel Documentos. O mestre importa PDFs (livros, mapas, handouts) com título e capa; mestre e jogadores leem no VTT, página por página. Os PDFs vão aos jogadores pelo multiplayer.
- **Modo de desenho:** entrar no desenho fecha as outras janelas e esconde a hotbar do jogo; a ferramenta ativa aparece no canto superior direito (no lugar do relógio de turnos). Botão "Visualizar" para só mover a vista. Todos os painéis da hotbar (ferramentas, texturas, zonas, relevo, tamanho e os tópicos) podem ser reduzidos (—) ou fechados (X, que volta a só visualizar); reduzido, a ferramenta continua ativa. Texturas num painel próprio.
- **Imagem por token:** botão de imagem no anel do token (mestre): importar uma imagem só para aquele token (ex.: goblin macho e fêmea do mesmo bloco) ou voltar à da ficha.
- **Talentos e habilidades com efeito nas regras:** bônus fixos dos catálogos (cerca de 180 no PF2e) agora entram na ficha e nas rolagens: salvamentos, CA, Percepção, perícias, iniciativa, ataques e PV, com as regras de tipo de bônus (status, circunstância e item não somam). Bônus de dano por tipo também: o Queime! do goblin soma fogo às magias de fogo (metade do grau, mínimo 1) e às bombas e itens alquímicos de fogo (1/4 do nível do item). Bônus que dependem do alvo ou da situação continuam como lembrete para o mestre.
- **Habilidades de classe completas e em português:** as descrições das habilidades de classe e subclasse vinham cortadas numa linha com "…" (PF2e e SF2e); agora aparecem inteiras, com quebra de linha, e traduzidas (414 no PF2e, 239 no SF2e), incluindo mistérios, linhagens, patronos, escolas, conexões, paradoxos e estilos.

### Mudanças
- **Correção:** a aba Magias da ficha ficava cinza no Pathfinder 2e (a duração de 218 magias vinha em segundos, como número). Agora abre e mostra a duração como texto ("1 rodada", "10 minutos", "8 horas").
- **Proteções nas fichas:** uma magia, talento, habilidade ou item com dado fora do formato não apaga mais a aba inteira: só aquela parte vira um aviso e o erro vai para o registro (triângulo vermelho). Qualquer outra parte do app que falhe ao montar também mostra esse aviso no lugar do quadro cinza.
- Multiplayer: arquivos grandes (PDFs, mapas) vão em partes de 1 MB, até 400 MB, conferidos por SHA-256; imagens dos mapas das zonas e documentos entram nos arquivos enviados aos jogadores.
- Criação de personagem: corrigido o erro ao escolher subclasse (ou divindade) depois de fazer escolhas da ancestralidade/antecedente (PF2e e SF2e).
- Criação de personagem própria para cada sistema (Pathfinder e Starfinder têm passos e regras separados). Se uma escolha der erro, o criador volta ao estado anterior e avisa, em vez de travar.
- Ficha mais leve: habilidades e concessões são calculadas uma vez por atualização da tela (antes, uma vez por linha).
- As zonas agora usam o espaço da imagem do mapa (proporção dela); zonas antigas podem ficar levemente deslocadas em mapas não 3:2.

## 1.11.1.0

### Principais adições
- **Iluminação:** tocha, lamparina a óleo, lamparina de cristal, frasco de óleo e isqueiro no Pathfinder; lanterna e lanterna de cristal no Starfinder (categoria Iluminação do catálogo). Equipadas na mão, acesas, iluminam em volta do token: luz plena até o alcance (tocha/lanterna 4, lamparina 6, cristal 8) e penumbra por mais 7 quadrados, também na penumbra do ambiente. Na água, tocha e lamparina a óleo apagam; para reacender, óleo (gasta 1) e isqueiro, pelo inventário. Cristais e lanternas nunca apagam. Com luz acesa não dá para se esconder (nem fazer ataque furtivo), e o token fica sempre em luz plena (sem a meia-luz).
- **Ícones:** itens de iluminação com ícone próprio (tocha apagada quando apaga); item equipado continua com o próprio ícone; luz acesa ganha uma lâmpada brilhando no canto.
- **Visão:** visão no escuro mostra o que está sem luz em preto e branco; na penumbra a visão comum vai até 8 quadrados (visão na penumbra vê tudo). O mestre dá visão do diabo e visão verdadeira (com alcance) a qualquer token. A visão verdadeira enxerga o escuro em cor normal e desfaz na hora o disfarce de quem entra no alcance. Criaturas do bestiário e fichas (ancestralidade, talentos) com visão no escuro, visão no escuro maior (também vê na escuridão mágica), visão do diabo ou visão verdadeira já entram com elas no token.
- **Escuridão mágica e névoa:** textura "Escuridão mágica" no chão do modo de desenho; as magias Escuridão, Névoa e Nuvem Tóxica deixam a área no mapa pelos turnos da magia (6 s cada na exploração, uma rodada nos turnos). Escuridão é preta com fumaça e só a visão do diabo/verdadeira atravessa; ninguém vê através da névoa; dentro, sem visão especial, só a casa ao lado, e quem está dentro fica oculto.
- **Condição Disfarçado** (máscara): aplicada por Disfarce Ilusório e Manto do Enganador.
- **Turno do Mundo:** não volta sozinho para os jogadores; o mestre passa o turno. Aí a patrulha anda: cada trecho gasta uma ação e vai no máximo o deslocamento do token, sem teletransporte.
- **Ícones dos itens do PF2e** (100 ícones): armas, armaduras, escudos, alquimia, poções, pergaminhos, ferramentas e acessórios. Variações (runas, materiais, nomes próprios) usam o ícone do item mais parecido.
- **Suprimentos com ícone pelo estilo do jogo:** medieval no Pathfinder, sci-fi no Starfinder.
- **Hotbar de desenho mais enxuta:** a ferramenta (pincel, retângulo, polígono, círculo...) é escolhida no mesmo pop-up da textura; acima da hotbar aparece a ferramenta ativa (camada · ferramenta · textura). Tamanho do pincel e altura do terreno continuam com botões próprios. Sair do desenho é só pelo X vermelho (o botão "Voltar a mover" saiu).
- **Pontes com altura:** no botão de altura do terreno, a ponte ganha uma altura própria (ou a das bordas). Só quem está na altura da ponte ou acima a vê; embaixo, aparece a sombra dela. O mestre escolhe de que altura olha o mapa no seletor abaixo do relógio de turnos.
- **Selecionar o grid à mão** no mapa importado: arraste uma casa (quadrado ou hexágono) sobre uma casa da imagem e puxe os cantos; linhas fracas mostram o grid pela imagem toda. O grid fica do mesmo tamanho e a imagem estica.
- **Setores do mapa estelar:** nome no meio do setor (também em formas côncavas); o setor cortado passa a ter os cantos na borda nova; prévia do círculo, retângulo e semicírculo antes do 2º clique; o canto vizinho acende ao passar o mouse e o clique encaixa nele (no celular, o 1º toque destaca e o 2º confirma).

## 1.11.0.0

### Principais adições
- **Mapas importados (imagem):** o mestre importa um mapa pronto para baixo da grade e ajusta: pixels por quadrado (ex.: 15), largura e altura separadas, grade cobre a imagem, esticar a imagem na grade, encaixar sem deformar, calibrar desenhando uma caixa sobre um quadrado da imagem, mover de 1 px ou ¼ de casa, aumentar/diminuir 1%, opacidade e força das linhas da grade. A imagem vai para os jogadores como os outros arquivos da campanha.
- **Zonas e muros invisíveis:** terreno difícil, intransitável e terreno normal desenhados por cima do mapa, e muro invisível ou vidro invisível (bloqueia o passo e deixa ver, para a névoa). Os jogadores não veem nada; o mestre vê as zonas coloridas e os muros tracejados.
- **Relevo em formas livres:** montanhas, platôs e abismos seguem a forma desenhada (pincel, círculo, polígono), com a parede de relevo acompanhando o contorno em vez de subir em quadrados. As casas continuam valendo para as regras.
- **Editor de mapas só pela hotbar de desenho**, embaixo da mesa, no estilo de um app de desenho: a barra lateral do editor saiu. Tópicos em ícones abrem um painel por cima (mapa, grade e imagem; opções da ferramenta e texturas; gerar e limpar; terreno por casa e luzes; ambiente), depois as camadas (Chão com cubo, Líquidos, Relevo e rampas, Muros com tijolos, Objetos, Zonas invisíveis), as ferramentas, textura, nível de relevo, pincel/espessura, encaixe, desfazer, concluir e sair.
- **Porta simples no mapa de imagem:** desenhada como um muro marrom; o jogador a até 3 m clica para abrir (vira um pontilhado branco) e fecha de novo. Abrir/fechar porta como jogador gasta uma ação em turnos.
- **Tochas dão luz:** personagem com tocha equipada na mão ilumina 6 m em volta do token; o mestre acende/apaga a tocha de NPCs humanoides pelo anel do token (ícone de fogo).
- **Setores galácticos com formas e encaixe:** polígono, retângulo, círculo e semicírculo; ímã que gruda nos cantos e bordas dos setores vizinhos e, no polígono, segue a borda do vizinho entre dois cantos dele (sem vãos). Se um setor novo invadir outro, o mestre escolhe: o novo corta o anterior, o anterior corta o novo, ou remover o novo.
- **Camadas de desenho** (tópico Camadas da hotbar): criar, renomear, subir/descer, esconder e apagar. O chão novo vai para a camada marcada, as de cima cobrem as de baixo e a borracha só apaga a camada marcada; camada escondida não aparece nem vale para as regras.
- **Relevo como desenho próprio:** a camada Relevo pinta só a altura (pincel, retângulo, círculo, polígono, rampa, borracha), sem repintar o chão.
- **Modo do mapa: tiles ou imagem.** Mapas novos começam vazios (blank). Ao passar para imagem, o tileset normal é apagado (com confirmação e desfazer) e só ficam zonas, muros invisíveis e objetos.
- **Ícones dos itens do SF2e** (100 itens) no inventário, compêndio, baús e hotbar.
- **Tokens não dividem casa:** dois tokens nunca ficam no mesmo lugar (nem no movimento livre do mestre). Tokens grandes arrastados na diagonal encaixam na diagonal da grade mais próxima, e a régua conta pelo centro do token.
- **Hotbar nova (estilo BG3)** para o token selecionado, de personagens e criaturas: retrato da ficha à esquerda; recursos em cima (ações, reação, espaços por círculo, foco), e clicar num recurso mostra só o que o usa; regiões separadas por divisórias vermelhas (Comuns, aba com o nome da classe e os grupos de magia, Itens com quantidade, Especiais, Reações e alternáveis); navegação embaixo com categorias, barra Personalizada e trava; sub-abas que trocam a barra por um momento para escolher círculo, custo variável (ex.: Cura com 1 a 3 ações) ou como usar o item (beber ou arremessar); relógio do turno à direita, que em turnos/combate acende ao passar o mouse e faz Caminhar com um clique. Ataques mudam com o equipamento; só aparece o que dá para usar em combate.
- **Ações básicas do remaster:** Rastejar, Levantar-se, Deitar-se, Saltar, Soltar, Perceber Intenções, Escapar, Apontar, Desviar o Olhar, Voar, Escavar, Nadar, Escalar, Conter Queda e Agarrar a Beirada, mais as manobras Agarrar, Empurrar, Derrubar, Desarmar, Reposicionar, Desmoralizar, Fintar, Acrobacia Evasiva e Criar Distração. Aparecem conforme os deslocamentos e as condições (quem só escava não salta; caído pode se levantar).
- **Reações configuráveis:** Golpe Reativo/Ataque de Oportunidade pode perguntar, ser sempre usado ou nunca. **Alternável** de ataques não letais.
- **Tiers de item com aura:** incomum (branco), raro (amarelo), épico (roxo), mestre (azul), lendário (vermelho) e amaldiçoado (roxo escuro); itens comuns só com o ícone. Tier automático pela raridade, pelo grau (SF2e) e pelo nível do item mágico; o mestre troca na hora de dar ou no editor. Itens mágicos chegam **não identificados** aos jogadores (aura arco-íris) e o mestre revela direto no inventário do jogador. Base pronta para ícones próprios por item.
- **Mapa estelar (SF2e): extras dos planetas e setores.** Planetas podem ter anéis, cinturão de meteoritos gerado pela semente e até 6 luas com cores próprias e superfície gerada como a dos planetas, todos girando em órbita (o que passa atrás some atrás do planeta). Setores galácticos: contorno marcado no mapa com brilho na cor escolhida e faixas diagonais descendo por dentro; um clique destaca, outro desmarca, e dois cliques abrem a descrição com a lista de corpos celestes do setor.
- **Salto em arco e dano de queda:** Saltar acende na mesa as casas de chegada; o arco sobe até 1 nível + 1 a cada 2 de FOR e alcança 1 a 3 casas pelo Deslocamento. Pula abismos, sobe em plataformas e desce sem rampa. Cair 4 níveis ou mais dá metade da queda em pés de dano e Caído. No movimento livre do mestre, a mesa pergunta se aplica o dano (dá para desligar nas configurações).
- **Relevo de -10 a +50** (um nível = um bloco), com botões e barra no editor; a ponte virou um pincel próprio. Mapas antigos abrem iguais.
- **Baú do viajante:** o mestre pode trancar (jogadores guardam, mas não retiram) e o baú cresce em páginas quando enche.
- **Anel de botões do token:** ao selecionar um token, botões aparecem em volta dele, em sentido horário: pontos de vida (dano/cura), abrir ficha, atitude (Amigável/Neutro/Hostil), rolar com atributos, bônus condicional do mestre (próxima rolagem ou CA, dura uma rodada), condições, esconder dos jogadores, movimento atual e configurações. O painel do canto da mesa saiu; nome, cor, luz, visão no escuro, translúcido, voo, imagem e remover ficaram nas configurações do token.
- **Roda de condições** com os ícones novos e busca por nome (filtra enquanto digita): 10 por página (5 em cima, 5 embaixo), setas embaixo, valor ajustável (Amedrontado 3), nunca negativo. No computador, passar o mouse explica a condição; no celular, o 1º toque mostra e o 2º aplica. A maioria das condições cai 1 por turno em turnos/combate.
- **Ficha:** classe e ancestralidade não mudam mais depois da criação (nem pelo mestre); multiclasse aparece como "Guerreiro 1, Mago 1, Clérigo 2"; nova aba **Habilidades** com tudo, e a aba Classe só com o que a classe dá.
- **Criação de personagem:** as etapas seguem em ordem e mudar uma etapa anterior apaga as escolhas das seguintes.
- **Mochilas e carga:** espaço "Costas (mochila)" na ficha; carga máxima 10 + FOR positiva; mochilas de viajante (+2), aventureiro (+5), militar (+10) e mágica (sem limite) no compêndio. Mochila só pesa quando não está equipada.
- **Aviso de erro em qualquer tela:** triângulo vermelho no canto inferior esquerdo abre "Um erro foi detectado" com as últimas 100 linhas do registro e o "?" com erros frequentes (antivírus bloqueando arquivos e como liberar).

### Mudanças
- D&D 5e removido do app (os PDFs de referência continuam na pasta Assets).
- A hotbar antiga deu lugar à nova.
- Compêndios enxutos: saíram equipamento de aventura, serviços, estruturas, materiais e itens assistivos; no SF2e também sistemas de segurança, itens virtuais e peças de nave.
- Builds organizadas em `builds/<versão>/{Windows,Linux,Android}`.

### Correções
- Sair do modo de desenho do mapa volta direto a mover tokens, sem clique extra.
- Músicas automáticas voltaram a tocar para o mestre (só tocavam para os jogadores).
- Multiplayer: mudanças do mestre em PV, condições, movimento e bônus não são mais desfeitas pela ficha do jogador.
- SF2e: o ataque desarmado padrão era o lançador de discos (à distância); agora é o punho. Criaturas sem golpe corpo a corpo próprio ganham um ataque desarmado.

## 1.10.1.0

### Principais adições
- **Baús no mapa:** no editor, a camada Objetos agora tem, além das portas, os baús sci-fi (comum e de armas). Na mesa, o baú selecionado ganha contorno branco e abre um inventário de até 16 espaços.
  - O mestre abre qualquer baú a qualquer momento; jogadores só com um token seu corpo a corpo (vale também em combate).
  - Mestre: arrastar itens do compêndio para um espaço, escolher item manualmente, mover entre espaços, renomear, ajustar dinheiro e gerar conteúdo por recompensa de nível, valor médio, compra a partir de um valor ou totalmente aleatório.
  - Jogadores: guardar e retirar itens e dinheiro, arrastando da própria mochila. Tudo passa pelo mestre uma vez só, como no baú do grupo.
- **Baú do viajante em espaços**, no mesmo visual do inventário. O mestre não gera mais itens dentro dele: é o inventário compartilhado dos jogadores.

### Correções
- Criação de ficha: opções que ficavam travadas (herança, talentos, perícias e magias) depois de voltar etapas ou trocar classe/ancestralidade agora podem ser escolhidas de novo.
- Seleção de jogos abre sem travar: os sistemas são montados em segundo plano e ficam em cache; a lista de campanhas também é lida fora da tela.

## 1.10.0.0

### Principais adições
- **Baú do grupo:** um baú por campanha, compartilhado e salvo, para itens e dinheiro. Na exploração, o menu do item ganhou Separar pilha, Dar a um jogador, Dividir entre jogadores e Enviar ao baú; no baú, Retirar para a ficha. A divisão sugere partes iguais com o resto na origem, e dá para editar antes de confirmar.
  - Cada transferência é aplicada uma vez só pelo mestre, mesmo com clique repetido, reconexão ou desfazer; dois jogadores pegando o mesmo item ao mesmo tempo não duplicam nada. Fora da exploração as ações ficam bloqueadas.
  - Itens equipados são desequipados antes de sair; runas, cargas, material, itens dentro de recipientes e identificação vão junto.
- **Catálogos completos de itens do PF2e (6.177) e do SF2e (1.438)** no compêndio, com traços (filtro e explicação), raridade, preço de lote, Volume, publicação e graus. Itens antigos mantêm o ID; o equipamento de nave continua.
- **Ficha do compêndio em português:** todos os nomes e descrições dos itens traduzidos, com tipo, preço e resumo em PT. Efeitos que o app ainda não aplica aparecem marcados.
- **Gerador de recompensas:** pela tabela do sistema e nível, com semente, cotas restantes do nível, raridades permitidas e dinheiro. A prévia é editável e vai para o baú ou para uma ficha com uma confirmação.
- **Criar itens a partir do compêndio ou em branco**, com prévia bilíngue e comparáveis, e **Manufatura** com CD, talentos exigidos por sistema, materiais e decisão do mestre.

## 1.9.0.0

### Principais adições
- **Catálogos completos do Pathfinder 2e:** 54 ancestralidades (com as 18 heranças versáteis disponíveis para todas), 547 antecedentes, 29 classes e 3.753 talentos, vindos dos catálogos consolidados. Criar, salvar, reabrir e subir de nível usam esses dados.
  - Anão e Animal Desperto continuam com os mesmos IDs, heranças, talentos e atalhos; fichas antigas abrem sem perder nada.
  - Escolhas reais de cada classe (ex.: campo de pesquisa do Alquimista, escola arcana do Mago) e dos antecedentes (atributo, perícia, Saber). Trocar uma escolha refaz a ficha sem acumular benefícios.
  - Tabela da classe (progressão e espaços de magia por grau) no assistente e na aba Classe.
- **Tudo dos catálogos do PF2e em português:** nomes, descrições, ações, gatilhos, requisitos, tabelas e rótulos de escolha (cerca de 22 mil textos). As regras continuam as mesmas nos dois idiomas; o que não tiver tradução aparece em inglês.
- **Catálogos completos do Starfinder 2e:** ancestralidades, antecedentes e classes com o assistente de criação por etapas.
- **Desempenho:** arrastar tokens não redesenha mais a mesa inteira; abrir painéis, rolar dados e marcar magias na ficha não reconstroem a mesa; seleção de magias mais leve.

- **Conhecimento único:** todo Saber (Lore) dado por antecedente, talento ou divindade treina uma só perícia, Conhecimento. Não é mais preciso dar nome a cada Saber.

### Correções
- Perícia escolhida no antecedente (ex.: Scholar) agora é aplicada na ficha.
- Loja de equipamento inicial não estoura em telas baixas.

## 1.8.1.0

### Principais adições
- **Ancestralidades estruturadas do PF2e Remaster: Anão e Animal Desperto.** Heranças, habilidades e talentos com regras de verdade, em PT e EN:
  - Escolhas na criação (tamanho, variante de nadador, ataque natural) e nos talentos (sentidos, Saberes, segundo ataque), salvas na ficha.
  - O seletor de talentos confere os pré-requisitos e mostra o que o mestre precisa liberar (incomum/raro).
  - Deslocamentos, sentidos, resistências, PV, ataques naturais no lugar do punho, familiaridade com armas, magias inatas e itens (Adaga de Clã, trocada pela Pistola de Clã) entram sozinhos e nunca duplicam; remover o talento desfaz.
  - Ações dos talentos na hotbar com frequência, movimento (Alçar Voo, Marcha pelas Minas...), teste simples, condições e reações fora do turno.
  - Fichas antigas de anão passam para a versão nova sozinhas.
- **Habilidades na ficha, ações na hotbar (estilo Baldur's Gate 3):** toda habilidade aprendida ou concedida fica na ficha para consulta. A hotbar mostra só as ações que essas habilidades dão. Uma habilidade pode dar nenhuma, uma ou várias ações, e a escolha vem dos dados da habilidade, não de palavras do texto.
  - Vale para personagens (classe, talentos e ancestralidade) e para criaturas.
  - Cada habilidade e cada ação tem um ID fixo. Traduzir ou renomear não quebra a ligação nem os atalhos da aba Custom. Atalhos antigos salvos pelo nome passam para o ID sozinhos.
  - Fichas antigas, que só têm a descrição, continuam com todas as habilidades na ficha.
- **Sopro de dragão jogável na mesa:** clicar no sopro na hotbar da criatura abre a mira em **cone** (ou **linha**) saindo do token. A prévia mostra a área e marca cada alvo atingido, com a chance de falhar na resistência.
  - Tamanho, custo, resistência, CD, dano e recarga vêm da ação, e mudam de um sopro para outro. Os 51 sopros do bestiário da 5e já têm esses dados.
  - O custo é gasto uma vez, não importa quantos alvos. Cancelar a mira devolve a ação.
  - O dano é rolado uma vez para a área. Cada alvo faz a própria resistência e recebe o dano do seu resultado (5e: metade se passar; PF2e/SF2e: graus de sucesso). Resistências, imunidades e condições de quem falha (quando o sopro tem) também entram. Não há rolagem de ataque.
  - O histórico mostra o dano rolado e, para cada alvo, o resultado da resistência e o dano aplicado. O resultado é sincronizado com a mesa sem ser resolvido duas vezes.
  - **Recarga (5e):** depois do sopro, a criatura rola 1d6 no começo de cada turno. O botão volta quando cai no valor da recarga.
- **Áreas acesas na grade para tudo que tem área:** magias (Bola de Fogo, Cone de Frio, Relâmpago, Nuvem Fétida...) e ações de habilidades usam a mesma mira do sopro.
  - O alcance aparece em volta de quem conjura e as casas atingidas ficam iluminadas na grade (quadrada ou hexagonal). Cada alvo dentro mostra a chance de falhar.
  - No computador, a área segue o cursor antes do primeiro clique. O 1º clique fixa a área, e o 2º no mesmo ponto confirma. No celular, o 1º toque mostra e o 2º confirma.
  - Formas: esfera, explosão, cilindro e círculo como raio; cubo e quadrado como quadrado; cone e linha apontados a partir de quem conjura; emanação em volta dele. Tokens grandes são atingidos se qualquer casa deles estiver na área.
- **Habilidades ativáveis:** clicar aplica o efeito na ficha até o fim indicado na habilidade: até o próximo teste válido, até o começo do seu próximo turno, ou até clicar de novo. Exemplos: Fúria, Ataque Descuidado, Defesa Paciente, Retomar o Fôlego (cura) e Surto de Ação (ação extra).
- **Benefícios situacionais:** vantagens que só valem numa situação (Resiliência Anã contra veneno, Sentido de Perigo, Explorador Natural no terreno favorito...) ficam na ficha. Na rolagem certa, a ficha pergunta se a condição vale e aplica o benefício marcado.
- **Ficha, aba Classe:** traços da ancestralidade aparecem junto das habilidades. Cada habilidade mostra o custo da ação que dá, um raio quando ela tem ação na hotbar e as condições dos benefícios situacionais.
- **Menu do item no inventário:** um clique num item abre as ações possíveis: Consumir (se der), Equipar, Arremessar, Descartar, Descrição e Voltar. O mestre também tem "Adicionar mais ao stack" (itens que empilham) e "Remover do inventário".
  - **Arremessar** custa 1 ação: fecha a ficha, mira no mapa e faz um ataque a distância com Força. Acertando, causa o dano do item (o da arma, ou 1d4 improvisado). O item é gasto acertando ou não; cancelar a mira devolve a ação.
- **Botão "Movimentação" na hotbar:** um botão só abre a lista de modos (andar, voar, nadar, escalar, cavar) com o que resta de cada um. Trocar de modo é uma **ação livre**.
- **Ícones de custo nas magias e habilidades:** ação, ação bônus, duas e três ações, reação e ação livre aparecem como ícones no lugar do texto ("Duas ações"), na ficha de magias, nos detalhes da magia, nas habilidades de classe, nos talentos e no level-up.

### Correções
- **Carga na 5e:** personagens começavam com sobrepeso, porque o peso dos itens do compêndio (em libras) entrava como quilos. Agora é convertido para kg, e os itens já guardados nas fichas são corrigidos uma vez, ao abrir o inventário.
- **Carga no PF2e/SF2e:** não consegui reproduzir a capacidade parada ao subir a Força (nos testes ela muda na hora). O cabeçalho do inventário agora também mostra a partir de quanto você fica sobrecarregado.
- **Movimento infinito ao trocar de modo:** cada modo de movimento agora tem o seu próprio limite por turno. Voltar a um modo usa o que sobrou dele, em vez de reiniciar.
- **Itens de duas mãos** aparecem nas duas mãos. Desequipar (ou trocar o item de uma das mãos) devolve um item só para a mochila.
- **Itens equipáveis não empilham mais:** armas, armaduras, escudos, anéis e afins ficam cada um na sua casa. Pilhas antigas são separadas sozinhas.
- Só o mestre aumenta a quantidade de uma pilha.

## 1.8.0.0

### Principais adições
- **Ícones novos em todos os sistemas:** 142 ícones de atividades e 138 de magias, com molduras novas (quadrada para ações, redonda para magias, hexagonal para habilidades de classe e versões divinas douradas para conteúdo divino) e ícones de custo novos (1, 2 e 3 ações, reação, ação livre, ação bônus, especial, espera e interação).
  - Não existe mais diferença entre ícone principal e auxiliar: o principal fica na frente e o auxiliar atrás. Quando um só não basta, os dois se combinam (ex.: Ataque Furtivo = ataque corpo a corpo + esconder-se).
  - **Magias coloridas pelo tipo de dano principal:** fogo laranja, força vermelho, elétrico azul, gelo ciano, necrótico verde-ácido claro, e assim por diante. Magias de dano juntam a forma (onda, explosão, projétil, feixe) com o elemento.
  - **Ações e habilidades coloridas pelo efeito:** vermelho para ataque, azul para recuperação, verde-água para defesa, verde para movimento, roxo para furtividade, amarelo para percepção, rosa para social, lilás para magia, âmbar para itens, dourado para bônus e laranja para reações.
- **Voar, nadar, escalar e cavar como ações de movimento:** cada modo que a criatura ou a ficha tem vira um botão na hotbar (grupo "Movimento"). Eles não gastam ações, só trocam o deslocamento que resta pelo do modo (na 5e, o que já foi andado sai do novo deslocamento). No PF2e/SF2e, trocar com movimento sobrando é grátis; sem movimento, o modo funciona como um Caminhar (1 ação).
  - Voar passa por cima do relevo e não paga terreno difícil, escalar e cavar atravessam desníveis, e nadar ignora o terreno difícil da água.
  - Os deslocamentos vêm da ancestralidade, herança, habilidades, talentos e efeitos ativos das fichas, e do bestiário para as criaturas.
- **Reações por gatilho (ataque de oportunidade):** em turnos e combate, quem sai do alcance corpo a corpo de um inimigo sem se desengajar provoca. O jogador que pode reagir recebe um pop-up para atacar ou deixar passar (gasta a reação, ataca com a arma da mão principal). Quando o jogador foge de uma criatura, o pop-up vai para o mestre.
  - **Desengajar** (5e) e **Passo** (PF2e/SF2e, 1 casa) não provocam.
  - No PF2e/SF2e, só reage quem tem Golpe Reativo / Ataque de Oportunidade.
- **Armas e mãos:**
  - Armas de duas mãos ocupam as duas mãos e impedem o escudo.
  - Armas versáteis (5e) e de duas mãos (PF2e) mudam o dano quando usadas com as duas mãos.
  - Ancestralidades com mais braços (ex.: kasatha no SF2e, 4 braços) seguram mais itens de duas mãos.
  - Arma na mão secundária sempre aparece na hotbar (ex.: espada na principal e arco na secundária).
  - **5e:** atacar com a mão principal tendo uma arma corpo a corpo na secundária já faz o 2º ataque com a ação bônus.
  - Em turnos e combate, trocar o equipamento gasta 1 ação (todos os sistemas).
- **Aba Custom na hotbar:** no computador, arraste armas, magias e ações das outras abas para ela (ou para o nome da aba). O botão + escolhe da lista (também no celular). Botão direito (ou segurar, no celular) tira o atalho. Os atalhos ficam salvos na ficha.
- **Mestre arrasta valores dos dados para os tokens:** o total de uma rolagem (ou o dano) na barra de dados pode ser arrastado até um token, que abre "Danificar" ou "Curar". Cancele com o botão direito ou com o X no canto superior esquerdo.
- **Régua corrigida:**
  - **Computador:** clicar e arrastar mede; um clique sem arrastar faz o ping. Com Alt, o mesmo.
  - **Celular:** toque no ponto A e depois no ponto B para medir; tocar duas vezes no mesmo ponto faz o ping.
- **PF2e/SF2e: "Passada" agora se chama "Caminhar".** Clicar no contador de movimento da hotbar faz Caminhar (1 ação). A régua só mede distância.
- **Ícone de interação:** no computador, passar o mouse sobre algo que dá para usar agora (uma porta ao alcance) mostra o ícone de interação ao lado do cursor.
- **Habilidades passivas com pop-up:** ao começar o combate, as passivas que disparam aí (auras, "ao rolar iniciativa") aparecem sobre o token, no registro e num cartão rápido para o mestre.
- **Criação e evolução em etapas obrigatórias:** a criação de personagem só termina com todas as etapas completas (perícias e magias na quantidade exata). O level-up virou um passo a passo em ordem: classe (com multiclasse), habilidades de classe, subclasse, talentos (PF2e/SF2e), aumentos de atributo e magias novas, com Voltar/Próximo.
  - **Magias novas no level-up:** conjuradores escolhem as magias e truques que aprendem no nível, só da lista da própria classe e até o nível de magia que alcançam.
- **Tipo de conjuração na ficha de magias:** cada classe conjuradora mostra se é de **preparo** ou **espontânea**, e o contador "Preparadas n/máx" respeita o limite da classe.
  - Em exploração, conjuradores de preparo trocam as magias preparadas à vontade; em turnos e combate, as preparadas ficam travadas.
- **Tradução PT:** todas as descrições de magias e habilidades de classe do D&D 5e e as classes e magias do Starfinder 2e agora estão em português.
- **Base do editor de ações e habilidades:** padrão de ação (alcance, forma da área, d20, ataque ou teste de resistência, atributo, partes de dano) e de habilidade ("Nome, Passiva/Ativa/Reação/Extra, Condição, Efeito"), com habilidades só de interpretação (RP) reconhecidas.

### Correções
- Glitch visual (caixas de erro) ao selecionar tokens de algumas criaturas.
- Ícones de ações e magias centralizados, sem ficar um abaixo do outro.

## 1.7.0.0

### Principais adições
- **Líquidos (camada nova no editor):** água rasa (levemente transparente), água funda, oceano, pântano, lava e ácido, sempre por cima do chão e com as mesmas ferramentas dele, mais o **Rio**.
  - O rio vai do primeiro ponto por quantos pontos o mestre quiser. A textura e os riscos de correnteza descem do começo ao fim, e as curvas são suavizadas.
  - Os líquidos são animados numa camada própria (só ela é redesenhada a cada quadro).
  - Desenhos da mesma textura que se tocam viram um corpo só, sem emendas.
  - Um token com metade ou mais do corpo dentro de um líquido está em terreno difícil.
- **Lava e ácido brilham:** ficam sempre claros quando visíveis. O centro é luz total e a luz cai até 0 (lava 10, ácido 5).
- **Relevo direto no chão:** ao pintar o chão, escolha o "Relevo atual" (-3 a +3, padrão 0, ou "Manter") e a textura da parede de relevo, no estilo dos editores de RTS. As quinas na diagonal fecham a parede em volta dos platôs.
  - As paredes de relevo se montam sozinhas, com a textura escolhida. As naturais (rocha, terra, areia, rocha maligna) têm borda ondulada e as de concreto e aço, reta.
  - Paredes de relevo bloqueiam quem anda, mas quem voa passa.
  - O relevo não bloqueia a visão, a não ser que o token esteja logo ao lado de um penhasco mais alto. O alcance escondido cresce com a altura (+3 esconde até 3 casas).
  - +3 pintado sobre relevo negativo vira uma ponte, sem paredes.
  - **Rampas (camada própria):** uma linha de centro de casa a centro de casa tira as paredes por onde passa, e os tokens sobem e descem de nível por ela. A borracha da camada apaga só as rampas.
  - **Abismo (-4):** paredes descendo até um fundo de fumaça preta. Token empurrado pelo mestre para o abismo cai e morre.
- **Gerador de mapas ("Gerar novo"):**
  - **Gruta:** natureza com montanhas, relevos, rampas, rios e às vezes uma lagoa.
  - **Tundra:** a mesma ideia, com neve.
  - **Deserto:** areias com cânions, cujas paredes só se sobem por rampas.
  - **Caverna:** agora tem relevo, rampas, poços de abismo e rios de água, ácido ou lava.
  - **Masmorra:** ilhas cercadas de abismo (inacessíveis a pé) e salas secretas sem entrada, para onde o mestre leva os tokens se os jogadores acharem a passagem.
  - **Cidade:** as casas têm sala e quartos, com portas internas.
  - Rampas ligam todos os níveis gerados, para nada ficar fora de alcance.
- **Combate com relevo:**
  - Não há ataque corpo a corpo entre níveis diferentes (quem voa alcança).
  - Ataques à distância e de magia do alto contra quem está embaixo têm vantagem.
  - O relevo tapa a linha de tiro. Quem está no alto precisa ir até a beira para acertar quem se encosta na parede de baixo.
- **Cobertura:**
  - **D&D 5e:** uma criatura do tamanho de quem atira (ou maior) no caminho do tiro, amiga ou não, fantasma ou não, dá +2 na CA do alvo.
  - **Pathfinder 2e e Starfinder 2e:** nova ação básica **Pegar cobertura**. Com um muro, uma criatura do tamanho do atirador ou um objeto na diagonal da linha, a cobertura é parcial (+2). Com uma criatura bem no meio, é completa (+4). Se o atirador tem linha reta livre, não dá para pegar cobertura. Dura até se mover ou atacar.
- **Tiles novos dos Assets:** madeira quebrada, escombros e escombros de sucata (terreno difícil), teias (terreno difícil), carne e ossos, rochas infernais, cinza vulcânica, grama da morte, grama de pântano, grama congelada e neve.
- **Novo pop-up de tiles próprios:** nome em PT e EN, roda de cores, padrão, luz emitida, propriedades e tags e subtags livres (tag:subtag).
  - "Intransitável" agora é **intransitável em terra** (quem voa passa).
  - Nova propriedade **Morte:** a criatura empurrada para o tile vai a 0 PV, e o jogador morre, a não ser que voe ou levite.
- **Tonalidade:** botão com roda de cores RGB para mudar o tom de uma textura no mapa, e "Restaurar tonalidade".
- **Régua e alerta (botão novo junto dos ícones de todos):**
  - Arraste do ponto A ao ponto B para medir a distância na grade. Ao soltar, a medida some. No computador, segurar Alt liga a régua na hora.
  - Um clique num ponto (toque duplo no celular) com a régua ou com Alt marca o ponto para todos: círculos que se expandem e um pino flutuando, por até 3 s.
  - Quem não enxerga a casa, ou está com ela fora da tela, vê setas apontando para o alerta. O mestre vê seta só para alertas fora da tela.
  - Toque duplo no botão escolhe a cor do seu alerta.
- **Trapaças do mestre (barra lateral):** mover tokens para qualquer lugar do mapa sem gastar turno nem movimento.
- **Seleção múltipla do mestre:** arraste com o botão esquerdo no vazio para desenhar uma caixa, como num RTS. Ela seleciona os tokens que não são de jogador, sem hotbar, e arrastar um deles move o grupo em formação. O botão direito ou do meio arrasta a vista.
- **Modo de edição:** com o editor de mapas aberto, uma linha RGB contorna a área do VTT, inclusive a divisa entre a barra lateral e a mesa. Um X no canto superior esquerdo sai da edição. Enquanto isso, o mestre não mexe nos tokens e o tempo da mesa fica parado para todos.

### Outras mudanças
- Opção "Voando / levitando" no token: passa por paredes de relevo, por terreno intransitável em terra e sobre abismos, sem pagar terreno difícil.
- O movimento na mesa conta o terreno difícil em dobro, e a régua do arrasto mostra o custo real.
- As miniaturas da lista de mapas mostram líquidos e relevo.
- Desfazer no editor agora vale para todas as camadas.

### Desempenho
- O que está fora da tela não é desenhado nem animado: líquidos e rios desenham só a parte à vista e param de animar quando nenhum está na tela, o fundo de espaço do "Vazio" faz o mesmo, e tokens longe da vista não são montados.
- Com a janela minimizada, as animações da mesa e dos relógios param.

## 1.6.2.0

### Principais adições
- **Tile "Vazio" (espaço):** na camada do chão, o Vazio abre um buraco no mapa e mostra o espaço, com três camadas de estrelas que flutuam e cintilam e se movem em parallax quando a mesa é arrastada ou ampliada. Ninguém entra numa casa de Vazio.
- **Bordas suaves no pincel:** o pincel e as linhas do chão esmaecem nas beiradas, para transições como grama, terra, areia e água. Dá para desligar em "Bordas suaves".
- **Linhas retas no chão:** a ferramenta "Reto" agora também existe na camada do chão. Ela pinta uma faixa da largura do pincel, de vértice em vértice.
- **Encerrar muros e linhas:** o botão direito do mouse encerra na hora, e dois cliques no último ponto também.
- **Portas abertas:** clicar na própria imagem da porta aberta também a fecha (o clique no vão continua valendo).

## 1.6.1.0

### Principais adições
- **Relógio de turno sempre rodando:** o relógio da hotbar não depende mais do token se mover. Na exploração ele gira sem parar, completa uma volta a cada 6 s (marcas de segundo, ponteiro e um pulso na virada) e fica no mesmo compasso para mestre e jogadores. Em turnos e combate, um anel com um pedaço por participante mostra a rodada e de quem é a vez (verde quando é a sua). O mestre também vê o relógio no canto da mesa, e os jogadores em turnos e combate.
- **Portas por tamanho de criatura:** a área da porta em relação a uma casa decide quem passa, mesmo com muro cobrindo a maior parte da casa. 5%: minúsculas; 10%: pequenas; 20%: médias. Grandes precisam de uma porta com pelo menos 2 casas de largura, e criaturas maiores não usam portas. O mestre vê o tamanho e quem passa na edição da porta.
- **Loja da criação de personagem:** filtros "Valor" (esconde o que custa mais que o dinheiro inicial, ligado por padrão) e "Só essenciais" (armaduras, armas, escudos e itens de cura).
- **Mapas novos começam com grama:** os tiles antigos de exemplo saíram, e todo mapa novo vem coberto de grama.
- **Edição presa ao grid:** pincel, formas, muros e portas não podem mais ser desenhados fora da grade do mapa.

### Desempenho
- A mesa desenha chão, muros, portas e grade numa imagem em cache e só refaz quando o mapa muda.
- Geometria dos muros, luz e névoa ficam em cache por versão do mapa e só são recalculadas quando o mapa ou os tokens que veem mudam.
- O cálculo da área visível ficou até 24 vezes mais rápido (em mapas de laboratório, de 120 ms para 5 ms).

## 1.6.0.0

### Principais adições
- **Editor de mapas novo (ícone de paleta):** o navegador de mapas ficou separado da edição. O mapa agora é desenhado em três camadas, livres da grade (a grade só conta para movimento e alcance):
  - **Chão:** pincel, retângulo (com encaixe na grade), círculo (centro e raio) e polígono (vértices), com 18 texturas de fantasia e sci-fi.
  - **Muros:** sempre acima do chão. Reto (cada toque continua do vértice anterior), retângulo e polígono vazados, círculo e curva (dois pontos, mova para entortar e toque para confirmar), com escala de espessura e 11 texturas.
  - **Objetos:** portas simples ou duplas presas a dois vértices de muro (a porta abre um vão no muro sozinha). Uma seta mostra o lado em que ela abre e o toque seguinte confirma. A porta pega a espessura do muro e pode ser editada pelo mestre: textura, trancada, aberta, pode ou não abrir, lado de abertura.
  - **Desfazer** os últimos 5 passos e **Limpar camada**.
- **Portas na mesa:** jogadores a 1 casa abrem e fecham portas com um toque (se ela abrir e não estiver trancada); o mestre abre e fecha qualquer porta. Porta fechada bloqueia passagem, visão e luz.
- **Muros de verdade:** não se atravessa muro nem porta fechada. Uma casa coberta em 40% ou mais por muro fica sólida. Vidro bloqueia a passagem mas deixa ver.
- **Névoa precisa:** a névoa de guerra e a luz são cortadas exatamente pelos muros e portas, não mais casa a casa.
- **Gerador aleatório de mapas:** Cidade (grama, ruas de terra, casas com piso de pedra ou madeira, portas e janelas de vidro), Masmorra (salas, corredores, salas circulares e portas, algumas trancadas), Caverna (salões e caminhos tortuosos com abismos) e Laboratório (corredores e salas sci-fi com portas e vidro). A borda do mapa fica murada, menos na cidade, onde a muralha da vila fica além do mapa.
- **Sistema de tiles novo:** as texturas ficam em `assets/tiles/<camada>/` e cada uma tem tags de geração (cidade, masmorra, caverna, laboratório) e papéis (rua, interior, exterior, destaque, janela). O terreno especial casa a casa (água, lava, abismo e tiles próprios) continua e fica por cima do chão.
- **Multiplayer:**
  - Imagens importadas pelos jogadores não somem mais: ficam salvas nos arquivos da campanha do mestre.
  - O jogador guarda os arquivos da campanha (imagens, áudio, itens) numa pasta temporária. Ao reconectar, o mestre confere o que ele já tem e manda só o que é novo.
  - Os últimos 5 nomes usados aparecem numa seta no campo de nome.
  - Tela da sala: o mestre primeiro e os jogadores abaixo, com o ping de cada um. Embaixo ficam as configurações da sala: código, senha e abrir ou fechar a sala. Os jogadores também veem a lista.
  - Reconexão automática quando a conexão cai. Se não der, volta para a tela de conexão com o erro.
- **Fichas no multiplayer:**
  - Sem campo de dono: a ficha criada por um jogador já é dele.
  - O mestre entrega uma ficha a um jogador presente pelo menu da ficha.
  - Enquanto espera, o jogador pode pedir uma ficha que já usou nessa campanha, e o mestre vê "X quer utilizar ficha de Y, permitir?".

## 1.5.1.0

### Principais adições
- **Proficiências da classe:** aparecem na escolha da classe ao criar a ficha e na aba Classe da ficha (armaduras e armas). No PF2e e no SF2e, cada classe agora traz suas proficiências, e o guerreiro já começa especialista em armas simples e marciais.
- **Itens iniciais pela proficiência:** a loja (PF2e/SF2e) e as escolhas do kit (5e) mostram só armas e armaduras que a classe sabe usar. A opção **Mostrar todos os itens** libera o resto.
- **CA atual à vista:** um selo com a CA fica no topo da ficha, no resumo de equipamento e acima dos espaços de equipamento do inventário.
- **Itens de leitura:** ao criar um item, o mestre escolhe entre **Item de jogo** e **Item de leitura**. O de leitura é uma nota, carta ou livro com nome, texto livre e quantas páginas quiser; dois cliques abrem o leitor página por página.
- **"Você recebeu X":** quando o mestre dá um item, o jogador vê um pop-up com o que recebeu (e pode ler na hora se for um item de leitura).
- **"Turno de X":** a cada turno passado ou pulado, uma faixa com fonte decorada aparece no meio da mesa. No modo por turnos, o turno das criaturas aparece como **Mundo**.

### Correções
- **Economia do PF2e:** os preços dos itens estavam 100 vezes maiores (um item de 1 po custava 100 po), e os jogadores mal conseguiam comprar. Os 1.149 itens agora custam o valor certo em po, pp e pc, e um teste confere cada preço com o texto do Archive of Nethys. O SF2e e a 5e já estavam certos.
- **Atualizador:** o app atualizava e continuava dizendo que era a versão antiga, oferecendo a mesma atualização sem fim. Agora:
  - A versão do código e a do pacote são conferidas por teste.
  - O download confere o tamanho e o SHA-256 informados pelo GitHub.
  - No Windows, a cópia é refeita até o executável instalado bater com o baixado.
  - Ao abrir, o app confere se chegou na versão baixada e avisa se a atualização não foi concluída.
- **Modo por turnos:** quem estava escondido e pulava a vez não recebia o turno de novo depois do Mundo. No modo por turnos, todos os jogadores sempre entram na ordem e o Mundo devolve a vez sozinho.

## 1.5.0.0

### Principais adições
- **Modos de turno e combate:**
  - Em turnos, os jogadores rolam iniciativa e NPCs, criaturas e objetos agem juntos no turno do **Mundo**; sem jogadores, o mestre pula a vez.
  - Em combate, só quem entrou na luta participa. Fora da sua vez, o jogador não mexe no token nem na hotbar.
- **Ataques com alvo:** o alcance aparece em volta do token. O 1º clique destaca o alvo e mostra a chance de acerto (vermelho até 30%, branco até 70%, verde até 95%). O 2º clique rola contra a CA, mostra o dano e tira os PV do alvo.
- **Magias com alvo e área:** a área fica destacada e cada criatura dentro dela faz a salvaguarda. Ataques mágicos rolam contra a CA e curas devolvem PV. Dados de área, salvaguarda, ataque e dano foram adicionados às magias dos 3 sistemas.
- **Hotbar nova:**
  - Botões com ícone e moldura por tipo: azul magia, vermelho ataque, amarelo classe, claro comum, cinza indisponível.
  - Passar o mouse mostra o nome; segurar mostra o resumo, e nas magias o pop-up completo.
- **Ações sempre à vista:** os ícones de ação, ação bônus e reação ficam ao lado do relógio. Na exploração, as ações gastas voltam a cada 6 segundos e o relógio pisca ao reiniciar.
- **Contador de movimento:** em turnos e combate, ele substitui o relógio e o token não anda além do que resta. No PF2e e no SF2e, o movimento vem da ação Passada. Segurar o contador abre as regras de movimento.
- **Criaturas do mestre no combate:**
  - Elas andam só o deslocamento delas, gastam ações e atacam com alvo.
  - Passam a vez para o próximo da iniciativa.
  - No modo turnos, agem no turno do Mundo, que espera o mestre encerrar.
- **Linha de visão:** uma linha pontilhada liga quem ataca ao alvo e fica vermelha quando algo sólido atrapalha. Ataques e magias que pedem visão não podem ser confirmados assim.
- **Iniciativa viva:** quem morre sai da ordem; quem volta à vida entra no fim.
- **Texto flutuante** sobre o token atingido: o dano sobe devagar na cor do tipo (branco comum, laranja fogo, rosa psíquico...), e "CRÍTICO!" ou "ERRO CRÍTICO!" aparece em vermelho com brilho.
- **Flanqueio no PF2e/SF2e:** dois inimigos em lados opostos deixam o alvo desprevenido (-2 na CA) automaticamente.
- **Habilidades de classe descritivas:** em vez de ir para o histórico, abrem um pop-up explicando a habilidade. Se ela custa ação, ação bônus ou reação, um botão com o ícone do custo gasta o recurso. Efeitos que a ficha entende (vantagem, bônus na CA, +dano corpo a corpo, como na Fúria) entram depois que o mestre aprova.
- **Esconder-se:**
  - A ação deixa o jogador "escondendo": quem está escondido não entra quando o combate começa e tem vantagem nos ataques.
  - Ao entrar no campo de visão de uma criatura, rola Furtividade contra a Percepção dela. Na penumbra sem visão noturna, ela rola com desvantagem; no escuro, não vê.
  - Visto ou depois de atacar, o jogador entra no fim da iniciativa.
  - Enquanto escondido, o botão Esconder-se vira **Revelar-se**.
- **Ataque surpresa:** atingir uma criatura hostil fora do combate avisa o mestre, que pode iniciar o combate. Se o atacante estava escondido, as criaturas hostis perto ficam surpresas e passam o 1º turno sem ações nem movimento. Quem surpreendeu rola a iniciativa com vantagem. Errar o ataque surpresa também avisa o mestre, mas sem surpresa.
- **Desfazer:** o jogador desfaz a própria última ação (devolve o gasto); o mestre desfaz a última ação ou o último turno inteiro.

### Outras adições
- **Confirmação do alvo** mostra só a % de acerto, com seta verde para vantagem e vermelha para desvantagem; a vantagem entra na rolagem.
- **Ataques múltiplos no PF2e/SF2e:** a penalidade é aplicada sozinha pelo número de ataques já feitos, sem escolher o Golpe.
- **Ações só gastam quando feitas:** cancelar ou trocar o alvo devolve a ação, o espaço de magia e os usos do item (o movimento já andado não volta).
- **Desprevenido à vista:** "!" amarelo no canto superior esquerdo do token, e o mestre liga/desliga desprevenido e as outras condições direto na hotbar da criatura.
- NPCs que entram em combate perdem o caminho programado.
- Ícones auxiliares com o mesmo tamanho do principal, na frente ou atrás dele, com 50% ou 100% de opacidade (campos `auxBehind` e `auxOpacity` no JSON).
- **Pop-up de magia na ficha** (segurar ou tocar no "i"): custo, alcance, área, duração, ataque ou salvaguarda com o atributo, e o dano com a cor do tipo (fogo laranja etc.), também destacado no texto.
- Criaturas do D&D 5e usam o modificador de atributo como salvaguarda quando o bestiário não traz o valor.
- Rolagens com bônus negativo funcionam no combate.

## 1.4.2.0

### Principais adições
- **Fichas: exportar, importar e apagar.** A ficha vai para um arquivo `.hubsheet.json`, com o token e o retrato embutidos, e pode ser aberta em outra mesa. Só o mestre apaga fichas.
- **Equipamento inicial do D&D 5e:** na etapa de itens, o jogador escolhe as opções do kit da classe ("(a) cota de malha ou (b)..."), inclusive armas de uma categoria. Os pacotes entram com o conteúdo na ficha.
- **Personagem novo já equipado** em todos os sistemas: armadura, a arma de maior dano máximo e o escudo, quando cabe.
- **Heranças versáteis do PF2e** (Aiuvarin, Dromaar, Changeling, Nefilim, Dhampir, Duskwalker) em todas as ancestralidades.
- **Tradução:** nomes de todas as habilidades de classe e de todas as magias do D&D 5e (319) e do PF2e (629, incluindo as de foco).

## 1.4.1.0

### Principais adições
- **Criação de personagem:**
  - Nova etapa de subclasse para as classes que escolhem no 1º nível.
  - Nova etapa de talentos iniciais (ancestralidade e classe) no PF2e/SF2e.
  - Nova etapa de magias para conjuradores: truques, magias de 1º círculo e, no PF2e/SF2e, magias de foco à parte, com o nome de cada classe (composição, domínio, epifania, distorção...).
  - Atributos recomendados para a classe com estrela e brilho verde.
- **Hotbar nova:** imagem do token à esquerda, abas Padrão, Ataques, Classe e Magias (magias por círculo, com os usos restantes) e barra de rolagem.
- **Relógio de turno:** em combate mostra a rodada e de quem é a vez; na exploração gira uma volta a cada 6 segundos, sincronizado com as patrulhas dos NPCs.
- **Tokens com movimento fluido:** nada de teleporte, nem nas patrulhas nem ao mover.
- **Base do combate:** fichas e criaturas como combatentes, ataque contra CA, salvaguarda contra CD, graus de sucesso (Paizo) e crítico no 20 (5e), resistências, fraquezas e imunidades.

### Outras adições
- Habilidades com um nome só e efeito por subclasse (ex.: Canalizar Divindade) mostram a parte de cada subclasse na ficha.
- Ficha arrastada pelo mestre para o mapa sempre entra com a tag Jogador.
- Traduções: resumos das heranças, traços raciais e nomes de subclasses.
- Loja inicial: corrige a lista vazia quando o catálogo ainda carregava.

## 1.4.0.0

### Principais adições
- **Multiplayer pela internet sem servidor nem VPN:** o jogador entra só com o código e a senha da partida.
  - O app procura primeiro na rede local e, se não achar, pela internet.
  - Pela internet, usa a rede pública de pares do BitTorrent (a "DHT") só para os computadores se encontrarem pelo código. Depois os dois abrem o caminho nos roteadores ao mesmo tempo ("hole punching") e conversam direto.
  - Os dados vão por um túnel UDP próprio, com entrega confiável e criptografia (ChaCha20-Poly1305) com o código e a senha da partida.
  - A janela "Abrir partida" mostra se a conexão direta está pronta.
- **Criação de personagem em etapas:**
  - Nome, com um botão de dado para nome aleatório. A lista de nomes é editável em `Documentos/HubAugusto/names.json`.
  - Raça e sub-raça/herança, com descrição, aparência, traços e o que a raça ganha ao subir de nível.
  - Classe, com a função no jogo, os atributos principais, os PV por nível e as perícias da classe.
  - Atributos, com os atributos principais da classe em destaque.
  - Perícias treinadas: as da classe já vêm marcadas, e o jogador escolhe as outras (PF2e/SF2e: quantidade + modificador de INT).
  - Equipamento: kit da classe ou loja do dinheiro inicial, com armaduras, armas e escudos primeiro.
  - Todo personagem novo ganha um pacote de suprimentos (para as futuras regras de descanso). No D&D 5e, também um pergaminho de Revivificar.
- **Aba Roleplay na ficha:** imagem do token, imagem por extenso, motivações e objetivos, história familiar, backstory, personalidade, defeitos e características físicas. O token agora aparece na parte principal da ficha.
- **Sistemas reorganizados:**
  - `system.json` é o sistema original (em inglês), com as regras.
  - `_actions.json` guarda as ações e magias; `_bestiary.json`, as criaturas.
  - As traduções ficam em `translations/<idioma>.json` e só trocam nomes e descrições.
  - No multiplayer, o mestre manda as regras originais e cada jogador aplica a própria tradução.
- **Idioma:** botão de idioma no menu do hub, com "Automático" (usa o idioma do computador). Nas configurações da campanha, a tradução do sistema fica salva para sempre e vale para todo sistema que tiver essa tradução.

## 1.3.5.2

### Principais adições
- **Jogos salvos em versões antigas são atualizados:** ao abrir um jogo de uma versão anterior, um aviso explica que ele será atualizado. Antes, o app guarda uma cópia do arquivo antigo em saves/backups. A atualização preserva fichas, mapas, itens e anotações, e o que não puder ser convertido fica guardado como estava, sem ser apagado. Jogo salvo numa versão mais nova também é avisado antes de abrir.
- **Multiplayer mais leve:**
  - Ao entrar, o mestre não manda mais o arquivo de regras inteiro (vários MB no Starfinder 2e). Como o jogador tem a mesma versão do app, recebe só o nome do sistema e uma impressão digital, e usa as regras que já tem. O arquivo inteiro só vai quando é um sistema customizado ou diferente.
  - Durante a partida, cada atualização leva só as partes da campanha que mudaram para cada jogador, em vez da campanha inteira.

## 1.3.5.1

### Principais adições
- **Login do último servidor:** a tela de entrar numa partida já vem preenchida com o nome, o código, a senha e o endereço do último servidor. Os dados ficam num arquivo temporário que é apagado ao fechar o app.

## 1.3.5.0

### Principais adições
- **Multiplayer pela internet:**
  - O app pede ao roteador para abrir a porta da partida sozinho (UPnP) e mostra ao mestre o IP público para passar aos jogadores.
  - Quando o roteador não abre a porta, ou quando a operadora não dá IP público (CGNAT), a janela "Abrir partida" explica o que fazer.
  - O mestre também aceita conexões por IPv6, que muitas vezes chegam direto, sem abrir porta. O jogador pode digitar um endereço IPv6.
- **Erros de conexão claros:** em vez de "TimeoutException", o jogador vê o motivo (mestre sem resposta, porta fechada, conexão recusada, endereço errado).

### Correções
- **Android:** o APK não tinha permissão de internet, então não conectava a nenhuma partida.
- **Entrada pela internet:** as imagens e músicas iam todas junto com a mesa, e o tempo de espera estourava em conexões mais lentas. Agora a mesa chega primeiro e os arquivos vêm um a um logo depois.
- O anúncio da partida na rede local sai por todas as placas de rede, o que ajuda com VPN, Hamachi e Wi-Fi com cabo ao mesmo tempo.
- iOS: aviso de uso da rede local, exigido para encontrar partidas.

## 1.3.4.1

### Principais adições
- **Desempenho:**
  - O menu inicial não desfoca mais o fundo animado a cada quadro, e o título para de ser redesenhado depois da introdução.
  - O fundo animado dos menus roda a 30 quadros por segundo.
  - Na mesa, cada token tem a própria camada de desenho: arrastar um token não redesenha os outros.
- **Linux com NVIDIA (imagem ampliada num canto da janela):** o contorno é adicionar o app à Steam como jogo não Steam e abrir por lá (anotado no README).

### Outras adições
- Linux: modo de diagnóstico de tela (`HUB_DEBUG_METRICS=1`) e `HUB_SAFE_WINDOW=1` para abrir sem o controle de janela.

## 1.3.4.0

### Principais adições
- **Caído e morte na ficha:** no D&D 5e, testes de resistência contra a morte (3 sucessos ou 3 falhas, 1 natural conta duas, 20 natural volta com 1 PV, dano caído conta falha, dano massivo mata). No Pathfinder 2e e Starfinder 2e, Morrendo, Ferido e Condenado, com teste de recuperação (CD 10 + Morrendo) e morte em Morrendo 4 − Condenado. Tudo é aplicado sozinho ao cair a 0 PV e ao ser curado.
- **Tag "Jogador" nos tokens:** tokens de jogadores ganham um selo azul, são sempre aliados e nunca recebem caminho programado. Tokens antigos de jogadores são convertidos automaticamente.
- **Música de combate:** a vantajosa toca quando uma criatura hostil cai a 0 PV, e a desvantajosa quando um token de jogador cai a 0 PV. As duas voltam para a música de combate comum com uma transição suave, alguns segundos antes de acabar.

### Correções
- **O app não trava mais com as músicas automáticas no Windows.** O plugin de áudio mandava eventos fora da thread certa; agora usamos uma versão corrigida dele.
- NPCs e monstros não andam o caminho programado enquanto o mestre está editando o token (menu aberto, token selecionado ou modo de edição).

## 1.3.3.1

### Principais adições
- **Tradução** dos nomes de todos os 1.230 talentos do Starfinder 2e. O seletor de talentos e a ficha mostram o nome em português, e a busca aceita o nome em português ou em inglês.

## 1.3.3.0

### Principais adições
- **Anel de PV ao redor do token:** a parte cheia começa no topo e diminui em sentido anti-horário (verde → amarelo → vermelho), com o resto em preto; com 0 PV o anel fica todo preto e aparece uma caveira cinza.
- **Adicionar itens ao inventário (mestre):** escolher um item do sistema, um item customizado salvo ou criar um novo, que fica salvo na aba de itens customizados.
- **Consumíveis:** itens de cura, munição, comida e poções não vão para os espaços de equipamento; com duplo clique aparece "Consumir". Cura e remoção de condições valem para quem usou; os outros só diminuem a quantidade.
- **Tradução** dos nomes de todos os 1.117 itens do Starfinder 2e.

### Outras adições
- Aba de itens customizados organizada por classificação.
- Tokens de jogadores são sempre aliados e não recebem caminho programado.

## 1.3.2.0

### Principais adições
- **Lista de fichas** na barra lateral com a imagem do token e o nome; clique duas vezes para abrir a ficha inteira (também com duplo clique no retrato da hotbar, para mestre e jogadores).
- **PV no contorno do token:** verde com vida cheia, vai ficando vermelho e vira preto com uma caveira quando o personagem ou criatura cai.
- **Mapa ativo para os jogadores:** o mestre escolhe qual mapa os jogadores veem e pode olhar ou editar outro mapa sem trocar o deles.
- **Mapa centralizado** ao abrir a campanha; quando o mapa ativo muda, cada jogador vê o mapa centralizado no próprio token. Botão "Centralizar" no canto da mesa.

## 1.3.1.0

### Principais adições
- **Efeitos sonoros de dados escolhidos pelo usuário:** nas configurações dentro do jogo, cada um escolhe um arquivo de áudio para a rolagem (toca quando o d20 começa a girar) e outro para o crítico (toca depois que o 20 natural aparece), ou fica sem som. O app não traz sons próprios.
- **Volume de efeitos sonoros** nas configurações do hub e dentro do jogo.
- Tradução para o português das descrições das habilidades de classe e das magias e dos nomes das criaturas do Starfinder 2e.

## 1.3.0.3

### Correções
- **Linux (Ubuntu com Wayland):** o desenho ficava preso no tamanho inicial, num canto inferior esquerdo da janela, com o resto preto e os cliques fora do lugar. A causa era o app mudar o tamanho da janela (tamanho salvo ou tela cheia) antes de desenhar o primeiro quadro; agora isso só acontece depois. O renderizador Skia passa a ser usado no Linux por ser mais estável nos drivers de vídeo.
- Removido o ajuste de escala forçada da 1.3.0.2 (não era a causa); a opção Escala da interface continua nas configurações.

## 1.3.0.2

### Correções
- **Linux com escala de tela (HiDPI, 125%/150%/200%):** o quadro do app era desenhado num tamanho diferente do da janela (parte da tela preta ou cortada). Agora o app roda com escala 1 no GTK e o tamanho da interface é ajustado pela nova opção **Escala da interface** nas configurações (75% a 200%).

## 1.3.0.1

### Correções
- **Linux:** o app desenhava só num canto da janela (o resto ficava preto) em sistemas com Wayland, como o WSLg. Agora usa X11/XWayland por padrão; quem quiser forçar Wayland pode usar `GDK_BACKEND=wayland`.

## 1.3.0.0

### Principais adições
- **Iluminação estilo Minecraft:** cada fonte começa em 15 e perde 1 por casa; num mapa escuro, 1–7 é penumbra e 8–15 é luz clara. Tiles podem emitir luz com a tag "luz:X" (a lava emite 8). Calculada só quando o mapa ou as tochas mudam.
- **Disposição das criaturas** (Amigável, Neutro, Hostil) e novas regras de combate: só começa com jogadores no mapa; entram jogadores, aliados, hostis a até 12 casas e neutros forçados pelo mestre. Cores na iniciativa (verde, vermelho, amarelo).
- **Caminhos programados:** pelo duplo clique o mestre grava pontos; o token anda a cada 6 s na exploração, um passo por turno no modo de turnos e um passo no próprio turno em combate.
- **Tokens com tamanho:** minúsculo menor, grande 2x2, enorme 3x3, colossal 4x4.
- **Itens de cura e de nave:** medkits tratam ferimentos, medpatches e elixires curam PV, soros dão PV temporários (botão Usar); seção própria de itens de nave no Starfinder.
- **Executável para Linux (x86_64).**

### Outras adições
- Correção do travamento ao criar NPCs.
- Tiles novos: vidro (barra a passagem, deixa ver), chão de metal, parede de aço e lava. A árvore saiu da paleta (vai para a futura camada de objetos).
- Ícones de iluminação (sol, meio sol, sol apagado) e de penumbra nos tokens; no escuro, os jogadores só veem aliados e outros jogadores.
- O mestre arrasta a ficha do jogador para o mapa para criar o token (o botão "Adicionar token" saiu).
- Gerador de masmorras escolhe chão e muros e marca o mapa como exploração.
- A régua de movimento não fica mais escondida atrás da barra superior.
- Seção de Ajuda na barra lateral, para jogadores e mestre.
- Tradução para o português dos nomes das habilidades de classe e das magias do Starfinder 2e.

## 1.2.0.0

### Principais adições
- **Compêndio de itens** na barra lateral para todos: 527 itens do Starfinder 2e, 657 do Pathfinder 2e e 599 do D&D 5e, com busca por tipo, preço, nível e a tabela de graus. Só o mestre entrega itens aos personagens.
- **Dinheiro no inventário:** cobre, prata, (electro), ouro e platina no D&D e no Pathfinder; créditos no Starfinder.
- **Equipamento inicial na criação de ficha:** kits iniciais no D&D 5e; loja com o dinheiro inicial no Pathfinder (15 po) e no Starfinder (150 créditos).
- **Compêndio de criaturas com abas** Existentes, NPCs e Customizadas, e criação de NPCs e criaturas pelas regras de criação (nível + função: bruto, soldado, atirador, conjurador...).
- **Hotbar do mestre segue o token selecionado:** personagem ou criatura (ataques com penalidade de ataques múltiplos, habilidades e ações); sem token, sem hotbar.

### Outras adições
- Glossário de 44 habilidades de criaturas em português e regras de criação de criaturas no painel de regras (Starfinder e Pathfinder).
- A armadura vestida saiu da aba principal da ficha: agora é só pelo inventário.
- Jogadores não adicionam itens no inventário (só o mestre).
- Tradução para o português de armas, armaduras e traços do Starfinder 2e e das subclasses dos três sistemas.

## 1.1.0.0

### Principais adições
- **Starfinder 2e completo pelo guia de regras:** 8 classes (incluindo Mecânico e Tecnomante) com habilidades e subclasses, 453 magias, 121 armas, 43 armaduras e os 7 graus de equipamento (Comercial a Paragão), que mudam ataque, dano, CA e salvaguardas.
- **Compêndio de monstros** na barra lateral: 380 criaturas do Starfinder 2e, 840 do Pathfinder 2e e 334 do D&D 5e. O mestre arrasta a criatura para o mapa e o token já nasce com PV e ficha; no Pathfinder e no Starfinder dá para usar a versão fraca ou forte.
- **Hotbar estilo BG3:** testes, ataques com a mão principal e secundária, ações básicas (Passada, Esconder-se...), magias e ações de itens. Em combate, cada atalho gasta as ações do turno.
- **Subir de nível com assistente:** habilidades de classe do novo nível, escolha de subclasse, pop-up de busca de talentos e aumentos de atributo com + e -. Só o mestre dá XP e marcos.

### Outras adições
- Itens customizáveis podem conceder ações e magias (com usos por dia) e alterar perícias.
- Ctrl+C / Ctrl+V de tokens para o mestre, com a opção "Remover seleção ao colar token".
- Verificação de versão nova no GitHub ao abrir o hub (atualiza só com a sua confirmação).
- O multiplayer barra a entrada de quem está com uma versão diferente da do mestre.
- Novas regras do Starfinder 2e no painel de regras: modos de jogo, subir de nível, graus, magias e combate de naves.

## 1.0.0.0
- Primeira versão: hub, fichas automatizadas (D&D 5e, PF2e, SF2e), mesa virtual com névoa e luzes, multiplayer em rede local, dados 3D, mapas, mapa-mundi e estelar, playlists, grade hexagonal e gerador de masmorras.
