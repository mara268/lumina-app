# Maquete do Lúmina (ESP32 + ModBus TCP)

Código da casa inteligente em MDF. A maquete conversa com o jogo pelo
protocolo **ModBus TCP**, pelo Wi-Fi, sem precisar de internet.

```
Jogo (celular) = cliente ModBus TCP  ──Wi-Fi, porta 502──▶  maquete (ESP32) = servidor ModBus TCP
```

O ESP32 guarda uma pequena "memória" com endereços numerados (o mapa de
registradores). O app lê e escreve nesses endereços: escrever `1` no endereço
da janela faz o ESP32 abrir a janela.

**Importante:** o celular precisa estar **na mesma rede Wi-Fi** da maquete.
Nas oficinas, o mais simples é conectar os celulares direto na rede da própria
maquete (**ESP32_Casa_Inteligente**), em que ela fica sempre no endereço `192.168.4.1`.

## O que tem na maquete

| Dispositivo | Pino do ESP32 | Coil ModBus |
|---|---|---|
| Portão da garagem (2 servos) | 13 e 32 | 0 |
| Janela dupla (2 servos) | 25 e 26 | 1 |
| Cortina do quarto (motor DC + ponte H) | 27 e 14 | 2 |
| Cortina automática (sensor de luz LDR) | 34 | 3 (ativar/desativar) |

## Mapa de registradores

Os endereços abaixo são os que vão dentro da mensagem ModBus (começam em 0).
Em programas que usam a numeração clássica, some 1 e o prefixo do tipo
(coil 0 = `00001`, entrada discreta 0 = `10001`, registrador de entrada 0 = `30001`).
O mesmo mapa está no firmware (`lumina_casa_modbus.ino`) e no app
(`lib/modbus/mapa_maquete.dart`). Se mudar um, mude os três.

### Coils (bits de leitura e escrita)

Funções: **01** (ler), **05** (escrever um), **15** (escrever vários).

| Endereço | Nome | 1 | 0 |
|---|---|---|---|
| 0 | portão da garagem | aberto | fechado |
| 1 | janela dupla | aberta | fechada |
| 2 | cortina do quarto | aberta | fechada |
| 3 | cortina automática (LDR) | ativada | desativada |

Ao receber uma escrita, o ESP32 responde na hora, coloca o pedido numa fila e
move o motor logo depois (os pedidos são executados na ordem de chegada).
O coil 3 não tem motor e vale imediatamente.

### Entradas discretas (bits só de leitura)

Função: **02**.

| Endereço | Nome | Significado |
|---|---|---|
| 0 | em movimento | 1 enquanto um motor se move ou há pedido na fila |
| 1 | claro | 1 quando o sensor de luz passa do limite alto (4000) |

### Registradores de entrada (números de 16 bits só de leitura)

Função: **04**.

| Endereço | Nome | Valor |
|---|---|---|
| 0 | luz | leitura do LDR, de 0 a 4095 |
| 1 | versão do mapa | 1 (o app confere antes de conectar) |

### Exemplo: abrir a janela

O app envia (função 05, coil 1, valor ligado):

```
00 01  00 00  00 06  01  05  00 01  FF 00
 │      │      │     │   │    │      └ valor: FF00 = 1 (ligar), 0000 = 0 (desligar)
 │      │      │     │   │    └ endereço: coil 1 (janela)
 │      │      │     │   └ função 05: escrever um coil
 │      │      │     └ unidade 1
 │      │      └ tamanho: 6 bytes depois deste campo
 │      └ protocolo 0 = ModBus
 └ número da transação (a resposta repete)
```

O ESP32 responde com a mesma mensagem, abre a janela e, enquanto isso,
a entrada discreta 0 (em movimento) fica em 1. O app espera ela voltar a 0.

## Passo 1: preparar o computador (uma vez só)

1. Instale o **Arduino IDE** (arduino.cc).
2. Em **Arquivo → Preferências → URLs adicionais**, cole:
   `https://espressif.github.io/arduino-esp32/package_esp32_index.json`
3. Em **Ferramentas → Placa → Gerenciador de Placas**, instale **esp32 (Espressif)**.
4. Em **Ferramentas → Gerenciar Bibliotecas**, instale:
   - **ESP32Servo** (Kevin Harrington)
   - **modbus-esp8266** (Alexander Emelianov). Apesar do nome, funciona no ESP32.
   - **WiFiManager** (tzapu)

## Passo 2: configurar as senhas

1. Na pasta `lumina_casa_modbus`, copie `segredos.exemplo.h` e renomeie a cópia para `segredos.h`.
2. Troque a senha da rede da maquete (`REDE_MAQUETE_SENHA`, mínimo de 8 caracteres).
   O ModBus TCP não tem senha própria: quem protege a maquete é a senha do Wi-Fi.

