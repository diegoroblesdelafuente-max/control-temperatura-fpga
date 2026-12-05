# Control bidireccional de temperatura en FPGA

Sistema en VHDL que mantiene una temperatura objetivo calentando o enfriando según haga falta. Proyecto semestral de Diseño de Sistemas Digitales (UPIIT, IPN), hecho en equipo de 6 personas.

## Qué hace

- Lee la temperatura de un sensor **DS18B20** con un driver propio del protocolo **1-Wire**.
- Compara contra un *setpoint* que se ajusta con dos botones (con antirrebote).
- Controla un calentador cerámico de 40 W y una celda Peltier con ventilador mediante **PWM**.
- Muestra temperatura actual y setpoint en un display de 7 segmentos de 4 dígitos multiplexado.

La primera versión usaba una máquina de estados de Moore; después se cambió a un control **PID bidireccional** (`Control_PID.vhd`).

## Módulos

| Archivo | Función |
| --- | --- |
| `Top_Level.vhd` | Interconexión de todos los módulos |
| `Divisor_Reloj.vhd` | Relojes de 1 MHz, 1 kHz y 2 Hz a partir de 50 MHz |
| `Driver_DS18B20.vhd` | Lectura del sensor por 1-Wire |
| `Control_PID.vhd` | Control PID para calentar y enfriar |
| `Maquina_Estados_Moore.vhd` | Versión anterior del control |
| `Control_PWM.vhd` | Generación de PWM |
| `Display_Multiplexado.vhd` | Display de 7 segmentos |
| `Antirrebote.vhd` | Antirrebote de botones |

## Hardware

FPGA Cyclone II EP2C5T144 (reloj de 50 MHz), DS18B20, calentador cerámico 40 W, Peltier en cascada con dos IRLZ44N, ventilador y display de 7 segmentos.

## Cómo abrirlo

Abrir `Top_Level.qpf` en Quartus II 13.0; la asignación de pines está en `Top_Level.qsf`.

## Mi parte

Driver del protocolo 1-Wire, máquina de estados y PWM, además de la presentación del proyecto.
