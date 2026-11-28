# O que foi feito no CultivIa

Como o projeto foi saindo, na ordem em que aconteceu. Para saber como rodar,
veja o [README](README.md).

## A ideia

Monitorar e automatizar uma estufa. Uma placa lê temperatura e umidade e manda
por Wi-Fi via MQTT pro servidor, que guarda o histórico e desenha um dashboard.
Um site define a temperatura e a umidade ideais que a placa deve perseguir.

Começamos sem sensor nenhum, simulando as leituras com o joystick da BitDogLab,
e só depois montamos a estufa de verdade.

## Linha do tempo

### 1. Firmware inicial (14/09)

Primeiro `main.py` da BitDogLab em MicroPython, lendo o joystick e os botões e
publicando no MQTT. O broker era o público `broker.hivemq.com`, só pra ver se a
mensagem chegava. Depois veio o display OLED com um gráfico do eixo X do
joystick. Libs: `umqtt.simple` e `ssd1306`.

### 2. Stack TIG com Docker (14/09, PR #1)

Trocamos o broker público por um Mosquitto local e montamos Telegraf, InfluxDB
e Grafana no `docker-compose.yml`. O Telegraf assina `cultivia/sensores` e grava
no measurement `estufa`; o Grafana já sobe com o datasource e o dashboard
provisionados. Senhas e tokens foram pro `.env`.

Resultado: a temperatura do joystick aparecendo no Grafana em tempo real.

A rede foi o que deu mais trabalho aqui. O Mosquitto 2 só escuta localhost por
padrão, e sem `listener 1883 0.0.0.0` a placa não entra. O Docker roda no WSL2,
que ficou em modo `mirrored` pro WSL ter o mesmo IP do Windows. Ainda teve a
porta 1883 pra liberar no firewall e o Mosquitto do apt, que brigava pela mesma
porta e precisou ser desligado.

### 3. API e primeiro site (23/09)

Criamos a API em FastAPI como ponte entre o site (HTTP) e a placa (MQTT), e o
site em Next.js com React, TypeScript e Tailwind. Essa primeira versão tinha
login por token e controle de atuadores simulados — ventilador, bomba e luz —
além de pausar o envio e mudar o intervalo.

Foi aqui também que o Mosquitto ganhou usuário e senha por cliente (`esp32`,
`api`, `telegraf`) e a ACL por tópico. As senhas são geradas a partir do `.env`
quando o container sobe, então nunca entram no repositório.

O firmware foi separado em `firmware/bitdoglab/` e `firmware/esp32/`, com as
libs em `firmware/lib/`, e as credenciais saíram do código pro `config.py`.

### 4. Enxugando (25/09)

Simplificamos o site e deixamos a BitDogLab bem mais completa.

**BitDogLab.** O joystick sobe e desce a temperatura (0 a 50 °C) ou a umidade
(0 a 100 %), e o clique alterna entre as duas. O OLED tem duas telas, cada uma
com o valor, o alvo, o status (OK / ATENÇÃO / ALERTA) e uma barra mostrando onde
está o alvo. O botão C troca o que os botões A e B fazem: no modo ATUAL eles
mudam de tela, no modo ALVO mudam o alvo de 1 em 1. A matriz de LED 5x5 fica
laranja ou vermelha conforme a distância até o alvo, e o buzzer apita no
vermelho. A rede deixou de travar o programa: o Wi-Fi conecta em segundo plano e
tenta de novo a cada 5 s se cair.

**Site e API.** Tiramos o login e os atuadores. Sobrou a logo, um card com a
temperatura e a umidade ideais e o dashboard do Grafana num iframe. A API ficou
com três rotas: `/health`, `/estado` e `/setpoint`. O setpoint vai com retain,
então a placa recebe o alvo mesmo se estiver desligada na hora. E se o alvo
mudar pelos botões da placa, o site atualiza junto.

**ESP32.** Virou placa alternativa: gera os valores indo em direção ao alvo e
recebe o setpoint do site, igual à BitDogLab.

Também tiramos o código que ninguém usava mais, encurtamos os comentários e
criamos a logo (`web/src/app/icon.svg`, com uma versão em `logo.png`).

### 5. Estufa de verdade (05/11)

Nova placa em `firmware/estufa/`, uma ESP32 na Arduino IDE, com sensores de
verdade: AHT10 para temperatura e umidade do ar, e sensor capacitivo para
umidade do solo.

O controle roda inteiro na placa, então a estufa continua funcionando se o
servidor desligar. O fan liga meio grau acima do alvo e acelera 20 % por grau
daí pra cima. A bomba liga quando o solo cai 5 pontos abaixo do alvo, em pulsos
de 1 s, e espera 2 s pra água infiltrar antes de medir de novo. A lâmpada fica
acesa e só apaga se passar de 30 °C, um limite fixo que não depende do alvo do
site. Com o AHT10 em falha o fan vai a 100 % e a lâmpada apaga; com o sensor de
solo em falha a bomba não liga.

Os alvos chegam do site, pelo mesmo tópico de setpoint, ou pela Serial.

As leituras passaram a se chamar `temperatura` e `umidade` (antes
`*_simulada`) em todas as placas, no Telegraf, no Grafana e no site, e entraram
os campos `umidade_ar`, `solo_raw`, `fans`, `bomba` e `luz`.

### 6. Placa de circuito (28/11)

Projeto KiCad em [pcb/](pcb/): uma placa de interface que recebe a
ESP32-DevKitC nos soquetes e leva os conectores pra fora — I2C do AHT10, sensor
de solo, dois fans, bomba e a lâmpada. Face simples, 92,7 × 44,5 mm, tudo em
componente furado.

A lâmpada é a única carga em tensão de rede, e fica atrás de um relé Finder
36.11 acionado por um IRF740. Tem um 1N4004 em antiparalelo com a bobina pro
pico de desligamento não queimar o MOSFET, e um pull-down de 10 k no gate pro
relé não fechar sozinho enquanto a ESP32 dá boot.

Os gerbers e a furação já saíram exportados, em [pcb/gerbers/](pcb/gerbers/).

## Como está agora

```
ESP32 da estufa --MQTT--> Mosquitto --> Telegraf --> InfluxDB --> Grafana
                        ^   |
                        |   v
                   API (FastAPI) <--> Site (Next.js) <--> navegador
```

| Tópico | Quem publica | Pra quê |
|---|---|---|
| `cultivia/sensores` | placa, a cada 2 s | leituras e o que está saindo nos atuadores |
| `cultivia/estado` | placa, retido | online e os alvos que ela está usando |
| `cultivia/comandos/setpoint` | API, retido | alvos definidos no site |

## O que falta

- Painéis no Grafana para umidade do ar e para os valores crus do sensor de solo
- Guardar a calibração do sensor de solo (`D` / `W`) na memória da ESP32, que
  hoje se perde quando reinicia
- Duas placas ligadas ao mesmo tempo disputam o `cultivia/estado`; falta
  separar por identificador de placa
- O segundo fan (`FAN2`) está na placa de circuito mas o firmware ainda não usa
