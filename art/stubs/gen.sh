#!/bin/sh
# Исходники заглушек листа: FLUX.1 schnell (Apache-2.0) через открытый вход Space
# evalstate/flux1_schnell. Пиксельная манера — её выбор 05.11.2026.
# Уже скачанное не заказывается снова. Предел бесплатной видеокарты Hugging Face —
# около трёх заказов в сутки без учётной записи; при отказе строка «НЕТ КАРТИНКИ».
#
#   sh art/stubs/gen.sh            (из папки E:\vi\pilot)
#
# Затем: tools/stubs.gd -> Texture.gd --stubs -> --import (см. moss_stub.json).

DIR="$(cd "$(dirname "$0")" && pwd)/src"
API="https://evalstate-flux1-schnell.hf.space/gradio_api"
mkdir -p "$DIR"

gen() {
  out="$DIR/$1.webp"
  if [ -s "$out" ]; then echo "есть $1"; return 0; fi
  body=$(printf '{"data":["%s",%s,false,1024,1024,4]}' "$3" "$2")
  eid=$(curl -s -m 60 -X POST "$API/call/infer" -H "Content-Type: application/json" -d "$body" | sed -n 's/.*"event_id": *"\([^"]*\)".*/\1/p')
  if [ -z "$eid" ]; then echo "НЕТ ЗАДАНИЯ: $1"; return 1; fi
  res=$(curl -s -m 300 -N "$API/call/infer/$eid")
  url=$(printf '%s' "$res" | grep '^data:' | tail -1 | sed -n 's/.*"url": *"\([^"]*\)".*/\1/p')
  if [ -z "$url" ]; then echo "НЕТ КАРТИНКИ: $1"; return 1; fi
  curl -s -m 120 -o "$out" "$url" && echo "OK $1"
}

PX="Pixel art, chunky clean pixel clusters, limited palette, retro 16-bit game asset"

gen bark 51102 "Pixel art seamless tileable texture of old grapevine bark, flat front view filling the whole frame, vertical fibers and deep furrows running top to bottom, chunky clean pixel clusters, limited palette of six grays, retro 16-bit game tile, flat even lighting, no background, no text"
gen petals 53001 "$PX sprite sheet, four separate flower petals in a single row left to right, evenly spaced and not touching: first a wide pale cream petal with a rounded tip, second a slender pale cream petal with a pointed tip, third a wide fan-shaped red poppy petal with crumpled silky folds and a dark blotch at the narrow base, fourth a rounded red poppy petal with crumpled folds and a dark blotch at the base; every petal upright with its narrow base at the bottom, thin midrib, slightly darker edge; on a flat solid pure blue background, no shadow, no text"
gen sprouts 53002 "$PX sprite sheet, four separate objects in a single row left to right, evenly spaced and not touching: first a long narrow poppy leaf deeply pinnately divided into toothed lobes, glaucous blue-green, upright with the base at the bottom; second a slightly wider poppy leaf with coarse toothed lobes, same colour, upright; third a small tuft of four thin curved green hairs growing up from one point at the bottom with gaps between them; fourth a tuft of eight thin curved green hairs leaning in different directions; on a flat solid pure magenta background, no shadow, no text"
gen textures 53005 "$PX. Two seamless tileable textures side by side, split exactly down the vertical middle, each filling its own half edge to edge: left half a moss cushion seen from directly above, many fused rounded hummocks with darker winding gaps between them, fine vertical velvet ripple, muted olive greens; right half a fluffy plant surface seen from above, light thin hairs three to six pixels long crossing in random directions over a darker cool grey-green base; flat even light, no horizon, no sky, no border, no text"
