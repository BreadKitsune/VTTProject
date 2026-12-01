# Hub bizarro de Tabuleiros Virtuais de Augusto! — Plano por etapas

## Etapa 1 — Fundação e tela inicial ✅ (esta entrega)

- App Flutter para Windows, Linux, Android e iOS, com textos em PT e EN.
- Introdução: 0,5 s de tela preta, dois flashes de 0,1 s (com tremida), título
  dourado sobre fundo desfocado que encolhe e sobe para o topo, e depois flutua.
  O ritmo fica todo em `IntroTiming` (`lib/ui/home_screen.dart`). Clique ou tecla pula.
- Música do menu ("Azazel – Can't Stop Coming") em loop, com fade de entrada.
- Menu: Iniciar Jogo, Entrar em Jogo, Sair, e engrenagem de configurações.
- Configurações: modo de tela (janela, janela em tela cheia, tela cheia) e
  tamanho da janela (desktop), Volume geral, Volume do menu, idioma e Créditos.
- Sistemas em JSON lidos da pasta `games` (embutida, `Documentos/HubAugusto/games`
  e ao lado do .exe). D&D 5e (com condições de BG3, como Reverberação), PF2e e SF2e.
- Campanhas: nova campanha, carregar jogo salvo, autosave a cada 5 minutos, save
  com cópia do sistema para guardar itens e inimigos personalizados por campanha.
- Tela de campanha provisória: regras do JSON com popups de termos (passar o mouse
  no desktop, tocar no celular) e rolador de dados (`1d20+5`, `4d6kh3`, `2d20kh1`).
- Hostear (código de 8 caracteres e senha de 4+) e Entrar em Jogo (nome, código,
  senha e tela de carregamento de assets) já com interface e validação; a rede
  em si fica para a etapa 4.

## Etapa 2 — Fichas automatizadas ✅

- Motor de regras guiado por JSON (fórmulas em `derived`, proficiência, perícias,
  salvaguardas, classes, ancestralidades) para 5e, PF2e e SF2e.
- Criação de personagem; na 5e, atributos por compra de pontos (BG3), 4d6
  descartando o menor, arranjo padrão ou manual, com bônus +2/+1.
- Armaduras da 5e (leve, média, pesada, escudo, Defesa sem Armadura, proficiência
  por classe, requisito de FOR, desvantagem em Furtividade).
- Condições com efeitos automáticos (penalidades tipadas, vantagem/desvantagem,
  falha automática, acúmulos da Reverberação).
- Level up por XP ou marco, bloqueado nos modos por turnos e combate.
- Barra de ações inferior estilo BG3 (recolhível no celular), menu contextual de
  atributo com perícias e graus de proficiência, economia de ações por turno.
- Armaduras do PF2e (Player Core) com penalidades automáticas.
- Inventário com espaços de equipamento, carga e itens investidos (Paizo).
- Criador de itens do mestre: armas base, +X (5e) ou runas/nível (Paizo), raridade,
  traços, dano extra e efeitos ao acertar; ataques na barra de ações.
- Pendente para depois: subclasses, talentos, magias, armas e armaduras do SF2e.

## Etapa 3 — Mesa virtual (estilo Roll20 + BG3)

- Mapa em grade com tokens ligados às fichas; régua de distância (metros/pés).
- Importação de imagens para tokens (e mapas/tilesets) só pelo DM, por segurança e
  organização; jogadores escolhem entre as imagens que o DM já importou.
- Exploração livre, modo por turnos e combate com iniciativa e economia de ações.
- Criador de mapas com tilesets.
- Fog of war dinâmico e iluminação (ambiente + fontes de luz).
- Dado 3D customizável (cor, arestas grossas vibrantes, preenchimento).

## Etapa 4 — Multiplayer (topologia em estrela)

- DM hospeda a sala (código + senha); jogadores conectam com nome.
- Sincronização de mapa, tokens, fichas e rolagens; entregar ficha/token a um jogador.
- Tela de carregamento real de assets antes de entrar.
- A definir com você: só rede local (LAN) ou também pela internet (precisa de
  um servidor de retransmissão ou abrir porta no roteador do DM).

## Etapa 5 — Áudio do jogo

- Playlists por link (YouTube, SoundCloud, Spotify). Atenção: Spotify e YouTube
  só tocam pelos players oficiais deles (embed/SDK); vamos avaliar o que funciona
  em cada plataforma.

## Etapa 6 — VTT simples e Wargames

- VTT simples: tokens e organização rápida, sem automação de regras.
- Wargames: tipo (Warhammer completo, skirmish, Starcraft TMG...), mapas,
  pontos/dinheiro iniciais e compra de unidades.

## Como rodar e compilar

```
cd Projeto
flutter pub get
flutter run -d windows        # ou: flutter run (Android conectado)
flutter test
flutter build windows         # build\windows\x64\runner\Release\hub_augusto_vtt.exe
flutter build apk             # build\app\outputs\flutter-apk\app-release.apk
flutter build linux           # precisa ser feito no Ubuntu
flutter build ios             # precisa ser feito num Mac com Xcode
```

No Linux, o áudio usa GStreamer (`sudo apt install libgstreamer1.0-dev
libgstreamer-plugins-base1.0-dev gstreamer1.0-plugins-good`) e o controle de
janela precisa de `libgtk-3-dev libx11-dev libxi-dev`.
