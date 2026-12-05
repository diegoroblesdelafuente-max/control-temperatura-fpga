library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity Top_Level is
    Port (
        CLK_50MHz      : in    STD_LOGIC;
        BTN_SUBIR      : in    STD_LOGIC;
        BTN_BAJAR      : in    STD_LOGIC;
        DQ             : inout STD_LOGIC;
        LED_Calentando : out   STD_LOGIC;
        LED_Enfriando  : out   STD_LOGIC;
        PWM_Calentar   : out   STD_LOGIC;  -- Polaridad segun INVERTIR_CALENTADOR
        PWM_Peltier    : out   STD_LOGIC;  -- Polaridad segun INVERTIR_PELTIER
        PWM_Ventilador : out   STD_LOGIC;  -- Polaridad segun INVERTIR_VENTILADOR
        segmentos      : out   STD_LOGIC_VECTOR(6 downto 0);
        digitos        : out   STD_LOGIC_VECTOR(3 downto 0)
    );
end Top_Level;

architecture Structural of Top_Level is

    component Divisor_Reloj is
        Port ( CLK_50MHz : in STD_LOGIC;
               CLK_1MHz  : out STD_LOGIC; CLK_1KHz : out STD_LOGIC; CLK_2Hz : out STD_LOGIC;
               TICK_1KHz : out STD_LOGIC; TICK_2Hz : out STD_LOGIC );
    end component;

    component Display_Multiplexado is
        Port ( clk_1kHz : in STD_LOGIC; temp_actual : in INTEGER range 0 to 99; setpoint : in INTEGER range 0 to 99;
               digitos : out STD_LOGIC_VECTOR(3 downto 0); segmentos : out STD_LOGIC_VECTOR(6 downto 0) );
    end component;

    component Driver_DS18B20 is
        Port ( clk_50mhz : in STD_LOGIC; dq : inout STD_LOGIC; temp_out : out INTEGER range 0 to 99;
               frac_out : out INTEGER range 0 to 15 );
    end component;

    component Antirrebote is
        Generic ( CICLOS : integer := 1000000 );
        Port ( clk : in STD_LOGIC; boton_n : in STD_LOGIC; pulso : out STD_LOGIC );
    end component;

    component Control_PID is
        Generic ( KP : integer := 480; KI : integer := 4; KD : integer := 80;
                  ESCALA : integer := 16; DUTY_MIN : integer := 5;
                  KFF_CALOR : integer := 0; KFF_FRIO : integer := 0; TEMP_AMBIENTE : integer := 25;
                  MODO_PRUEBA : integer := 0; DUTY_PRUEBA : integer := 50;
                  TEMP_MAXIMA : integer := 70; TEMP_MINIMA : integer := 5;
                  BANDA_REPOSO : integer := 5; TOLERANCIA_LLEGADA : integer := 8;
                  PROTECCION : boolean := true; VENTANA_PROTECCION : integer := 120;
                  SUBIDA_MINIMA : integer := 16; DUTY_VIGILAR : integer := 50;
                  TEMP_LIMITE : integer := 80 );
        Port ( clk            : in  STD_LOGIC;
               tick_muestreo  : in  STD_LOGIC;
               tick_pwm       : in  STD_LOGIC;
               temp_actual    : in  INTEGER range 0 to 99;
               temp_fraccion  : in  INTEGER range 0 to 15;
               setpoint       : in  INTEGER range 0 to 99;
               pwm_calentar   : out STD_LOGIC;
               pwm_peltier    : out STD_LOGIC;
               pwm_ventilador : out STD_LOGIC;
               led_calentar   : out STD_LOGIC;
               led_enfriar    : out STD_LOGIC;
               duty_calor     : out INTEGER range 0 to 100;
               duty_frio      : out INTEGER range 0 to 100 );
    end component;

    -- POLARIDAD DE LA ETAPA DE POTENCIA (una por salida)
    --   false = el pin en '1' ENCIENDE la carga (MOSFET directo)
    --   true  = el pin en '0' ENCIENDE la carga (etapa en cascada / inversora)
    -- Etapa actual: 2N2222 (base con 1 kOhm) que jala a tierra la compuerta del
    -- IRLZ44N, con pull-up de 10 kOhm a +12 V. Pin en '0' -> 2N2222 apagado ->
    -- compuerta a 12 V -> carga ENCENDIDA. Por eso va invertida.
    constant INVERTIR_CALENTADOR : boolean := true;
    constant INVERTIR_PELTIER    : boolean := true;
    constant INVERTIR_VENTILADOR : boolean := true;

    signal cable_temp_actual : integer range 0 to 99;
    signal cable_temp_frac   : integer range 0 to 15;   -- Dieciseisavos de grado (solo para el PID)
    signal cable_setpoint    : integer range 0 to 99 := 30;
    signal clk_1MHz_interno, clk_1kHz_interno, clk_2Hz_interno : STD_LOGIC;
    signal tick_1kHz, tick_2Hz : STD_LOGIC;

    -- Salidas estandar del PID (1 = encendido)
    signal pid_calentar, pid_peltier, pid_ventilador : STD_LOGIC;
    signal duty_calor_int, duty_frio_int : integer range 0 to 100;

    -- Un pulso de 1 ciclo por cada pulsacion fisica
    signal pulso_subir, pulso_bajar : STD_LOGIC;

