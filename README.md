<img src="logo.png" alt="CultivIa" width="120" align="right">

# CultivIa

Estufa automatizada com IoT. Uma ESP32 lê temperatura, umidade do ar e umidade
do solo, controla os fans, a bomba d'água e a lâmpada, e manda tudo por Wi-Fi
via MQTT. No servidor (um PC ou uma Raspberry Pi), o Telegraf grava as leituras
no InfluxDB e o Grafana desenha os gráficos. Um site em Next.js, com uma API
FastAPI por trás, define a temperatura e a umidade ideais e mostra o dashboard.

O controle roda dentro da placa. Se o servidor cair, a estufa continua
regando e ventilando sozinha — o que para é só o histórico e o site.

```mermaid
flowchart LR
    Placa["ESP32 da estufa"] <-- "MQTT (Wi-Fi)" --> Mosquitto(Broker Mosquitto)
    subgraph Docker Compose
        Mosquitto(Broker Mosquitto) --> Telegraf --> InfluxDB --> Grafana
        Web["NextJS - React"] -- "/api" --> API["FastAPI"]
        API <--> Mosquitto
    end
    Navegador --> Web
    Navegador --> Grafana
```

## Índice

- [Subir o servidor](#subir-o-servidor)
- [Gravar a placa](#gravar-a-placa)
- [A placa de circuito](#a-placa-de-circuito)
- [Como os dados andam](#como-os-dados-andam)
- [O que cada pasta tem](#o-que-cada-pasta-tem)
- [Desenvolvimento](#desenvolvimento)
- [Rede e acesso](#rede-e-acesso)
- [Quando dá errado](#quando-dá-errado)

## Subir o servidor

Precisa de Docker e Docker Compose. Na pasta do projeto:

```bash
cp .env.example .env     # troque as senhas antes de subir
docker compose up -d --build
```

O `.env` guarda as senhas do InfluxDB, do Grafana e dos três clientes MQTT.
Para gerar cada uma:

```bash
openssl rand -hex 12     # senhas do MQTT
openssl rand -hex 32     # token do InfluxDB
```

Não use `$` nem aspas nas senhas do MQTT: o Compose passa elas pro shell do
container e os caracteres se perdem.

| Serviço | Endereço | O que é |
|---|---|---|
| Site | `http://<IP>:8080` | define os alvos e embute o dashboard |
| Grafana | `http://<IP>:3000` | gráficos e histórico |
| API | `http://<IP>:8000/docs` | documentação automática do FastAPI |
| InfluxDB | `http://<IP>:8086` | banco de séries temporais |

O dashboard e o datasource já sobem prontos, provisionados a partir da pasta
`grafana/`. Os containers têm `restart: unless-stopped`, então voltam sozinhos
quando a máquina religar.

Para rodar tudo numa Raspberry Pi em vez do PC: [RASPBERRY.md](RASPBERRY.md).

## Gravar a placa

O passo a passo completo, com as ligações e as bibliotecas da Arduino IDE,
está em [firmware/README.md](firmware/README.md). O resumo:

```bash
cp firmware/estufa/config.example.h firmware/estufa/config.h
```

No `config.h` vão o SSID e a senha do Wi-Fi (rede de 2.4 GHz), o IP da máquina
que roda o Docker e a senha do usuário `esp32`, que é a `MQTT_ESP32_PASSWORD`
do `.env`. O arquivo é ignorado pelo git, então cada um tem o seu.

Existem três firmwares, um por pasta:

| Pasta | Placa | Para quê |
|---|---|---|
| `firmware/estufa/` | ESP32, Arduino IDE | a estufa de verdade, com sensores e atuadores |
| `firmware/bitdoglab/` | BitDogLab (RP2350 W), MicroPython | joystick no lugar dos sensores, OLED, matriz de LED e buzzer |
| `firmware/esp32/` | ESP32, MicroPython | gera os valores por software, sem nenhum sensor ligado |

As três falam os mesmos tópicos, então qualquer uma funciona com o resto do
sistema. Só não dá pra ligar duas ao mesmo tempo, porque elas disputam o
`cultivia/estado`.

## A placa de circuito

<img src="pcb/preview_CultivIa_v1.png" alt="Placa CultivIa v1" width="520">

Placa de interface que recebe a ESP32-DevKitC nos soquetes e leva os
conectores pra fora. Projetada no KiCad, face simples (só cobre embaixo),
92,7 × 44,5 mm, componentes todos furados.

| Conector | Pinos | Liga em |
|---|---|---|
| `I2C` | 4 | AHT10 (3V3, GND, SDA 21, SCL 22) |
| `SOLO` | 3 | sensor capacitivo de umidade (GPIO 34) |
| `FAN1` / `FAN2` | 2 cada | fans de 12 V, PWM pelo GPIO 16 |
| `BOMBA` | 2 | bomba d'água de 12 V, PWM pelo GPIO 18 |
| `LAMPADA (REDE)` | borne 5,08 mm | contato seco do relé, para a lâmpada |
| `+12V / GND` | borne 5,08 mm | fonte de 12 V |

A lâmpada é a única carga em tensão de rede e fica isolada atrás de um relé
Finder 36.11. Quem chaveia a bobina é um MOSFET IRF740 no GPIO 19, com um
1N4004 em antiparalelo pra matar o pico de desligamento, resistor de 100 Ω no
gate e 10 k de pull-down pro relé não fechar sozinho durante o boot da ESP32.

Os arquivos ficam em [pcb/](pcb/): abra o `CultivIa_v1.kicad_pro` no KiCad 10
ou mais novo. Os gerbers e os arquivos de furação já exportados estão em
[pcb/gerbers/](pcb/gerbers/), prontos pra fabricação.

> O relé chaveia tensão de rede. Monte e teste com tudo desenergizado, e
> isole os bornes da lâmpada antes de ligar na tomada.

## Como os dados andam

Três tópicos MQTT dão conta de tudo:

| Tópico | Quem publica | Quando | Retido |
|---|---|---|---|
| `cultivia/sensores` | a placa | a cada 2 s | não |
| `cultivia/estado` | a placa | quando o alvo muda | sim |
| `cultivia/comandos/setpoint` | a API | quando alguém mexe no site | sim |

### Da estufa pra tela

A placa publica em `cultivia/sensores`. Na estufa, `umidade` é a do solo e
`fans`, `bomba` e `luz` são o que está saindo nos atuadores naquele instante:

```json
{"modo": "estufa", "temperatura": 26.4, "umidade": 52.0, "umidade_ar": 61.0,
 "solo_raw": 2116, "temperatura_ideal": 25, "umidade_ideal": 60,
 "fans": 58, "bomba": 90, "luz": 1}
```

Sensor em falha sai de fora da mensagem em vez de ir como `null`, que o
Telegraf não aceita. Por isso todo campo é `optional` no `telegraf.conf` — e
também porque a BitDogLab manda os botões no lugar de `umidade_ar`, `solo_raw`,
`fans` e `bomba`.

Essa mesma mensagem segue por dois caminhos:

- **Histórico:** Telegraf grava no InfluxDB, no measurement `estufa`, e o
  Grafana consulta de lá.
- **Tempo real:** a API guarda só a última mensagem na memória, e o site
  pergunta `GET /api/estado` a cada 2 s. A resposta diz se a placa está online,
  o que depende de ela ter anunciado `online: 1` e de a última leitura ter menos
  de 15 segundos.

### Da tela pra estufa

O site faz `POST /api/setpoint` com `{"temperatura": 28, "umidade": 60}`. A API
valida as faixas (0 a 50 °C e 0 a 100 %) e publica em
`cultivia/comandos/setpoint` com retain, então uma placa que estava desligada
recebe o alvo assim que conectar.

A placa aplica, confirma em `cultivia/estado` (também retido) e o site mostra o
valor que ela está realmente usando, não o que foi pedido. Se a rede cair, o
Last Will publica `online: 0` e o site avisa.

Dá pra mudar os alvos também pelos botões da BitDogLab ou pela Serial da ESP32,
e o site acompanha do mesmo jeito.

## O que cada pasta tem

```
CultivIa/
├── firmware/                 código das placas
│   ├── estufa/               ESP32 real (Arduino IDE): AHT10 + solo + fans + bomba + lâmpada
│   ├── bitdoglab/            joystick no lugar dos sensores, OLED, matriz de LED
│   ├── esp32/                ESP32 em MicroPython, valores gerados por software
│   └── lib/                  bibliotecas MicroPython (umqtt, ssd1306)
│
├── pcb/                      projeto KiCad da placa
│   └── gerbers/              gerbers e furação prontos pra fabricação
│
├── api/                      FastAPI: ponte HTTP <-> MQTT
│   └── app/
│       ├── main.py           cria o app e liga o MQTT
│       ├── config.py         variáveis de ambiente e nomes dos tópicos
│       ├── mqtt.py           conexão e memória da última leitura
│       ├── schemas.py        formato dos JSON (validação)
│       └── routes.py         /health, /estado e /setpoint
│
├── web/                      Next.js + TypeScript + Tailwind
│   └── src/
│       ├── app/              rotas, cada página é uma pasta
│       │   ├── icon.svg      ícone da aba
│       │   └── (painel)/     rota "/"
│       │       ├── page.tsx
│       │       └── _components/   Logo, ParametrosCard, GrafanaCard
│       ├── components/ui/    peças genéricas: Card, Button, Slider
│       ├── hooks/            useEstado, useComando
│       └── lib/              api.ts, types.ts
│
├── mosquitto/config/         broker: mosquitto.conf e acl
├── telegraf/                 telegraf.conf: MQTT -> InfluxDB
├── grafana/                  datasource e dashboard provisionados
├── scripts/instalar-pi.sh    instalação na Raspberry Pi
├── docker-compose.yml
└── .env.example              modelo do .env
```

Para a história do projeto e o que ainda falta: [HISTORICO.md](HISTORICO.md).

## Desenvolvimento

### Site

Precisa de Node.js 20.9 ou mais novo, e a API tem que estar rodando.

```bash
cd web
npm install
npm run dev          # http://localhost:3001
npm run typecheck    # confere os tipos
```

No `npm run dev`, as chamadas `/api/...` são reescritas pro `localhost:8000`
pelo `next.config.ts`. Dentro do Docker o destino vira `http://api:8000`. O
navegador só conversa com o Next, então não existe CORS no meio.

### API

As rotas aparecem em `http://localhost:8000/docs`, e dá pra testar por lá
mesmo. Se mudar um schema em `api/app/schemas.py`, mude também o
`web/src/lib/types.ts`, que é a cópia dos mesmos tipos em TypeScript.

### Dashboard

O Grafana sobe com o dashboard `CultivIa — Estufa` (uid `cultivia-estufa`),
lido de `grafana/dashboards/cultivia.json`. Ele tem gauges de temperatura e
umidade, as duas séries ao longo do tempo, indicadores de fans, bomba e luz,
uma linha do tempo dos atuadores e uma tabela com o log cru.

Para mudar um painel, edite pela interface, use **Export → Save to file** e
substitua o JSON. Alterações feitas só na interface somem quando o container
é recriado, porque a pasta é montada como somente leitura.

### Logs

```bash
docker compose ps
docker compose logs -f mosquitto    # troque pelo serviço que quiser
docker compose restart grafana
```

Para ver as mensagens chegando no broker:

```bash
docker compose exec mosquitto mosquitto_sub -u api -P '<senha do .env>' -t 'cultivia/#' -v
```

## Rede e acesso

O sistema foi feito pra rodar numa rede local — a placa, o servidor e o
navegador no mesmo Wi-Fi.

O Mosquitto não aceita conexão anônima. Cada cliente tem seu usuário e senha
(`esp32`, `api` e `telegraf`) e uma ACL em `mosquitto/config/acl` que diz quais
tópicos ele pode publicar e assinar: a placa só escreve em `cultivia/sensores`
e `cultivia/estado` e só lê os comandos; o Telegraf só lê os sensores.

As senhas ficam no `.env`, que está fora do git. O arquivo de senhas do broker
nem existe no repositório: o Compose roda o `mosquitto_passwd` na hora em que o
container sobe, lendo as variáveis de ambiente. O mesmo vale pro firmware, com
o `config.h` e o `config.py` ignorados pelo git.

## Quando dá errado

**A placa não conecta no broker.** Na Serial, a 115200, aparece `mqtt=ok`
quando deu certo. Estado `-2` é o servidor não respondendo, quase sempre IP
errado no `config.h` ou firewall; estado `4` ou `5` é usuário ou senha.

**O IP do servidor mudou.** Ele muda sempre que você troca de rede. Veja com
`ipconfig` no Windows ou `hostname -I` no Linux, e atualize o `MQTT_BROKER` do
firmware. No roteador, dá pra reservar o IP no DHCP e não mexer mais nisso.

**Firewall do Windows.** Libere a porta 1883 pro broker, e a 8080 e a 3000 se
outro aparelho for abrir o site e o Grafana:

```powershell
New-NetFirewallRule -DisplayName "MQTT 1883" -Direction Inbound -Protocol TCP -LocalPort 1883 -Action Allow
```

Rede nova entra como "Pública" no Windows, e nesse perfil ele costuma bloquear
o Docker. Marcar a rede como Privada resolve.

**Porta 1883 ocupada.** Se o Mosquitto estiver instalado pelo apt, ele briga
com o container pela porta: `sudo systemctl disable --now mosquitto`.

**WSL2.** Rodando o Docker pelo WSL, use o modo `mirrored` pro WSL ter o mesmo
IP do Windows. No `C:\Users\<usuário>\.wslconfig`:

```ini
[wsl2]
networkingMode=mirrored
dnsTunneling=true
```

**O Grafana não mostra nada.** Confira se a mensagem está chegando no broker
(o `mosquitto_sub` acima) e depois `docker compose logs telegraf`. Campo que
não existe no `telegraf.conf` é descartado em silêncio.

**As variáveis do InfluxDB não pegam.** As `DOCKER_INFLUXDB_INIT_*` só valem no
primeiro boot, com o volume vazio. Mudar a senha no `.env` depois não muda
nada; é preciso apagar o volume (`docker compose down -v`, que também apaga o
histórico) ou mudar pela interface.

**A Wi-Fi não é vista pela placa.** Tanto a ESP32 quanto a BitDogLab só pegam
2.4 GHz. Hotspot de celular costuma funcionar.
