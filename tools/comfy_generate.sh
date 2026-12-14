#!/usr/bin/env bash
# Генерация фото товаров через ComfyUI API (Flux 2 Klein 9B, плагин AI Diffusion из Krita)
#
# Использование:
#   tools/comfy_generate.sh "промпт" [seed] [width] [height]
#
# Пример:
#   tools/comfy_generate.sh "Продуктивное фото чая Каффа..." 42 1024 768
#
# Результат: ComfyUI пишет PNG в <output>/travy_kryma/, скрипт печатает путь.

set -euo pipefail

PROMPT="${1:?Использование: comfy_generate.sh \"промпт\" [seed] [width] [height]}"
SEED="${2:-$RANDOM}"
WIDTH="${3:-1024}"
HEIGHT="${4:-768}"

SERVER="http://127.0.0.1:8188"
PREFIX="travy_kryma/product_$(date +%Y%m%d_%H%M%S)_$$"

# Экранируем промпт для JSON (\\ и ")
PROMPT_JSON=$(printf '%s' "$PROMPT" | sed 's/\\/\\\\/g; s/"/\\"/g')

cat > /tmp/comfy_wf.json <<EOF
{
  "prompt": {
    "1": {"class_type": "UNETLoader", "inputs": {"unet_name": "flux-2-klein-9b-fp8.safetensors", "weight_dtype": "default"}},
    "2": {"class_type": "RescaleCFG", "inputs": {"model": ["1", 0], "multiplier": 0.7}},
    "3": {"class_type": "CLIPLoaderGGUF", "inputs": {"clip_name": "Qwen3-8B-Q4_K_M.gguf", "type": "flux2"}},
    "4": {"class_type": "VAELoader", "inputs": {"vae_name": "flux2-vae.safetensors"}},
    "5": {"class_type": "CLIPTextEncode", "inputs": {"clip": ["3", 0], "text": "$PROMPT_JSON"}},
    "6": {"class_type": "BasicGuider", "inputs": {"model": ["2", 0], "conditioning": ["5", 0]}},
    "7": {"class_type": "KSamplerSelect", "inputs": {"sampler_name": "euler"}},
    "8": {"class_type": "Flux2Scheduler", "inputs": {"steps": 4, "width": $WIDTH, "height": $HEIGHT}},
    "9": {"class_type": "RandomNoise", "inputs": {"noise_seed": $SEED}},
    "10": {"class_type": "EmptyFlux2LatentImage", "inputs": {"width": $WIDTH, "height": $HEIGHT, "batch_size": 1}},
    "11": {"class_type": "SamplerCustomAdvanced", "inputs": {"noise": ["9", 0], "guider": ["6", 0], "sampler": ["7", 0], "sigmas": ["8", 0], "latent_image": ["10", 0]}},
    "12": {"class_type": "VAEDecode", "inputs": {"vae": ["4", 0], "samples": ["11", 1]}},
    "13": {"class_type": "SaveImage", "inputs": {"filename_prefix": "$PREFIX", "images": ["12", 0]}}
  },
  "client_id": "travy-kryma"
}
EOF

echo "-> Отправка промпта на $SERVER (seed=$SEED, ${WIDTH}x${HEIGHT})..."
RESP=$(curl -s -X POST "$SERVER/prompt" -H "Content-Type: application/json" --data-binary @/tmp/comfy_wf.json)
PROMPT_ID=$(printf '%s' "$RESP" | sed -n 's/.*"prompt_id": "\([^"]*\)".*/\1/p')

if [ -z "$PROMPT_ID" ]; then
  echo "!! Ошибка отправки:" >&2
  printf '%s\n' "$RESP" >&2
  exit 1
fi
echo "-> prompt_id: $PROMPT_ID"

# Ожидание завершения (до 5 минут)
for i in $(seq 1 40); do
  sleep 10
  H=$(curl -s "$SERVER/history/$PROMPT_ID")
  if [ "$H" != "{}" ] && [ -n "$H" ]; then
    FILE=$(printf '%s' "$H" | sed -n 's/.*"filename": "\([^"]*\)".*/\1/p' | head -1)
    SUB=$(printf '%s' "$H" | sed -n 's/.*"subfolder": "\([^"]*\)".*/\1/p' | head -1)
    OUTDIR="D:/krita-x64-5.3.3/ai_diffusion/server/ComfyUI/ComfyUI/output"
    echo "-> Готово: $SUB/$FILE"
    printf '%s/%s/%s\n' "$OUTDIR" "$SUB" "$FILE"
    exit 0
  fi
done

echo "!! Таймаут ожидания" >&2
exit 1