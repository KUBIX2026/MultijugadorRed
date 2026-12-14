# Documentación de Diseño — Periférico Multijugador SIO

Este directorio presenta los artefactos de diseño definitivos del protocolo maestro-esclavo **SIO** siguiendo una metodología de diseño descendente (*top-down*), desde la abstracción de caja negra hasta la arquitectura RTL de 32 bits.

---

## 1. Diagrama de Caja Negra
<!-- Responsable: Dania Pérez -->
![Caja Negra SIO](./01_caja_negra.png)

*Descripción pendiente: (Explicar entradas DATA_IN[23:0], START, SI, SC_IN y salidas DATA_OUT[31:0], DONE, FRAME_ERROR, SO, SC_OUT).*

---

## 2. Arquitectura General (Maestro – Esclavo)
<!-- Responsable: Dania Pérez -->
![Arquitectura Maestro Esclavo](./02_arquitectura_maestro_esclavo.png)

*Descripción pendiente: (Explicar la comunicación síncrona full-duplex a 100 kHz, cruce de líneas SO/SI, reloj SC y referencia GND).*

---

## 3. Diagrama de Flujo Algorítmico (32 bits)
<!-- Responsable: Julián Gómez -->
![Flujo 32 bits](./03_flujo_32bits.png)

*Descripción pendiente: (Explicar la secuencia de carga, desplazamiento en flanco de bajada, muestreo en flanco de subida, conteo de 32 bits y validación).*

---

## 4. Máquina de Estados Finitos (FSM Unificada)
<!-- Responsable: Julián Gómez -->
![FSM 32 bits](./04_fsm_unificada_32bits.png)

*Descripción pendiente: (Explicar los 7 estados: CARGAR, ENVIAR, RECIBIR, VALIDAR, GUARDAR, ERROR y FINISH).*

---

## 5. Ruta de Datos (Datapath)
<!-- Responsable: Isaías Gallardo -->
![Datapath SIO](./05_datapath_32bits.png)

*Descripción pendiente: (Explicar los registros de desplazamiento TX y RX, contador de bits, comparador, validador de cabecera 0xAA/comando y registro de salida).*

---

## 6. Cartas ASM de Control (Maestro y Esclavo)
<!-- Responsable: Dania Pérez -->

### 6.1 ASM Maestro (`sio_ctrl` — Modo Maestro)
![ASM Maestro](./06_asm_maestro.png)

*Descripción pendiente: (Explicar estados M_LOAD, M_SHIFT, M_CHECK, M_ACCEPT, M_ERROR y señales de control hacia el datapath).*

### 6.2 ASM Esclavo (`sio_ctrl` — Modo Esclavo)
![ASM Esclavo](./07_asm_esclavo.png)

*Descripción pendiente: (Explicar sincronización inicial S_SYNC con T_GAP, S_READY, S_SHIFT, vigilancia de TIMEOUT y validación).*

---

## 7. Subflujos de Transmisión, Recepción y Validación
<!-- Responsable: Cristian Rojas -->
![Flujos TX RX y Validación](./08_flujo_tx_rx_validacion.png)

*Descripción pendiente: (Explicar el manejo de overrun/rx_pending en recepción y la verificación de cabecera 0xAA y comandos válidos).*

---

## 8. Evolución del Diseño (Versiones Anteriores)
<!-- Responsable: Isaías Gallardo -->

### 8.1 Primera versión (Tramas de 8 bits)
![Evolución V1 8 bits](./09_evolucion_v1_8bits.png)

*Descripción pendiente: (Explicar por qué se migró de tramas de 8 bits a una trama unificada de 32 bits).*

### 8.2 Versión intermedia (4 tramas consecutivas de 8 bits)
![Evolución 4 tramas](./10_evolucion_4tramas.png)

*Descripción pendiente: (Explicar cómo se agruparon 4 bytes antes de consolidar el registro continuo de 32 bits).*
