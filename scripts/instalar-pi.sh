#!/usr/bin/env bash
# roda NA raspberry, dentro da pasta do projeto: bash scripts/instalar-pi.sh
# instala o docker, aumenta o swap (o build do site estoura 1GB de RAM),
# gera o .env com senhas aleatórias se não existir e sobe a stack inteira
set -euo pipefail

cd "$(dirname "$0")/.."

# o influxdb 2.7 só tem imagem arm64, então precisa do Raspberry Pi OS 64-bit
if [ "$(uname -m)" != "aarch64" ]; then
  echo "ERRO: sistema é $(uname -m). Grave o Raspberry Pi OS Lite (64-bit)." >&2
  exit 1
fi

if ! command -v docker >/dev/null 2>&1; then
  echo ">> instalando docker"
  curl -fsSL https://get.docker.com | sudo sh
  sudo usermod -aG docker "$USER"
fi

# swap de 2GB (só cria se tiver menos de ~1.5GB)
swap_mb=$(free -m | awk '/^Swap:/ {print $2}')
if [ "${swap_mb:-0}" -lt 1500 ] && [ ! -f /swapfile ]; then
  echo ">> criando swap de 2GB"
  sudo fallocate -l 2G /swapfile
  sudo chmod 600 /swapfile
  sudo mkswap /swapfile
  sudo swapon /swapfile
  echo "/swapfile none swap sw 0 0" | sudo tee -a /etc/fstab >/dev/null
fi

if [ ! -f .env ]; then
  echo ">> gerando .env com senhas aleatórias"
  cp .env.example .env
  for chave in INFLUX_PASSWORD GRAFANA_ADMIN_PASSWORD MQTT_ESP32_PASSWORD MQTT_API_PASSWORD MQTT_TELEGRAF_PASSWORD; do
    sed -i "s|^$chave=.*|$chave=$(openssl rand -hex 12)|" .env
  done
  sed -i "s|^INFLUX_TOKEN=.*|INFLUX_TOKEN=$(openssl rand -hex 32)|" .env
fi

echo ">> subindo a stack (o primeiro build do site demora uns 15-30 min na Pi 3)"
sudo docker compose up -d --build

ip=$(hostname -I | awk '{print $1}')
echo
echo "Pronto! IP da raspberry: $ip"
echo "  Site:    http://$ip:8080"
echo "  Grafana: http://$ip:3000  (usuário/senha no .env)"
echo "  MQTT:    $ip:1883  -> coloque esse IP no MQTT_BROKER do firmware"
echo "  Senha do esp32 no MQTT: $(grep ^MQTT_ESP32_PASSWORD= .env | cut -d= -f2)"
