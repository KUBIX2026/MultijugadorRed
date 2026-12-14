# Multijugador SIO (Maestro-Esclavo)
Módulo de comunicación síncrona Maestro-Esclavo basado en el protocolo SIO (Serial I/O) para la interconexión multijugador entre FPGAs. Proyecto integrador de consola retro SoC (RISC-V) - Digital 1.

## Estado final (resumen)

| Qué | Dónde está | Estado |
|---|---|---|
| 6 módulos RTL + testbenches | [`cores/sio/rtl/`](cores/sio/rtl/) | Los 6 bancos pasan con 0 fallas (ver [sección 15](#15-cómo-correr-las-simulaciones)) |
| Periférico en la consola KUBIX | [`rtl/cores/sio/`](https://github.com/KUBIX2026/KUBIX/tree/main/rtl/cores/sio) de KUBIX, [PR #19](https://github.com/KUBIX2026/KUBIX/pull/19) | Integrado en `main` en **`0x004B_0000` (`cs[2]`)** |
| Documentación de la integración | [`README_SIO.md`](https://github.com/KUBIX2026/KUBIX/blob/main/rtl/cores/README_SIO.md) de KUBIX | Registros, pines y uso desde C |
| Versión para una sola FPGA (maestro y esclavo internos) | [sección 14.2](#142-versión-de-kubix-dos-perip_sio-dentro-de-la-fpga) | Simulada con el SoC completo y sintetizada; pendiente de entrar a KUBIX |
| Prueba en la placa | [sección 14.4](#144-prueba-en-la-placa-tang-nano-9k) | Probada en una Tang Nano 9K |

> [!NOTE]
> Este repositorio es el de **desarrollo**. La versión que quedó en la consola está en [KUBIX](https://github.com/KUBIX2026/KUBIX). Diferencias principales: la dirección pasó de `0x004A_0000` a **`0x004B_0000`** porque chocaba con la MAX7219; el periférico decodifica `addr[4:0]` (aquí `addr[3:0]`); y en KUBIX el periférico manda solo cada 1 ms el estado de los controles (`AA | 01 | NES | PS2`) en vez de que el firmware arme cada trama.

## Tabla de contenido

- [Estado final (resumen)](#estado-final-resumen)

1. [Objetivo](#1-objetivo)
2. [Comunicación mediante SIO (Serial I/O)](#2-comunicación-mediante-sio-serial-io)
3. [Estructura de la Trama (Payload)](#3-estructura-de-la-trama-payload)
4. [Comandos y la solución al Polling](#4-comandos-y-la-solución-al-polling)
5. [Funcionamiento del SIO: intercambio de datos bit a bit](#5-funcionamiento-del-sio-intercambio-de-datos-bit-a-bit)
6. [Intercambio completo de un byte](#6intercambio-completo-de-un-byte)
7. [Arquitectura y diseño funcional del protocolo SIO](#7arquitectura-y-diseño-funcional-del-protocolo-sio)
8. [Diagrama de Flujo de Señales](#8-diagrama-de-flujo-de-señales)
9. [Máquina de estados del protocolo SIO](#9-máquina-de-estados-del-protocolo-sio)
10. [DATAPATH](#10-datapath)
11. [Módulos RTL en Verilog](#11-módulos-rtl-en-verilog)
12. [Registros CSR (mapa de memoria)](#12-registros-csr-mapa-de-memoria)
13. [Coordinación e Impacto en otros módulos](#13-coordinación-e-impacto-en-otros-módulos)
14. [Implementación en una sola FPGA](#14-implementación-en-una-sola-fpga)
15. [Cómo correr las simulaciones](#15-cómo-correr-las-simulaciones)

- [Integración y verificación conjunta](#integración-y-verificación-conjunta)
- [Otras figuras del repositorio](#otras-figuras-del-repositorio)
- [Referencias](#referencias)

# Protocolo de comunicación

## 1. Objetivo

Definir cómo se van a comunicar las dos FPGAs para el modo multijugador. 

La idea es usar una arquitectura parecida al Cable Link de las consolas clásicas (como la Game Boy). Es un esquema **Maestro - Esclavo**, donde una consola (el maestro) genera el reloj y controla los tiempos, mientras que la otra (el esclavo) simplemente responde. Todo esto para lograr que los datos de los controles y posiciones pasen de una placa a otra en tiempo real a 60 FPS, sin que los jugadores sientan *lag*.

## 2. Comunicación mediante SIO (Serial I/O)

### 2.1 Conexión física

Para este módulo vamos a implementar un protocolo SIO síncrono. Como es una conexión directa de placa a placa, simplificamos el cableado a solo cuatro líneas entre los pines de expansión:

* **SC (Serial Clock):** Es el reloj. Solo lo genera la FPGA del maestro.
* **SO (Serial Out):** Por aquí salen los datos.
* **SI (Serial In):** Por aquí entran los datos.
* **GND:** Tierra común (indispensable para que ambas placas tengan la misma referencia de voltaje y no haya ruido).

La conexión va cruzada: el pin `SO` del maestro se conecta al `SI` del esclavo, y el `SO` del esclavo va al `SI` del maestro. La señal del reloj `SC` solo viaja en un sentido (maestro → esclavo).

**Figura 1. Conexión física entre las consolas.**

![Conexión física entre las consolas](imagenes/asd.png)

La comunicación es **full-duplex síncrona**: en cada trama los dos mandan y reciben al mismo tiempo. Eso no quiere decir que no haya diferencia de latencia. El esclavo no puede iniciar la transmisión, entonces responde con lo que tenía cargado en `TX_DATA` antes de que llegara la trama. Por eso el maestro ve el estado del esclavo con **un frame de retraso** (unos 16,6 ms a 60 FPS). Como los dos juegan a la misma velocidad de cuadro, ese retraso es pequeño, pero existe y el maestro tiene esa ventaja.

### 2.2 Funcionamiento: El Shift Register

Lo más importante aquí para el diseño en hardware (Verilog) es que no vamos a armar un transmisor asíncrono complejo. En el fondo, esto es un **Registro de Desplazamiento (Shift Register) de 32 bits** en cada placa, funcionando como un espejo: el de transmisión (`sio_tx.v`) y el de recepción (`sio_rx.v`).

El intercambio se hace como un trueque simultáneo:
1. El procesador de cada FPGA escribe en `TX_DATA` el comando y los dos datos que quiere mandar. El hardware le agrega la cabecera `0xAA` y arma la trama de 32 bits.
2. La FPGA del maestro arranca la transmisión generando exactamente **32 pulsos** por el cable de reloj `SC`.
3. En cada **bajada** del reloj, las dos FPGAs sacan un bit por `SO`, empezando por el más significativo.
4. En cada **subida** del reloj, las dos FPGAs leen lo que haya en `SI` y lo guardan.
5. Cuando se acaban los 32 pulsos, el reloj se detiene. En ese momento ya se intercambió la trama completa entre las dos consolas, y el hardware revisa la cabecera y el comando antes de dejarla en `RX_DATA`.


## 3. Estructura de la Trama (Payload)

La información del juego se manda en tramas fijas de **4 bytes (32 bits)**. El hardware intercambia la trama completa de una sola vez, así que el maestro solo activa el hardware **una vez por cada actualización de pantalla** (un solo `START`). Ojo: por aquí no mandamos gráficos, solo posiciones y variables de estado para no saturar la conexión.

| Byte | Función | Descripción | Ejemplo (Hex) |
| :--- | :--- | :--- | :--- |
| **1** | Cabecera (Start) | Byte fijo que pone el hardware para saber que el paquete es válido. | `0xAA` |
| **2** | Comando / ID | Indica de qué es el dato (jugador, pelota, pausa, etc.). | `0x01` |
| **3** | Dato 1 | Primer parámetro (ej. Coordenada Y, o un botón presionado). | `0x2F` |
| **4** | Dato 2 | Segundo parámetro (ej. puntaje, o estado). | `0x78` |

A 100 kHz, los 32 bits tardan unos 0,32 ms, que cabe de sobra en un frame de 16,6 ms.

Para evitar que los objetos salten por la pantalla si un dato llega mal, el hardware (`sio_rx.v`) revisa la cabecera y el comando. Si alguno no es válido, descarta la trama, conserva la anterior en `RX_DATA` y activa `FRAME_ERR` (ver sección 12).


## 4. Comandos y la solución al "Polling"

El mayor reto de usar Maestro-Esclavo es que la FPGA del Jugador 2 (esclavo) no puede avisar por sí sola cuando oprimen un botón, porque no tiene control del reloj para iniciar la transmisión.

Para resolver esto sin que el Jugador 2 sienta *lag*, el maestro va a hacer *polling* (sondeo continuo). Unas 60 veces por segundo, antes de dibujar cada frame, el maestro le envía un comando al esclavo solo para forzarla a devolver el estado de sus botones y coordenadas. 

En el Byte 2 usaremos estos comandos básicos:
* **`0x01`:** Posición o estado del Jugador Local.
* **`0x02`:** Posición o estado del Jugador Rival.
* **`0x03`:** Coordenadas de objetos compartidos (como la pelota).
* **`0xF0`:** Eventos del juego (inicio, pausa, Game Over).
* **`0xF1`:** Mensaje de conexión (*handshake*) para verificar que el cable está puesto antes de arrancar.

### 4.1 Tabla de comandos de comunicación para Pong

La siguiente tabla resume los comandos definidos para el intercambio de información entre la FPGA maestro y la FPGA esclavo, incluyendo la función de cada comando, los datos transportados y el sentido principal de la comunicación.

![Comandos de comunicación para el juego Pong](imagenes/imagenes1Comandos1_pong.png)

**Figura 2.** Comandos de comunicación para el juego Pong entre el maestro y el esclavo.


## 5. Funcionamiento del SIO: intercambio de datos bit a bit

### 5.1 Conexión entre las consolas Game Boy

La comunicación serial del Game Boy se realiza mediante un enlace físico entre las dos consolas. En el caso del sistema multijugador, las dos Game Boy se conectan mediante el Cable Link, permitiendo el intercambio de información entre ambas.

![Dos consolas Game Boy conectadas](imagenes/1Dosconsolas.png)

**Figura 5.** Dos consolas Game Boy conectadas mediante el Cable Link.


### 5.2 Diagrama de tiempos del SIO

El funcionamiento de la comunicación serial puede observarse mediante el diagrama de tiempos del SIO. En este diagrama se muestra la relación entre la señal de reloj `SCK`, las señales de salida `SOUT` y entrada `SIN`, y el registro de desplazamiento `SB`.

![Diagrama de tiempos SIO](imagenes/Imagen_manual.png)

**Figura 7.** Diagrama de tiempos de la comunicación serial SIO.

En la comunicación mostrada en el diagrama, la señal `SCK` comienza en nivel alto. El intercambio de cada bit se realiza mediante dos flancos del reloj:

- **Flanco de bajada:** el contenido del registro `SB` se desplaza hacia la izquierda y el bit más significativo (`SB7`) se presenta en la salida `SOUT`.
- **Flanco de subida:** se lee el valor presente en la entrada `SIN` y este se incorpora en la posición `SB0` del registro.

Este proceso se repite hasta completar los ocho bits de la transferencia.

---

### 5.3 Estado inicial de los registros

Antes de comenzar la transferencia, cada dispositivo posee un registro `SB` de 8 bits que contiene el dato que desea transmitir.

Para representar el intercambio entre las dos FPGA, se pueden identificar los bits del registro del Master como:

`M7, M6, M5, M4, M3, M2, M1, M0`

y los bits del registro del Slave como:

`S7, S6, S5, S4, S3, S2, S1, S0`.

En el estado inicial, ambos registros contienen los datos que cada FPGA desea transmitir.

![Estado inicial del intercambio SIO](imagenes/1%281%29.jpeg)


**Figura 8.** Estado inicial de los registros de desplazamiento y de las señales de comunicación.

En este punto todavía no se ha producido ningún desplazamiento. El reloj `SCK` se encuentra en nivel alto y los bits más significativos de ambos registros (`M7` y `S7`) serán los primeros bits que participarán en el intercambio.

---

### 5.4 Primer flanco de bajada: desplazamiento y salida

Cuando la señal `SCK` cambia de nivel alto a nivel bajo se produce el primer flanco de bajada.

En este momento, cada registro `SB` se desplaza una posición hacia la izquierda. El bit más significativo de cada registro se presenta en la salida correspondiente.

Por lo tanto:

- `M7` sale del registro del Master y se presenta en `SOUT`.
- `S7` sale del registro del Slave y se presenta en su `SOUT`.
- Los demás bits se desplazan una posición hacia la izquierda.
- La posición `SB0` queda disponible para recibir el bit proveniente del otro dispositivo.

![Flanco de bajada y desplazamiento](imagenes/%282%29.png)

**Figura 9.** Primer flanco de bajada: desplazamiento de los registros y presentación de los bits más significativos en las líneas de salida.

Después de este desplazamiento, los bits que estaban en `M6` y `S6` pasan a ocupar las posiciones `M7` y `S7`, respectivamente. Al mismo tiempo, los bits `M7` y `S7` se encuentran disponibles en las líneas de comunicación.

---

### 5.5 Primer flanco de subida: recepción del bit

Después del flanco de bajada, la señal `SCK` vuelve a cambiar de nivel bajo a nivel alto.

En este flanco de subida, cada dispositivo lee el valor presente en su entrada `SIN`. El bit recibido se incorpora en la posición `SB0` que había quedado disponible durante el desplazamiento anterior.

De esta manera:

- El Master recibe el bit que el Slave había colocado en su salida.
- El Slave recibe el bit que el Master había colocado en su salida.
- Ambos dispositivos realizan la recepción simultáneamente.

![Flanco de subida y recepción](imagenes/3%283%29.png)

**Figura 10.** Primer flanco de subida: lectura de los bits presentes en las entradas y almacenamiento en `SB0`.

Por lo tanto, la transferencia es bidireccional. Mientras el Master transmite un bit al Slave, el Slave transmite simultáneamente un bit al Master.

---

### 5.6 Segundo flanco de bajada

Una vez realizada la recepción del primer bit, comienza el siguiente ciclo de transferencia.

Cuando `SCK` vuelve a pasar de nivel alto a nivel bajo, los registros se desplazan nuevamente una posición hacia la izquierda. El siguiente bit que se encontraba en cada registro pasa a ocupar la posición de salida.

En este segundo ciclo, los bits que participan en la transferencia son los que originalmente correspondían a `M6` y `S6`.

![Segundo flanco de bajada](imagenes/4%284%29.png)

**Figura 11.** Segundo flanco de bajada: nuevo desplazamiento de los registros y presentación del siguiente bit.

El procedimiento es el mismo que en el primer ciclo: se desplazan los registros, se presenta el siguiente bit en la salida y se prepara nuevamente la posición `SB0` para recibir el bit proveniente del otro dispositivo.

---

### 5.7 Segundo flanco de subida

Después del segundo flanco de bajada, la señal `SCK` vuelve a pasar de nivel bajo a nivel alto.

En este flanco se realiza nuevamente la lectura de las entradas `SIN`. Los bits presentes en las líneas de comunicación son incorporados en las posiciones `SB0` de los respectivos registros.

![Segundo flanco de subida](imagenes/5%285%29.png)

**Figura 12.** Segundo flanco de subida: recepción del segundo bit intercambiado.

A partir de este punto, el mismo procedimiento continúa para los bits restantes. Cada ciclo está compuesto por un flanco de bajada, en el que se realiza el desplazamiento y se presenta el siguiente bit, y un flanco de subida, en el que se recibe el bit proveniente del otro dispositivo.

---

## 6.Intercambio completo de un byte

El procedimiento anterior se repite hasta completar los ocho bits de los registros. Los bits se intercambian en el siguiente orden:

```text
Ciclo 1: M7 ↔ S7
Ciclo 2: M6 ↔ S6
Ciclo 3: M5 ↔ S5
Ciclo 4: M4 ↔ S4
Ciclo 5: M3 ↔ S3
Ciclo 6: M2 ↔ S2
Ciclo 7: M1 ↔ S1
Ciclo 8: M0 ↔ S0
```

El ejemplo muestra un byte, pero en nuestro diseño el mismo procedimiento se repite para los 32 bits de la trama (ciclos 1 a 32).

<img width="946" height="142" alt="image" src="https://github.com/user-attachments/assets/a2a970bb-6578-4d49-9133-a6ee20b7013d" />

## 7.Arquitectura y diseño funcional del protocolo SIO

### 7.1 Diagrama de arquitectura

![Diagrama de arquitectura](Diagramas/Arquitectura.png)

> **Nota:** Organización general del sistema y la interconexión entre sus bloques principales.

### 7.2 Diagrama de caja negra

![Diagrama de caja negra](Diagramas/Caja_negra.png)

> **Nota:** Representa las entradas y salidas principales del módulo SIO dentro del sistema.

### 7.3 Diagrama de flujo del controlador multijugador de Red

Se describe el funcionamiento del sistema de comunicación multijugador implementado entre dos FPGA mediante un protocolo SIO síncrono con arquitectura Maestro–Esclavo. El propósito del controlador es permitir el intercambio de información asociada al estado del juego entre dos consolas con pantallas independientes, manteniendo la sincronización de los jugadores durante la ejecución del videojuego.

![Diagrama de flujo del controlador](imagenes/Diagrama_flujo.png)

## 8. Diagrama de Flujo de Señales

![Diagrama de Flujo de Señales](Diagramas/Proyecto_Digital-Diagrama_32bits.drawio.png)

Versión con verificación: [`Diagramas/final/10_flujo_tx_rx_verificacion.jpg`](Diagramas/final/10_flujo_tx_rx_verificacion.jpg). Evolución de cuatro tramas seguidas: [`Diagramas/10_evolucion_4tramas.png`](Diagramas/10_evolucion_4tramas.png).

El diagrama describe el intercambio simultáneo de una trama de **32 bits** mediante el protocolo SIO, bajo una arquitectura **maestro-esclavo** y comunicación **Full Duplex**.

### Secuencia de funcionamiento

1. **Inicialización:** carga del registro `TX`, limpieza del registro `RX` e inicialización del contador `Count_bit`.
2. **Transmisión:** durante el flanco de bajada (`F_DOWN`), se transmite el bit más significativo de `TX` mediante `SO`.
3. **Recepción:** durante el flanco de subida (`F_UP`), se captura el bit de `SI`, se almacena en `RX` y se incrementa el contador.
4. **Validación:** al completar los 32 bits, se verifica la trama mediante `FRAME_OK`.
5. **Finalización:** se almacena o descarta la información según el resultado de la validación.

| Condición | Señal | Resultado |
| :---: | :---: | :--- |
| `FRAME_OK = 1` | `COMMIT` | Almacenar trama. |
| `FRAME_OK = 0` | `FRAME_ERROR` | Descartar trama. |

> [!NOTE]
> La transmisión y recepción se realizan simultáneamente, utilizando 32 ciclos del reloj `SC` generado por el maestro.

---

## 9. Máquina de estados del protocolo SIO

![Máquina de estados del protocolo SIO](Diagramas/Maquina_estados.png)

La máquina de estados funcional está conformada por **siete etapas**, encargadas de controlar la transmisión, recepción, validación y almacenamiento de una trama de 32 bits.

### Descripción de los estados

| Estado | Descripción |
| :--- | :--- |
| **`CARGAR`** | Inicializa los registros `TX`, `RX` y el contador de bits. |
| **`ENVIAR`** | Transmite un bit mediante `SO` durante `F_DOWN`. |
| **`RECIBIR`** | Captura un bit mediante `SI` durante `F_UP` e incrementa el contador. |
| **`VALIDAR`** | Comprueba la cabecera y el comando mediante `FRAME_OK`. |
| **`GUARDAR`** | Activa `COMMIT` y almacena la trama válida. |
| **`ERROR`** | Activa `FRAME_ERROR` y descarta la trama incorrecta. |
| **`FINISH`** | Finaliza el intercambio y permite una nueva transferencia. |

### Transiciones principales

- **Intercambio de bits:** `ENVIAR` ↔ `RECIBIR`, hasta completar los 32 bits.
- **Trama válida:** `VALIDAR` → `GUARDAR` → `FINISH`.
- **Trama inválida:** `VALIDAR` → `ERROR` → `FINISH`.

> [!IMPORTANT]
> En la implementación RTL, las etapas `ENVIAR` y `RECIBIR` se integran en el estado `SHIFT`, mientras que `FINISH` representa el retorno a la condición de espera.

### FSM del RTL (`sio_ctrl.v`) para maestro y esclavo

| Maestro | Esclavo |
|---|---|
| ![FSM del maestro](imagenes/FMS_Maestro.png) | ![FSM del esclavo](imagenes/FMS_Esclavo.png) |

Maestro: `IDLE → LOAD → SHIFT → CHECK → ACCEPT / ERROR → IDLE`. Esclavo: `SYNC → READY → SHIFT → CHECK → ACCEPT → READY` (con error vuelve a `SYNC`). Versiones de trabajo: [estados del maestro](Diagramas/Proyecto_Digital-Estados_M_V1.drawio.png), [estados del esclavo](Diagramas/Proyecto_Digital-Estados_E_V1.drawio.png), [FMS1](Diagramas/FMS1.drawio.png), [FMS2](Diagramas/FMS2.drawio.png), [FSM multijugador](Diagramas/fmsMultiplayer.drawio.png), [FSM del maestro (drawio)](imagenes/FMS_Maestro.drawio.png).

## 10. DATAPATH
<img width="216" height="271" alt="imagen" src="https://github.com/user-attachments/assets/fac1a771-8abb-46da-888a-89479ebc3ba0" />


![Datapath del SIO](datapathdef.png)

La ruta de datos se obtiene identificando los elementos de hardware que ejecutan las operaciones del algoritmo:  TX y RX, y contador
Se utiliza una correspondencia entre el diagrama de flujo, la máquina de estados y la ruta de datos, facilitando la identificación de las operaciones y su relación con los elementos de hardware.

Versiones de trabajo del datapath y de los bloques: [datapath](Diagramas/datapath.drawio.png), [datapath 1](Diagramas/datapath1.drawio.png), [datapath probable](Diagramas/datapathProbable.drawio.png), [diagrama de bloques](Diagramas/diagramaBloques.png), [bloques 2](Diagramas/bloques22.png), [bloques 3](Diagramas/blocksss.png), [señales](Diagramas/sss.drawio.png).


## 11. Módulos RTL en Verilog

| Archivo | Responsabilidad |
|---|---|
| `sio_ctrl.v` | FSM maestro y esclavo |
| `sio_tx.v` | Transmisión PISO |
| `sio_rx.v` | Recepción SIPO y validación |
| `sio_count.v` | Conteo de bits |
| `sio_timing.v` | Temporización y sincronización |
| `sio_top.v` | Interconexión del núcleo |
| `perip_sio.v` | Interfaz MMIO; sondeo automático en KUBIX |
| `perip_sio_par.v` | Dos nodos (maestro y esclavo) en una FPGA, diseño A (ver sección 14) |

| Responsable | Módulos |
|---|---|
| Cristian Rojas | [`sio_timing.v`](cores/sio/rtl/sio_timing.v), [`sio_top.v`](cores/sio/rtl/sio_top.v) |
| Dania Pérez | [`sio_ctrl.v`](cores/sio/rtl/sio_ctrl.v) |
| Isaías Gallardo | [`sio_tx.v`](cores/sio/rtl/sio_tx.v), [`sio_count.v`](cores/sio/rtl/sio_count.v) |
| Julián Gómez | [`sio_rx.v`](cores/sio/rtl/sio_rx.v), [`perip_sio.v`](cores/sio/rtl/perip_sio.v), [`perip_sio_par.v`](cores/sio/rtl/perip_sio_par.v), firmware e integración |

Cada módulo tiene su testbench `*_TB.v` en la misma carpeta.

En KUBIX-main los módulos están en `rtl/cores/sio/`. El repositorio de desarrollo MultijugadorRed usa la ruta `cores/sio/rtl/` según el documento inicial. Los seis módulos del núcleo (`sio_*`) son los mismos; el `perip_sio.v` de KUBIX es la versión automática descrita en la sección 12.4.

## 12. Registros CSR (mapa de memoria)

### 12.1 Topología y roles

Cada enlace SIO une dos FPGAs en una pareja fija: una es el maestro y la otra el esclavo.

- El rol de cada FPGA queda fijo en hardware con el parámetro `IS_MASTER` de `perip_sio.v`, que se define al sintetizar el bitstream de cada FPGA. Desde el firmware no se puede cambiar.
- Cada maestro solo habla con su esclavo, porque cada pareja tiene su propio cable punto a punto.
- Como el rol es fijo, nunca puede haber dos maestros manejando la misma línea SC, y tampoco hace falta pin de selección (CS).
- En el maestro el pin SC siempre es salida y en el esclavo siempre es entrada, así que no se necesita lógica *tri-state*.

### 12.2 Dirección base

El decodificador del SoC usa `mem_addr[31:16]`. En la primera versión se escogió `0x004A_0000` (`cs11`), pero esa ventana la tomó la MAX7219. En la consola KUBIX el integrador asignó al multijugador **`0x004B_0000` con `cs[2]`** ([PR #19](https://github.com/KUBIX2026/KUBIX/pull/19)):

| Rango | Periférico | Archivo RTL |
|---|---|---|
| `0x004B_0000 – 0x004B_FFFF` | Multijugador SIO (KUBIX) | [`rtl/cores/sio/perip_sio.v`](https://github.com/KUBIX2026/KUBIX/blob/main/rtl/cores/sio/perip_sio.v) |
| `0x004A_0000 – 0x004A_FFFF` | Versión de desarrollo de este repositorio (`integracion/`) | [`cores/sio/rtl/perip_sio.v`](cores/sio/rtl/perip_sio.v) |

Como cada FPGA tiene su propio SoC, el periférico queda en la misma dirección en las dos y el firmware es el mismo. Lo único que cambia es el rol que se lee en `STATUS.MASTER`.

### 12.3 Interfaz con el bus

El periférico usa los mismos puertos que los demás periféricos del SoC (`clk`, `reset`, `d_in[31:0]`, `cs`, `addr[4:0]`, `rd`, `wr`, `d_out[31:0]`). El decodificador genera `cs` y entrega en `addr` la dirección local. `d_in` viene de `mem_wdata` y la lectura de `d_out` es registrada, igual que en el periférico PS/2. Solo se hacen accesos de 32 bits.

### 12.4 Tabla de registros

La dirección es `BASE + offset`, con `BASE = 0x004B_0000` en KUBIX (`0x004A_0000` en los archivos de `integracion/` de este repositorio). En este repositorio `perip_sio.v` solo decodifica `addr[3:0]`, así que `0x10`–`0x1C` son alias de `0x00`–`0x0C`; la versión de KUBIX decodifica `addr[4:0]`.

| Dirección | Offset | Registro | Acceso | Bits |
|---|---|---|---|---|
| `BASE + 0x00` | `0x00` | `CTRL` | W | `[0]` START (pulso): el maestro pide un intercambio, en el esclavo se ignora. La petición se guarda en `start_req` hasta que la FSM sale de `IDLE`, porque `IDLE` también espera `GAP_OK = 1`. `[1]` ACK_RX (pulso): el CPU ya leyó `RX_DATA`, baja `RX_PENDING` y `OVERRUN`. `[2]` CLR_ERR (pulso): borra `FRAME_ERR` y `TIMEOUT`. `[31:3]` reservados. Se lee como 0 |
| `BASE + 0x04` | `0x04` | `STATUS` | R | `[0]` BUSY: en el maestro vale 1 si `start_req = 1` o si la FSM no está en `IDLE`; en el esclavo vale 1 desde que empieza la trama hasta que se guarda o se descarta (`SHIFT`, `CHECK`, `ACCEPT`, `ERROR`). `[1]` RX_PENDING: hay una trama válida sin leer en `RX_DATA`. `[2]` OVERRUN: llegó otra trama válida antes de leer la anterior (se guarda la más nueva). `[3]` FRAME_ERR: la última trama llegó con cabecera o comando inválido. `[4]` TIMEOUT: (esclavo) SC se detuvo a mitad de trama. `[5]` MASTER: rol de esta FPGA (1 = maestro, 0 = esclavo). `[31:6]` en 0 |
| `BASE + 0x08` | `0x08` | `TX_DATA` | R/W | `[23:16]` CMD, `[15:8]` DATO1, `[7:0]` DATO2. `[31:24]` no se usan. La cabecera `0xAA` la pone el hardware |
| `BASE + 0x0C` | `0x0C` | `RX_DATA` | R | `[31:24]` cabecera (`0xAA`), `[23:16]` CMD, `[15:8]` DATO1, `[7:0]` DATO2 de la última trama válida |

Después de `rst`: `STATUS` queda en 0 excepto el bit `MASTER`, `TX_DATA = 0`, `RX_DATA = 0` y SC queda en reposo alto.

**Registros de la versión de KUBIX** (envío automático cada 1 ms, trama `AA | 01 | NES | PS2`, ACK automático):

| Offset | Registro | Contenido |
|---|---|---|
| `0x00` | CTRL (W) | `[2]` CLR_ERR |
| `0x04` | STATUS (R) | `[0]` BUSY, `[3]` FRAME_ERR, `[4]` TIMEOUT, `[5]` MASTER, `[6]` ENLACE (llegan tramas válidas; baja tras 20 ms sin tramas) |
| `0x08` / `0x0C` | TX_DATA / RX_DATA (R) | Trama que se manda / última trama válida |
| `0x10` | NES_REMOTO (R) | Botones del NES que llegaron por el protocolo |
| `0x14` | PS2_REMOTO (R) | Botones del teclado que llegaron por el protocolo |

Como cada trama se libera sola, en KUBIX no hay `OVERRUN`: los registros siempre tienen la última trama.

### 12.5 Relación con las señales del datapath

| Bit CSR | Señal interna | Módulo |
|---|---|---|
| `CTRL.START` | `start` (por medio de `start_req`, junto con `GAP_OK` para pasar de `IDLE` a `LOAD`) | `sio_ctrl.v` |
| `CTRL.ACK_RX` | `ack_rx` | `sio_rx.v` |
| `STATUS.BUSY` | `busy` (vuelve a 0 después de `ACCEPT` o `ERROR`) | `sio_ctrl.v` |
| `STATUS.RX_PENDING` | `rx_pending` (se activa con `COMMIT` en `ACCEPT`) | `sio_rx.v` |
| `STATUS.OVERRUN` | `overrun` | `sio_rx.v` |
| `STATUS.FRAME_ERR` | `frame_error` (estado `ERROR` del maestro y del esclavo) | `sio_ctrl.v` |
| `STATUS.TIMEOUT` | `timeout` | `sio_timing.v` |
| `STATUS.MASTER` | parámetro `IS_MASTER` (elige la FSM y la dirección del pin SC) | `perip_sio.v` → `sio_top.v` |
| `TX_DATA` | registro que se copia al registro de desplazamiento en `LOAD` (maestro) o `READY` (esclavo) | `sio_tx.v` |
| `RX_DATA` | `rx_frame` (`RX_FRAME` en el datapath) | `sio_rx.v` |

### 12.6 Trama

32 bits (4 bytes), MSB primero: `0xAA | CMD | DATO1 | DATO2`. El contador de `sio_count.v` va de 0 a 31 y `LAST` se activa en el bit 31.

Ojo: el receptor no busca el `0xAA` entre los bits. La trama empieza después del GAP (SC quieto en alto) y se cuentan exactamente 32 bits, entonces la cabecera se reconoce por su posición. Por eso, si un dato vale `0xAA` (por ejemplo una coordenada en 170), no se confunde con la cabecera.

### 12.7 Casos de error

| Caso | Qué pasa |
|---|---|
| `START` en el esclavo | se ignora |
| `START` con `GAP_OK = 0` | queda en espera (`start_req`) y la trama arranca cuando `GAP_OK = 1` |
| `START` con `BUSY = 1` | se ignora |
| Escribir `TX_DATA` con `BUSY = 1` | se usa en la siguiente trama, la que está en curso no cambia |
| Trama con cabecera o comando inválido | se descarta, `RX_DATA` conserva la anterior y `FRAME_ERR = 1` |
| Trama válida con `RX_PENDING = 1` | `RX_DATA` se reemplaza por la nueva y `OVERRUN = 1` |
| (Esclavo) SC se detiene a mitad de trama | se descarta lo recibido, `TIMEOUT = 1` y la FSM vuelve a `SYNC` |
| (Maestro) cable desconectado | SI queda en alto por el *pull-up*, llega `0xFF` en la cabecera y `FRAME_ERR = 1` |

`FRAME_ERR` y `TIMEOUT` se quedan en 1 hasta escribir `CLR_ERR`. `RX_PENDING` y `OVERRUN` se borran con `ACK_RX`.

### 12.8 Uso desde C

Se llama una vez por frame, durante el VBLANK (ver sección 13.3). El mismo firmware corre en las dos FPGAs y al arrancar lee `STATUS.MASTER` para saber si es maestro o esclavo.

Antes de empezar el juego se hace el handshake (ver el diagrama de flujo del controlador multijugador de Red): las dos consolas intercambian el comando `0xF1` con los códigos `0xFF` y `0xEE`. El maestro repite el intercambio hasta recibir la respuesta (conexión establecida) o hasta agotar los intentos (error / desconexión). Esto lo hace `hw_sio_handshake()`.

**Maestro:**
1. Escribir `TX_DATA` con el comando y los datos.
2. Escribir `CTRL = START`.
3. Esperar a que `STATUS.BUSY = 0` (32 bits a 100 kHz son unos 0,32 ms).
4. Si `STATUS.RX_PENDING = 1`, leer `RX_DATA` y escribir `CTRL = ACK_RX`.

**Esclavo:**
1. Mantener `TX_DATA` actualizado con su estado, que se envía en la siguiente trama que inicie el maestro.
2. Si `STATUS.RX_PENDING = 1`, leer `RX_DATA` y escribir `CTRL = ACK_RX`.

El driver está en [`cores/sio/firmware/hwsio.c`](cores/sio/firmware/hwsio.c). Las direcciones y los bits van en [`sio_registros.h`](cores/sio/firmware/sio_registros.h) y los prototipos en [`sio_prototipos.h`](cores/sio/firmware/sio_prototipos.h). Funciones: `hw_sio_cargar()`, `hw_sio_intercambio()`, `hw_sio_recibir()`, `hw_sio_handshake()` y `hw_sio_borrar_errores()`; para dos pantallas en una FPGA, [`hwsio_par.c`](cores/sio/firmware/hwsio_par.c). La prueba en C es [`cores/sio/firmware/test_sio.c`](cores/sio/firmware/test_sio.c): el mismo programa corre en las dos FPGAs y se simuló con dos SoC completos (maestro a 25 MHz y esclavo a 27 MHz) sin fallas. La integración al SoC está explicada en [`integracion/README.md`](integracion/README.md).

En KUBIX, como el periférico manda y recibe solo, el firmware no necesita driver: lee `SIO_NES`, `SIO_PS2` y el bit ENLACE de `STATUS` (programa [`sio_test.c`](https://github.com/KUBIX2026/KUBIX/blob/main/firmware/PROGRAMS/sio_test.c)).


## 13. Coordinación e Impacto en otros módulos

Al cambiar la arquitectura a un modelo Maestro-Esclavo (SIO), nuestro módulo interactúa de forma diferente con el resto del sistema. A continuación, detallamos cómo podríamos afectar a los demás grupos de desarrollo y el plan de mitigación para cada caso:

### 13.1 Equipo de `software_juegos`
*   **Dificultad:** En un diseño normal *Peer-to-Peer*, el código del juego sería exactamente igual en ambas FPGAs. Ahora, la lógica cambia: la consola maestro tiene que estar pidiendo datos (haciendo *polling*), mientras que el esclavo solo responde. Si les pasamos el hardware así en crudo, les vamos a complicar el ciclo de programación del juego.
*   **Solución:** Les vamos a entregar una librería en C (`hwsio.c`, dentro de `libfemtorv` como el driver del PS/2) con funciones ya listas (`hw_sio_handshake()`, `hw_sio_cargar()`, `hw_sio_intercambio()`, `hw_sio_recibir()`). La idea es que ellos solo llamen a esas funciones en su ciclo principal y la librería se encargue por debajo de saber si la pantalla es maestro o esclavo (lo lee de `STATUS.MASTER`), entregándoles los datos ya listos para usar.

### 13.2 Equipos de periféricos (`nes_controller.v`, `ps2_keyboard.v`, `ps2_mouse`)
*   **Dificultad:** Nuestro módulo SIO es el puente que manda los botones presionados o las posiciones del mouse al otro jugador. Si el grupo de NES o teclado decide cambiar el orden de los datos (por ejemplo, que el botón "A" ya no es el bit 0 sino el bit 2), la consola rival va a interpretar comandos erróneos y arruinará la partida.
*   **Solución:** Vamos a definir un "Contrato de Datos" estricto. Acordaremos un mapa de bits fijo e inamovible para el Byte 3 y Byte 4 de nuestra trama. Nuestro módulo SIO no va a procesar qué botón se oprimió, solo tomará el registro en crudo que ellos nos pasen desde su hardware y lo mandaremos al otro lado de forma transparente.

### 13.3 Equipos visuales (`Display-Driver`, `MAX7219-`)
*   **Dificultad:** El protocolo SIO detiene al procesador mientras genera los 32 pulsos de reloj del intercambio. Si esta pequeña pausa ocurre justo en el momento en que la FPGA está dibujando la pantalla o la matriz LED, se pueden generar parpadeos (*flickering*) o cortes en la imagen (*tearing*).
*   **Solución:** Coordinaremos con ellos y con los de software para que la función de actualizar el multijugador se llame exclusivamente durante el *Vertical Blanking* (VBLANK). Este es el milisegundo exacto en el que la pantalla termina de dibujar un cuadro y el sistema está inactivo, evitando así cualquier interrupción visual.

### 13.4 Equipo de `UART` y otros protocolos (`I2C_Master`, `spi_flash_ctrl`)
*   **Dificultad:** Todos los módulos de comunicación necesitan conectar cables físicos a los pines de expansión de la FPGA. Si no nos hablamos, podríamos terminar asignando los mismos pines en el archivo de restricciones (`.cst`) para el TX del UART o el I2C, y para el reloj `SC` de nuestro SIO, causando un cortocircuito lógico.
*   **Solución:** Al abandonar nosotros el protocolo UART y usar SIO, ya liberamos carga en el bus y evitamos duplicar módulos. Para solucionar el tema físico, crearemos un documento compartido del "Pinout" general del proyecto para reservar oficialmente nuestros 3 pines físicos (`SC`, `SI`, `SO`) y asegurar que ningún otro grupo los intente usar. En la Tang Nano 9K los pines del SIO quedaron en **72 (SC), 73 (SO) y 74 (SI)**.

## 14. Implementación en una sola FPGA

La consola KUBIX quedó con **una sola FPGA y una sola pantalla**. Como el protocolo es maestro-esclavo, para usarlo en una sola placa se ponen los dos nodos (maestro y esclavo) dentro de la misma FPGA, unidos con los tres hilos del protocolo (`SC`, maestro→esclavo y esclavo→maestro). La comunicación sigue siendo síncrona **Full-Duplex** con tramas de **32 bits**.

Hubo dos versiones de esta idea:

| | Diseño A (este repositorio) | Versión de KUBIX |
|---|---|---|
| Módulo | [`perip_sio_par.v`](cores/sio/rtl/perip_sio_par.v): dos nodos en un periférico, `addr[4]` elige maestro (0x00–0x0C) o esclavo (0x10–0x1C) | Dos `perip_sio` en el `SOC.v`: `sio0` (maestro, el que ve el CPU) y `sio1` (esclavo interno, sin dirección) |
| Quién arma las tramas | El firmware (`hwsio_par.c`) | El hardware, cada 1 ms |
| Qué viaja | Lo que el juego cargue (`CMD`, `DATO1`, `DATO2`) | El estado de los controles: `AA \| 01 \| NES \| PS2` |
| Uso | Pensado para dos pantallas en una placa | Pong modo MULTI: las flechas del jugador 2 viajan por el protocolo |

### 14.1 Diseño A: `perip_sio_par`

![Arquitectura del sistema](Diagramas/Arquitectura_SIO_una_FPGA.png)

Ambos nodos comparten el reloj y reset del sistema. El maestro genera `SC`, mientras que las señales `m2e` y `e2m` permiten el intercambio bidireccional de datos. Los tres hilos también salen a pines (`dbg_*`) para medirlos.

| Parámetro | Especificación |
|---|---|
| FPGA | 1 |
| Procesador | FemtoRV32 |
| Nodos SIO | Maestro y esclavo |
| Longitud de trama | 32 bits |
| Frecuencia SC | 100 kHz |
| Tiempo nominal por trama | 320 µs |
| Interfaz | MMIO / CSR |

| Archivo | Función |
|---|---|
| [`perip_sio_par.v`](cores/sio/rtl/perip_sio_par.v) | Interconexión de los nodos SIO. |
| [`perip_sio.v`](cores/sio/rtl/perip_sio.v) | Interfaz MMIO de cada nodo. |
| [`SOC.v`](integracion/una_fpga/SOC.v) | Integración con FemtoRV32. |
| [`hwsio_par.c`](cores/sio/firmware/hwsio_par.c) | Driver de comunicación. |
| [`test_sio_par.c`](cores/sio/firmware/test_sio_par.c) | Firmware de prueba. |
| [`bench_sio_par.v`](integracion/una_fpga/bench_sio_par.v) | Banco de simulación del SoC. |

### 14.2 Versión de KUBIX: dos `perip_sio` dentro de la FPGA

```
            SC (100 kHz, lo genera el maestro)
 sio0     ───────────────────────────────▶   sio1
 MAESTRO  SO ─────────────────────────▶ SI   ESCLAVO
 (CPU)    SI ◀───────────────────────── SO   (flechas del teclado)
```

- `sio0` es el periférico que ve el CPU en `0x004B_0000`. `sio1` no tiene dirección: solo manda los botones del jugador 2.
- Las flechas del teclado llegan con el prefijo `E0` y el periférico PS/2 de la consola no las usa, por eso un módulo propio (`sio_flechas.v`) las lee de los mismos pines y se las pasa a `sio1`.
- En Pong modo MULTI el jugador 2 se lee de `SIO_PS2`, o sea, después de pasar por el protocolo. En modo LOCAL se lee el teclado directo.
- Los pines 72, 73 y 74 sacan `SC`, maestro→esclavo y esclavo→maestro para verlos con el analizador lógico.
- El mismo `SOC.v` sirve para dos placas con cable (`make NANO9K.synth SIO_ROL=maestro` o `SIO_ROL=esclavo`).

Estado: simulada con el SoC completo (W/S y flechas en el mismo teclado, 0 fallas) y sintetizada para la Tang Nano 9K a 27 MHz. En `main` de KUBIX está la versión de dos placas ([PR #19](https://github.com/KUBIX2026/KUBIX/pull/19)); la de una placa está pendiente de entrar.

### 14.3 Simulación y resultados

La simulación verifica el funcionamiento conjunto del procesador, el firmware y los dos nodos SIO.

| Banco | Qué prueba | Resultado |
|---|---|---|
| [`integracion/una_fpga/bench_sio_par.v`](integracion/una_fpga/bench_sio_par.v) | SoC con `perip_sio_par` y `test_sio_par.c` | [`resultado_sim.txt`](integracion/una_fpga/resultado_sim.txt) |
| [`integracion/varias_fpga/bench_sio.v`](integracion/varias_fpga/bench_sio.v) | Dos SoC completos (maestro y esclavo con relojes distintos) y `test_sio.c` | [`resultado_sim.txt`](integracion/varias_fpga/resultado_sim.txt) |

### 14.4 Prueba en la placa (Tang Nano 9K)

Se probó el protocolo en una Tang Nano 9K sola, con un bitstream de demostración que usa los mismos `perip_sio` y `sio_*`, sin CPU: el esclavo manda `AA | 01 | contador | botón S2` y el maestro muestra lo que recibe en los LEDs y por la UART (115200). El botón S1 corta la línea esclavo→maestro, como un cable suelto.

| Acción | Terminal | LEDs |
|---|---|---|
| Nada | `AA 01 03 00 E1` (el contador sube cada 0,5 s) | LED0 (ENLACE) prendido, LED2 a LED5 cuentan |
| Presionar S2 | el último byte pasa a `10` | se prende LED1 |
| Mantener S1 | `00 00 00 00 E0` (ENLACE cae a los 20 ms) | se apagan |
| Soltar S1 | vuelve `AA 01 ... E1` | vuelven a contar |

Video de una prueba anterior (3 de diciembre): [`videos/WhatsApp Video 2026-12-03 at 11.40.12 AM.mp4`](videos/WhatsApp%20Video%202026-12-03%20at%2011.40.12%20AM.mp4).

---

### Integración y verificación conjunta

La integración del protocolo SIO se realizó a partir de los módulos RTL desarrollados por los cuatro integrantes del equipo. Cada módulo fue acompañado de pruebas individuales para verificar su funcionamiento antes de la integración del sistema.

La verificación contempló los siguientes aspectos:

- Intercambio simultáneo de información en ambos sentidos.
- Transferencias completas y consecutivas de 32 bits.
- Validación de cabeceras y comandos.
- Detección de errores y condiciones de tiempo de espera.
- Recepción pendiente y activación de `OVERRUN`.
- Confirmación de lectura mediante `ACK_RX`.
- Integración hardware-software con el procesador FemtoRV32.

Se utilizaron testbenches con comprobaciones automáticas y formas de onda para su análisis mediante GTKWave.

| Testbench | Responsable | Resultado |
|---|---|---|
| [`sio_count_TB.v`](cores/sio/rtl/sio_count_TB.v) | Isaías Gallardo | 0 fallas |
| [`sio_tx_TB.v`](cores/sio/rtl/sio_tx_TB.v) | Isaías Gallardo | 0 fallas |
| [`sio_ctrl_TB.v`](cores/sio/rtl/sio_ctrl_TB.v) | Dania Pérez | 0 fallas |
| [`sio_rx_TB.v`](cores/sio/rtl/sio_rx_TB.v) | Julián Gómez | 32 verificaciones, 0 fallas |
| [`sio_timing_TB.v`](cores/sio/rtl/sio_timing_TB.v) | Cristian Rojas | 0 fallas |
| [`sio_top_TB.v`](cores/sio/rtl/sio_top_TB.v) | Cristian Rojas | 0 fallas (maestro y esclavo completos: tramas, handshake, OVERRUN, comando inválido, ruido en SC, cable suelto) |

Los resultados registrados respaldan el funcionamiento lógico del protocolo SIO en las arquitecturas de dos FPGA y una sola FPGA.

La validación física y la verificación de recursos y temporización del sistema completo corresponden a la integración final de KUBIX.

**Documentación y evidencias:**

- [Módulos RTL y testbenches](cores/sio/rtl/)
- [Integración al SoC](integracion/README.md)
- [Implementación en dos FPGA](integracion/varias_fpga/)
- [Implementación en una sola FPGA](integracion/una_fpga/)

## 15. Cómo correr las simulaciones

Se necesita Icarus Verilog (`iverilog`) y, para ver las ondas, GTKWave.

```bash
git clone https://github.com/KUBIX2026/MultijugadorRed.git
cd MultijugadorRed/cores/sio/rtl

# núcleo completo: maestro y esclavo
iverilog -g2012 -o sio_top_sim sio_top_TB.v sio_top.v sio_timing.v sio_ctrl.v sio_tx.v sio_count.v sio_rx.v
vvp sio_top_sim
gtkwave sio_top_TB.vcd &

# un módulo solo, por ejemplo el receptor
iverilog -g2012 -o sio_rx_sim sio_rx_TB.v sio_rx.v
vvp sio_rx_sim
```

Cada banco termina con `RESULTADO: 0 fallas`.

## Otras figuras del repositorio

Figuras de investigación, comparaciones y versiones anteriores que no aparecen arriba, para que no haya que buscarlas en las carpetas.

| Figura | Archivo |
|---|---|
| Intercambio bit a bit, paso 1: estado inicial (versión en fondo oscuro) | [`imagenes/1.png`](imagenes/1.png) |
| Intercambio bit a bit, paso 2: primer flanco de bajada (fondo oscuro) | [`imagenes/2.png`](imagenes/2.png) |
| Dos Game Boy conectadas | [`imagenes/2Nintendos_GameBoy_Conectadas.JPG`](imagenes/2Nintendos_GameBoy_Conectadas.JPG) |
| Primer flanco de subida (versión en jpg) | [`imagenes/3(3).jpg`](imagenes/3%283%29.jpg) |
| Intercambio bit a bit, paso 3: primer flanco de subida (fondo oscuro) | [`imagenes/3.png`](imagenes/3.png) |
| Segundo flanco de bajada (versión en jpg) | [`imagenes/4(4).jpg`](imagenes/4%284%29.jpg) |
| Intercambio bit a bit, paso 4: segundo flanco de bajada (fondo oscuro) | [`imagenes/4.png`](imagenes/4.png) |
| Segundo flanco de subida (versión en jpg) | [`imagenes/5(5).jpg`](imagenes/5%285%29.jpg) |
| Intercambio bit a bit, paso 5: segundo flanco de subida (fondo oscuro) | [`imagenes/5.png`](imagenes/5.png) |
| Tabla de comandos para Pong (versión en texto) | [`imagenes/Comandos_pong.png`](imagenes/Comandos_pong.png) |
| Dos consolas Game Boy conectadas (foto) | [`imagenes/Dos consolas Game Boy conectadas.JPG`](imagenes/Dos%20consolas%20Game%20Boy%20conectadas.JPG) |
| Formato de trama UART (comparación) | [`imagenes/Formato_UART.png`](imagenes/Formato_UART.png) |
| Conectores del Cable Link (foto) | [`imagenes/Pines_Cable_Link.png`](imagenes/Pines_Cable_Link.png) |
| Proceso de intercambio entre maestro y esclavo (borrador) | [`imagenes/Proceso de Intercambio.png`](imagenes/Proceso%20de%20Intercambio.png) |
| Comunicación asíncrona (comparación) | [`imagenes/comunicacion_asincrona.png`](imagenes/comunicacion_asincrona.png) |
| Conexión UART (comparación) | [`imagenes/conexion_uart.png`](imagenes/conexion_uart.png) |
| Diagrama de tiempos del SIO | [`imagenes/sio_timing_chart.png`](imagenes/sio_timing_chart.png) |
| Tipos de comunicación serie | [`imagenes/tipos_comunicacion.png`](imagenes/tipos_comunicacion.png) |
| Transmisión UART (comparación) | [`imagenes/transmision_uart.png`](imagenes/transmision_uart.png) |
| Forma de onda del Cable Link de Game Boy (intercambio de 1 byte) | [`imagenes/waveform_nintendo_link.png`](imagenes/waveform_nintendo_link.png) |

## Referencias

| Recurso | Uso en el proyecto |
| --- | --- |
| [Repositorio docente — digital_UN](https://github.com/cicamargoba/digital_UN) | Material y plataforma de la asignatura. |
| [Material del curso enlazado por KUBIX — digital_UN/2026_1](https://github.com/cicamargoba/digital_UN/tree/main/2026_1) | Referencia del repositorio de la organización al curso de Electrónica Digital I. |
| [Organización KUBIX2026](https://github.com/KUBIX2026) | Arquitectura compartida y repositorios de los equipos. |
| [Repositorio general KUBIX](https://github.com/KUBIX2026/KUBIX) | Integración de los periféricos al SoC. |
| [Protocolo SIO del equipo](Protocolo.md) | Desarrollo conceptual y contrato de comunicación. |
| [Integración al SoC FemtoRV](integracion/README.md) | Registros, firmware, dependencias y procedimientos de integración. |

## Autores

Proyecto desarrollado por el equipo de **Multijugador de Red — KUBIX**, en el marco de la asignatura Electrónica Digital I.
- Cristian Rojas
- Julián Gómez
- Isaías Gallardo
- Dania Pérez