begin
    -- 1. Botones: antirrebote de 20 ms + detector de flanco.
    --    Cada pulsacion fisica cambia el setpoint exactamente en 1,
    --    aunque el boton se mantenga presionado.
    Inst_Rebote_Subir: Antirrebote
        generic map ( CICLOS => 1000000 )
        port map ( clk => CLK_50MHz, boton_n => BTN_SUBIR, pulso => pulso_subir );

    Inst_Rebote_Bajar: Antirrebote
        generic map ( CICLOS => 1000000 )
        port map ( clk => CLK_50MHz, boton_n => BTN_BAJAR, pulso => pulso_bajar );

    process(CLK_50MHz)
    begin
        if rising_edge(CLK_50MHz) then
            if pulso_subir = '1' and pulso_bajar = '0' then
                if cable_setpoint < 99 then
                    cable_setpoint <= cable_setpoint + 1;
                end if;
            elsif pulso_bajar = '1' and pulso_subir = '0' then
                if cable_setpoint > 0 then
                    cable_setpoint <= cable_setpoint - 1;
                end if;
            end if;
        end if;
    end process;

    -- 2. Instancias
    Inst_Relojes: Divisor_Reloj port map (
        CLK_50MHz => CLK_50MHz,
        CLK_1MHz  => clk_1MHz_interno,
        CLK_1KHz  => clk_1kHz_interno,
        CLK_2Hz   => clk_2Hz_interno,
        TICK_1KHz => tick_1kHz,
        TICK_2Hz  => tick_2Hz
    );

    Inst_Sensor: Driver_DS18B20 port map (
        clk_50mhz => CLK_50MHz,
        dq        => DQ,
        temp_out  => cable_temp_actual,
        frac_out  => cable_temp_frac
    );

    Inst_PID: Control_PID
        generic map (
            KP => 480, KI => 4, KD => 80, ESCALA => 16, DUTY_MIN => 5,
            -- Prealimentacion con el modelo termico (0 = apagada, sale de la prueba de escalon)
            KFF_CALOR => 0, KFF_FRIO => 0, TEMP_AMBIENTE => 25,
            -- Prueba de escalon: 0 = PID normal, 1 = calentador fijo, 2 = Peltier fija
            MODO_PRUEBA => 0, DUTY_PRUEBA => 50,
            TEMP_MAXIMA => 70, TEMP_MINIMA => 5,
            -- Zona de reposo: al llegar al setpoint (+/- 0.5 °C) se apaga todo y no
            -- actua mientras la temperatura este en setpoint +/- 5 °C
            BANDA_REPOSO => 5, TOLERANCIA_LLEGADA => 8,
            -- Proteccion termica: si calienta a 50 % o mas durante 60 s y no sube
            -- al menos 1 °C, o si pasa de 80 °C, apaga todo y parpadean los LEDs.
            -- Se quita apagando y prendiendo la FPGA (o reprogramandola).
            PROTECCION => true, VENTANA_PROTECCION => 120,
            SUBIDA_MINIMA => 16, DUTY_VIGILAR => 50, TEMP_LIMITE => 80
        )
        port map (
            clk            => CLK_50MHz,
            tick_muestreo  => tick_2Hz,
            tick_pwm       => tick_1kHz,
            temp_actual    => cable_temp_actual,
            temp_fraccion  => cable_temp_frac,
            setpoint       => cable_setpoint,
            pwm_calentar   => pid_calentar,
            pwm_peltier    => pid_peltier,
            pwm_ventilador => pid_ventilador,
            led_calentar   => LED_Calentando,
            led_enfriar    => LED_Enfriando,
            duty_calor     => duty_calor_int,
            duty_frio      => duty_frio_int
        );

    Inst_Display: Display_Multiplexado port map (
        clk_1kHz    => clk_1kHz_interno,
        temp_actual => cable_temp_actual,
        setpoint    => cable_setpoint,
        digitos     => digitos,
        segmentos   => segmentos
    );

    -- 3. Etapa de potencia
    --    El PID entrega '1' = encendido. Aqui se niega la salida que lo
    --    necesite, segun las constantes INVERTIR_* de arriba.
    PWM_Calentar   <= not pid_calentar   when INVERTIR_CALENTADOR else pid_calentar;
    PWM_Peltier    <= not pid_peltier    when INVERTIR_PELTIER    else pid_peltier;
    PWM_Ventilador <= not pid_ventilador when INVERTIR_VENTILADOR else pid_ventilador;

end Structural;
