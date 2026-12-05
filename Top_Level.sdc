# Reloj principal de la tarjeta: 50 MHz
create_clock -name CLK_50MHz -period 20.000 [get_ports {CLK_50MHz}]

# Reloj de 1 kHz que sale del divisor y mueve el display multiplexado
create_generated_clock -name clk_1kHz -source [get_ports {CLK_50MHz}] -divide_by 50000 [get_registers {Divisor_Reloj:Inst_Relojes|estado_1KHz}]

derive_clock_uncertainty

# Entradas y salidas lentas (botones, LEDs, MOSFETs, display, 1-Wire): sin requisito de tiempo
set_false_path -from [get_ports {BTN_SUBIR BTN_BAJAR DQ}]
set_false_path -to [get_ports {LED_* PWM_* segmentos[*] digitos[*] DQ}]
