# Hub bizarro de Tabuleiros Virtuais de Augusto!

Mesa virtual (VTT) em Flutter para RPGs e, futuramente, wargames. Windows, Linux, Android e iOS, em português e inglês.

## Baixar

Veja a última versão em [Releases](https://github.com/BreadKitsune/VTTProject/releases):

- **Windows:** `HubAugusto-windows-x64.zip` (extraia e abra `hub_augusto_vtt.exe`)
- **Android:** `HubAugusto-android.apk`
- **Linux (x86_64):** `HubAugusto-linux-x64.tar.gz`, quando disponível

O app verifica se há versão nova ao abrir e só atualiza se você confirmar. No multiplayer, todos precisam estar na mesma versão.

## Versionamento

`X.Y.W.Z`: X = adição extrema (novo sistema ou jogo), Y = adição grande, W = adição notável, Z = correções e adições pequenas.

## Sistemas incluídos

- **D&D 5e:** regras do System Reference Document 5.1 (CC-BY-4.0), via dnd5eapi.co.
- **Pathfinder 2e** e **Starfinder 2e:** regras compatíveis sob a ORC License da Paizo, com dados do Archives of Nethys. Textos resumidos com palavras próprias.

Este projeto não é afiliado à Wizards of the Coast nem à Paizo Inc.

## Desenvolvimento

```
flutter pub get
flutter test
flutter build windows --release
flutter build apk --release
```

Os sistemas de jogo são definidos em JSON na pasta `games/` (veja `games/README.md`).

## Linux com placa NVIDIA: imagem num canto da janela

Em alguns Linux com placa NVIDIA (principalmente com dois monitores), a imagem do app aparece ampliada no canto inferior esquerdo da janela, e o resto fica preto. Os cliques continuam funcionando nos lugares certos. Para contornar:

- Abra o app pelo script `abrir-hub.sh`, que vem na pasta do app. Se a Steam estiver instalada, ele usa o overlay da Steam, que corrige o desenho.
- Ou adicione `hub_augusto_vtt` à Steam como "jogo não Steam" e abra por lá.