O `segredos.h` não vai para o GitHub.

## Passo 3: gravar na placa

1. Abra `lumina_casa_modbus/lumina_casa_modbus.ino` no Arduino IDE.
2. Ligue o ESP32 no computador pelo cabo USB.
3. Em **Ferramentas → Placa**, escolha **ESP32 Dev Module**.
4. Em **Ferramentas → Porta**, escolha a porta que apareceu (ex.: COM3).
5. Clique em **Carregar** (seta →). Se travar em "Connecting...", segure o botão **BOOT** da placa até começar.
6. Abra o **Monitor Serial** (115200) para ver os endereços IP e as mensagens ModBus chegando.

## Passo 4: conectar o celular à maquete

**Jeito recomendado (oficinas): rede própria da maquete**

1. No celular, conecte-se ao Wi-Fi **ESP32_Casa_Inteligente** (senha do `segredos.h`).
2. O celular pode avisar que a rede "não tem internet". Escolha **continuar conectado**.
   No Android, se o jogo não encontrar a maquete, desligue os **dados móveis**
   (alguns aparelhos mandam o tráfego pelo 4G quando o Wi-Fi não tem internet).
3. No jogo, toque em **Conectar maquete**. O endereço `192.168.4.1` já vem preenchido. Toque em **CONECTAR**.
4. Deve aparecer "Maquete conectada!". Jogue as fases e veja a maquete se mexer.

No iPhone, na primeira vez, o iOS pergunta se o Lúmina pode **acessar a rede local**. Toque em **Permitir**
(se negou sem querer: Ajustes → Privacidade e Segurança → Rede Local → Lúmina).

**Alternativa: Wi-Fi do local**

1. Ligue a maquete. Se ela não conhecer nenhum Wi-Fi, cria a rede **Lumina_Config**.
2. No celular, conecte-se a **Lumina_Config**. Uma página abre sozinha (se não abrir, acesse `192.168.4.1`).
3. Toque em **Configure WiFi**, escolha a rede do local e digite a senha.
4. A maquete reinicia conectada e mostra o IP dela no Monitor Serial e na página de controle.
5. Com o celular no **mesmo** Wi-Fi, digite esse IP no jogo.

Se em 3 minutos ninguém configurar, a maquete segue só com a rede própria.
Redes de visitantes (comuns em escolas e universidades) costumam isolar os aparelhos
entre si; nesse caso, use a rede própria da maquete.

## Sem a maquete: simulador

* **No celular (app instalado):** em **Conectar maquete → ABRIR SIMULADOR DA MAQUETE**.
  O aparelho passa a responder ModBus TCP na porta **1502** com o mesmo mapa.
  Toque em **CONECTAR O JOGO DESTE APARELHO AO SIMULADOR** para jogar no mesmo celular,
  ou, em outro celular no mesmo Wi-Fi, conecte o jogo ao IP mostrado, porta 1502
  (em **Avançado (ModBus)**). O simulador continua ligado até tocar em **DESLIGAR**.
* **No navegador:** `dart run tool/ponte.dart simulador` (ver abaixo).

## No navegador: ponte do notebook

Uma página da web não consegue abrir conexões TCP, então não fala ModBus TCP
sozinha. A ponte roda no notebook, entrega o jogo e traduz os pedidos do
navegador em mensagens ModBus TCP para o ESP32.

```
flutter build web --release
dart run tool/ponte.dart                # maquete em 192.168.4.1
dart run tool/ponte.dart 192.168.0.50   # maquete em outro IP
dart run tool/ponte.dart simulador      # maquete simulada, sem hardware
```

O notebook precisa estar na mesma rede da maquete. Os celulares abrem no
navegador o endereço `http://...:8080` que a ponte mostrar.

## Plano B: página de controle

A página de controle antiga continua funcionando:
conecte o celular à rede **ESP32_Casa_Inteligente** e acesse `http://192.168.4.1`
(usuário e senha definidos no `segredos.h`).

## Testar o ModBus com outro programa

Qualquer cliente ModBus TCP serve para conferir a maquete sem o jogo, por exemplo
o aplicativo gratuito **Modbus Poll** (Windows) ou, no terminal, `mbpoll`:

```
mbpoll -m tcp -a 1 -t 0 -r 1 -c 4 192.168.4.1          # lê os 4 coils
mbpoll -m tcp -a 1 -t 0 -r 2 192.168.4.1 1             # abre a janela (coil 1 = 00002)
mbpoll -m tcp -a 1 -t 3 -r 1 -c 2 192.168.4.1          # lê luz e versão do mapa
```

(O `mbpoll` usa a numeração clássica, que começa em 1.)
