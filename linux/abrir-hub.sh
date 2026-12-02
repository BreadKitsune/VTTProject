#!/bin/bash
# Abre o Hub Augusto VTT. Em alguns Linux com placa NVIDIA, a imagem do app
# aparece ampliada num canto da janela. O overlay da Steam corrige isso, então,
# se a Steam estiver instalada, este script abre o app com ele.
# Para abrir sem o overlay: HUB_NO_STEAM_FIX=1 ./abrir-hub.sh
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OVERLAY="$HOME/.local/share/Steam/steamrt64/gameoverlayrenderer.so"
[ -f "$OVERLAY" ] || OVERLAY="$HOME/.steam/steam/ubuntu12_64/gameoverlayrenderer.so"
if [ "$HUB_NO_STEAM_FIX" != "1" ] && [ -f "$OVERLAY" ]; then
  export LD_PRELOAD="$OVERLAY${LD_PRELOAD:+:$LD_PRELOAD}"
fi
exec "$DIR/hub_augusto_vtt" "$@"
