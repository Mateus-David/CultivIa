# Rodando na Raspberry Pi 3 B+

Tirar a stack do PC e deixar tudo rodando na Raspberry, ligada na mesma rede
Wi-Fi das placas. Não muda nada no código: o site continua abrindo o Grafana
pelo mesmo IP, só trocando a porta para 3000.

> **Atenção ao cabo:** na Pi 3 B+ o micro-USB `PWR IN` é **só alimentação**,
> não tem dados. Por ele o PC nunca vai enxergar a placa (não existe "modo USB
> gadget" na Pi 3). A conversa com ela é por **Wi-Fi** (ou cabo de rede).

## 1. Gravar o sistema no cartão SD

1. Tire o SD da Raspberry e coloque no PC (o que tiver nele vai ser apagado).
2. Baixe o [Raspberry Pi Imager](https://www.raspberrypi.com/software/).
3. Escolha:
   - **Dispositivo:** Raspberry Pi 3
   - **Sistema:** Raspberry Pi OS (other) → **Raspberry Pi OS Lite (64-bit)**
     (tem que ser 64-bit, o InfluxDB 2.7 não tem imagem 32-bit)
4. Em **Editar configurações** (a engrenagem):
   - hostname: `cultivia`
   - usuário e senha (ex.: `pi`)
   - Wi-Fi: **a mesma rede 2.4 GHz que o ESP32 usa**, país `BR`
   - aba **Serviços:** ativar SSH com senha
5. Grave, coloque o SD na Raspberry e ligue no `PWR IN` (fonte de 5V/2.5A é o
   ideal; porta USB do PC às vezes não aguenta e a placa reinicia).

Espere uns 2 minutos no primeiro boot.

## 2. Achar a Raspberry e entrar por SSH

No PowerShell do PC (que precisa estar na mesma rede):

```powershell
ping cultivia.local
ssh pi@cultivia.local
```

Se o `cultivia.local` não resolver, pegue o IP na página do roteador (lista de
dispositivos conectados) e use `ssh pi@<IP>`.

> Sem Wi-Fi? Dá pra ligar um cabo de rede direto entre a Pi e o PC: a placa
> Ethernet do PC já está com IP fixo `192.168.8.1`, então coloque na Pi um IP
> como `192.168.8.2`. Mas aí o ESP32 não alcança a Pi, serve só para configurar.

## 3. Mandar o projeto para a Raspberry

Do PC, na pasta do projeto (manda só o que está **commitado** no git, sem
`node_modules`; então faça commit antes):

```powershell
git archive -o cultivia.tar HEAD
```

```powershell
scp cultivia.tar pi@cultivia.local:~
```

Na Raspberry (pelo SSH):

```bash
mkdir -p ~/cultivia && tar -xf ~/cultivia.tar -C ~/cultivia && rm ~/cultivia.tar
cd ~/cultivia
```

Se quiser reaproveitar as senhas do PC, copie o `.env` também
(`scp .env pi@cultivia.local:~/cultivia/`). Se não, o script gera um novo.

## 4. Instalar e subir

```bash
bash scripts/instalar-pi.sh
```

Ele confere se o sistema é 64-bit, instala o Docker, cria 2 GB de swap (sem
isso o `npm run build` do site não cabe em 1 GB de RAM), gera o `.env` com
senhas aleatórias caso ainda não exista e sobe tudo com
`docker compose up -d --build`, mostrando os endereços no final.

O primeiro build é demorado: na Pi 3 o site leva de 15 a 30 minutos. Depois
disso os containers têm `restart: unless-stopped` e voltam sozinhos sempre que
a Raspberry religar.

## 5. Apontar as placas para a Raspberry

No `config.h` da estufa (ou no `config.py`, nas placas MicroPython), troque o
`MQTT_BROKER` pelo IP da Raspberry — o script mostra no final, ou rode
`hostname -I` na Pi — e a senha do `esp32` pela que está no `.env` de lá. Vale
reservar esse IP no DHCP do roteador pra ele não mudar depois.

## Endereços

| Serviço | Endereço |
|---|---|
| Site | `http://cultivia.local:8080` |
| Grafana | `http://cultivia.local:3000` |
| API | `http://cultivia.local:8000/docs` |

## Comandos úteis (na Raspberry)

```bash
cd ~/cultivia
sudo docker compose ps            # status dos containers
sudo docker compose logs -f grafana
sudo docker compose restart grafana
free -h                           # ver memória e swap
```

Para atualizar depois de mudar o código: repita o passo 3 (o `tar` sobrescreve
os arquivos e mantém o `.env`) e rode `sudo docker compose up -d --build`.
