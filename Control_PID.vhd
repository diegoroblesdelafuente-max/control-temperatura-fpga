library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- ============================================================================
-- Control_PID: controlador PID bidireccional con aritmetica entera
--
--   u = (KP*e + KI*suma_e - KD*dTemp) / ESCALA  +  KFF*(setpoint - Tamb) / ESCALA
--       \________________ PID _______________/     \____ modelo termico ____/
--
--   u en %, de -100 a 100
--   u > 0 -> calentar   |   u < 0 -> enfriar (Peltier) y ventilar
--
--   La temperatura se maneja en dieciseisavos de grado (entera*16 + fraccion),
--   asi el control ve cambios de 0.0625 °C. Las ganancias siguen en % por °C.
--
--   Prealimentacion (modelo termico): del balance de energia, para sostener
--   una temperatura T hace falta P = (T - Tamb) / R. KFF_CALOR y KFF_FRIO son
--   ese 1/R expresado en % de PWM por °C. En 0 queda apagada.
--
--   Anti-windup: integral acotada + integracion condicional (no integra
--   cuando la salida ya esta saturada en la misma direccion del error).
--   Derivada sobre la medicion (evita el salto al cambiar el setpoint).
--   Candado de direccion: con 1 °C o mas de error la integral contraria se
--   borra y nunca se enfria estando frio ni se calienta estando caliente.
--
--   Zona de reposo (histeresis):
--     * Cuando la temperatura llega al setpoint (a TOLERANCIA_LLEGADA o menos)
--       todo se apaga y el control queda en REPOSO.
--     * En REPOSO no hace nada mientras la temperatura este dentro de
--       setpoint +/- BANDA_REPOSO.
--     * Vuelve a controlar si la temperatura sale de esa banda o si se
--       mueve el setpoint.
--
--   Proteccion termica (como en las impresoras 3D):
--     * Si el calentador trabaja a DUTY_VIGILAR % o mas durante
--       VENTANA_PROTECCION muestras y la temperatura no sube al menos
--       SUBIDA_MINIMA, se declara FALLA (sensor despegado, calentador al
--       aire, sensor que dejo de contestar...).
--     * Si la temperatura llega a TEMP_LIMITE, tambien es FALLA.
--     * En FALLA se apaga todo y los dos LEDs parpadean. Se queda asi hasta
--       apagar y prender la FPGA (o volver a programarla).
--
--   MODO_PRUEBA (prueba de escalon para sacar las constantes):
--     0 = control PID normal
--     1 = calentador fijo a DUTY_PRUEBA %  (se corta al llegar a TEMP_MAXIMA)
--     2 = Peltier fija a DUTY_PRUEBA %     (se corta al bajar a TEMP_MINIMA)
--
--   Salidas PWM ESTANDAR: '1' = encendido. La inversion fisica se hace en
--   Top_Level.
-- ============================================================================
entity Control_PID is
    Generic (
        KP            : integer := 480;  -- Proporcional (480/16 = 30 % por cada °C)
        KI            : integer := 4;    -- Integral (por muestra de 0.5 s)
        KD            : integer := 80;   -- Derivativo (sobre el cambio de temperatura)
        ESCALA        : integer := 16;   -- Divisor comun de las ganancias
        DUTY_MIN      : integer := 5;    -- Debajo de este % la salida se apaga
        KFF_CALOR     : integer := 0;    -- Prealimentacion al calentar (% por °C) x ESCALA
        KFF_FRIO      : integer := 0;    -- Prealimentacion al enfriar  (% por °C) x ESCALA
        TEMP_AMBIENTE : integer := 25;   -- °C
        MODO_PRUEBA   : integer := 0;    -- 0 = PID, 1 = escalon calentador, 2 = escalon Peltier
        DUTY_PRUEBA   : integer := 50;   -- % fijo durante la prueba de escalon
        TEMP_MAXIMA   : integer := 70;   -- Corte de seguridad de la prueba al calentar
        TEMP_MINIMA   : integer := 5;    -- Corte de seguridad de la prueba al enfriar
        BANDA_REPOSO  : integer := 5;    -- °C: en reposo no actua dentro de setpoint +/- esto
        TOLERANCIA_LLEGADA : integer := 8; -- Dieciseisavos de °C: 8 = 0.5 °C para dar por llegado
        PROTECCION         : boolean := true;
        VENTANA_PROTECCION : integer := 120; -- Muestras de 0.5 s: 120 = 60 s
        SUBIDA_MINIMA      : integer := 16;  -- Dieciseisavos de °C: 16 = 1 °C en la ventana
        DUTY_VIGILAR       : integer := 50;  -- Solo vigila cuando calienta a este % o mas
        TEMP_LIMITE        : integer := 80   -- °C: arriba de esto es falla siempre
    );
    Port (
        clk            : in  STD_LOGIC;               -- 50 MHz
        tick_muestreo  : in  STD_LOGIC;               -- Pulso de 1 ciclo cada 0.5 s
        tick_pwm       : in  STD_LOGIC;               -- Pulso de 1 ciclo cada 1 ms
        temp_actual    : in  INTEGER range 0 to 99;   -- Parte entera (°C)
        temp_fraccion  : in  INTEGER range 0 to 15 := 0;  -- Dieciseisavos de °C
        setpoint       : in  INTEGER range 0 to 99;
        pwm_calentar   : out STD_LOGIC;               -- 1 = encendido
        pwm_peltier    : out STD_LOGIC;               -- 1 = encendido
        pwm_ventilador : out STD_LOGIC;               -- 1 = encendido
        led_calentar   : out STD_LOGIC;
        led_enfriar    : out STD_LOGIC;
        duty_calor     : out INTEGER range 0 to 100;
        duty_frio      : out INTEGER range 0 to 100
    );
end Control_PID;

architecture Behavioral of Control_PID is

    component Control_PWM is
        Port (
            clk         : in  STD_LOGIC;
            tick        : in  STD_LOGIC;
            Duty_Cycle  : in  INTEGER range 0 to 100;
            Habilitador : in  STD_LOGIC;
            PWM_Out     : out STD_LOGIC
        );
    end component;

    constant FRAC : integer := 16;   -- Pasos por grado (resolucion del DS18B20)

    -- Limite de la integral: lo que hace falta para dar 100 % ella sola
    function limite_integral return integer is
    begin
        if KI = 0 then
            return 1;
        else
            return (100 * ESCALA * FRAC) / KI;
        end if;
    end function;

    constant INTEG_MAX : integer := limite_integral;

    -- El calculo se reparte en 4 ciclos de reloj para no hacer todo en uno
    signal etapa     : integer range 0 to 3 := 0;

    signal e_reg     : integer range -1600 to 1600 := 0;   -- Error (1/16 °C)
    signal d_reg     : integer range -1600 to 1600 := 0;   -- Cambio de temperatura (1/16 °C)
    signal dif_amb   : integer range -99 to 99 := 0;       -- setpoint - ambiente (°C)
    signal suma_reg  : integer := 0;                       -- KP*e + KI*integral - KD*d
    signal ff_reg    : integer := 0;                       -- KFF*(setpoint - Tamb)
    signal u_reg     : integer range -100 to 100 := 0;     -- Salida saturada (%)

    signal integral  : integer range -INTEG_MAX to INTEG_MAX := 0;
    signal temp_prev : integer range 0 to 1599 := 25 * FRAC;
    signal primera   : std_logic := '1';
    signal corte     : std_logic := '0';   -- Corte de seguridad de la prueba

    -- Zona de reposo
    signal reposo    : std_logic := '0';   -- '1' = ya llego, todo apagado
    signal sp_prev   : integer range 0 to 99 := 0;
    signal sp_cambio : std_logic := '0';   -- '1' = se movio el setpoint en esta muestra

    -- Proteccion termica
    signal falla     : std_logic := '0';   -- '1' = falla, todo apagado hasta reiniciar
    signal parpadeo  : std_logic := '0';   -- Para hacer parpadear los LEDs en falla
    signal cont_vig  : integer range 0 to VENTANA_PROTECCION := 0;
    signal temp_ref  : integer range 0 to 1599 := 0;   -- Temperatura al empezar la ventana (1/16 °C)

    signal s_duty_calor : integer range 0 to 100 := 0;
    signal s_duty_frio  : integer range 0 to 100 := 0;
    signal hab_calor    : std_logic := '0';
    signal hab_frio     : std_logic := '0';
    signal hab_vent     : std_logic := '0';
    signal s_pwm_peltier: std_logic;

begin

    -- ------------------------------------------------------------------
    -- Calculo del PID (una vez por muestra)
    -- ------------------------------------------------------------------
    process(clk)
        variable t16      : integer range 0 to 1599;
        variable u        : integer;
        variable integ_n  : integer range -INTEG_MAX - 1600 to INTEG_MAX + 1600;
        variable vc, vf   : integer range 0 to 100;   -- Ciclos de trabajo decididos
        variable hc, hf, hv : std_logic;              -- Habilitadores decididos
        variable v_falla  : std_logic;
    begin
        if rising_edge(clk) then
            case etapa is

                -- Etapa 0: error y cambio de temperatura
                when 0 =>
                    if tick_muestreo = '1' then
                        t16 := temp_actual * FRAC + temp_fraccion;

                        e_reg <= setpoint * FRAC - t16;

                        if primera = '1' then
                            d_reg   <= 0;
                            primera <= '0';
                        else
                            d_reg <= t16 - temp_prev;
                        end if;
                        temp_prev <= t16;

                        dif_amb <= setpoint - TEMP_AMBIENTE;

                        -- ¿Se movio el setpoint desde la muestra anterior?
                        if setpoint /= sp_prev then
                            sp_cambio <= '1';
                        else
                            sp_cambio <= '0';
                        end if;
                        sp_prev <= setpoint;

                        etapa   <= 1;
                    end if;

                -- Etapa 1: cada termino por su ganancia y decision de reposo
                when 1 =>
                    if reposo = '1' then
                        -- Sale del reposo si se sale de la banda o se mueve el setpoint
                        if sp_cambio = '1' or e_reg > BANDA_REPOSO * FRAC
                                           or e_reg < -BANDA_REPOSO * FRAC then
                            reposo <= '0';
                        end if;
                    else
                        -- Entra al reposo al llegar al setpoint
                        if e_reg <= TOLERANCIA_LLEGADA and e_reg >= -TOLERANCIA_LLEGADA then
                            reposo <= '1';
                        end if;
                    end if;

                    suma_reg <= KP * e_reg + KI * integral - KD * d_reg;

                    if dif_amb >= 0 then
                        ff_reg <= KFF_CALOR * dif_amb;
                    else
                        ff_reg <= KFF_FRIO * dif_amb;
                    end if;

                    etapa <= 2;

                -- Etapa 2: quitar escalas, saturar y actualizar la integral
                when 2 =>
                    u := suma_reg / (ESCALA * FRAC) + ff_reg / ESCALA;

                    if u > 100 then
                        u_reg <= 100;
                    elsif u < -100 then
                        u_reg <= -100;
                    else
                        u_reg <= u;
                    end if;

                    -- Si la temperatura ya esta 1 °C o mas del otro lado del setpoint
                    -- y la integral sigue empujando al lado contrario, se borra.
                    -- (Sin esto, despues de enfriar un rato seguia enfriando aunque
                    -- ya hiciera falta calentar, y al reves.)
                    if reposo = '1' then
                        -- En reposo la integral no acumula (arranca limpia al salir)
                        integral <= 0;

                    elsif (e_reg >= FRAC and integral < 0) or (e_reg <= -FRAC and integral > 0) then
                        integral <= 0;

                    -- Anti-windup: integracion condicional + recorte
                    elsif not ((u >= 100 and e_reg > 0) or (u <= -100 and e_reg < 0)) then
                        integ_n := integral + e_reg;
                        if integ_n > INTEG_MAX then
                            integral <= INTEG_MAX;
                        elsif integ_n < -INTEG_MAX then
                            integral <= -INTEG_MAX;
                        else
                            integral <= integ_n;
                        end if;
                    end if;

                    etapa <= 3;

                -- Etapa 3: repartir la salida (nunca calor y frio a la vez)
                when 3 =>
                    vc := 0;   vf := 0;
                    hc := '0'; hf := '0'; hv := '0';

                    if MODO_PRUEBA = 1 then
                        -- Prueba de escalon: calentador fijo, sin control
                        if temp_actual >= TEMP_MAXIMA then
                            corte <= '1';
                        elsif corte = '0' then
                            vc := DUTY_PRUEBA;
                            hc := '1';
                        end if;

                    elsif MODO_PRUEBA = 2 then
                        -- Prueba de escalon: Peltier fija, sin control.
                        -- El ventilador sigue aunque haya corte, para sacar
                        -- el calor del lado caliente.
                        hv := '1';
                        if temp_actual <= TEMP_MINIMA then
                            corte <= '1';
                        elsif corte = '0' then
                            vf := DUTY_PRUEBA;
                            hf := '1';
                        end if;

                    elsif reposo = '1' then
                        -- Zona de reposo: todo apagado
                        null;

                    else
                        -- Control PID normal
                        -- Candado: no se calienta si la temperatura esta 1 °C o mas
                        -- arriba del setpoint, ni se enfria si esta 1 °C o mas abajo.
                        if u_reg >= DUTY_MIN and e_reg > -FRAC then
                            vc := u_reg;
                            hc := '1';
                        elsif u_reg <= -DUTY_MIN and e_reg < FRAC then
                            vf := -u_reg;
                            hf := '1';
                            hv := '1';
                        end if;
                    end if;

                    -- Proteccion termica
                    v_falla := falla;
                    if PROTECCION then
                        -- Limite absoluto
                        if temp_actual >= TEMP_LIMITE then
                            v_falla := '1';
                        end if;

                        -- Calentando fuerte: la temperatura tiene que ir subiendo
                        if hc = '1' and vc >= DUTY_VIGILAR then
                            if temp_prev >= temp_ref + SUBIDA_MINIMA then
                                -- Si subio: nueva referencia y la ventana empieza otra vez
                                temp_ref <= temp_prev;
                                cont_vig <= 0;
                            elsif cont_vig = VENTANA_PROTECCION then
                                -- Paso toda la ventana sin subir lo minimo
                                v_falla := '1';
                            else
                                cont_vig <= cont_vig + 1;
                            end if;
                        else
                            -- No esta calentando fuerte: se reinicia la vigilancia
                            temp_ref <= temp_prev;
                            cont_vig <= 0;
                        end if;
                    end if;

                    falla <= v_falla;

                    if v_falla = '1' then
                        -- FALLA: todo apagado y LEDs parpadeando
                        vc := 0;   vf := 0;
                        hc := '0'; hf := '0'; hv := '0';
                        parpadeo <= not parpadeo;
                    end if;

                    s_duty_calor <= vc;
                    s_duty_frio  <= vf;
                    hab_calor    <= hc;
                    hab_frio     <= hf;
                    hab_vent     <= hv;

                    etapa <= 0;

            end case;
        end if;
    end process;

    -- ------------------------------------------------------------------
    -- Generadores PWM (100 pasos de 1 ms -> periodo de 100 ms)
    -- ------------------------------------------------------------------
    Inst_PWM_Calor: Control_PWM port map (
        clk         => clk,
        tick        => tick_pwm,
        Duty_Cycle  => s_duty_calor,
        Habilitador => hab_calor,
        PWM_Out     => pwm_calentar
    );

    Inst_PWM_Peltier: Control_PWM port map (
        clk         => clk,
        tick        => tick_pwm,
        Duty_Cycle  => s_duty_frio,
        Habilitador => hab_frio,
        PWM_Out     => s_pwm_peltier
    );

    pwm_peltier    <= s_pwm_peltier;
    pwm_ventilador <= hab_vent;          -- Ventilador al 100 % mientras se enfria

    -- En falla los dos LEDs parpadean juntos (cada 0.5 s)
    led_calentar <= parpadeo when falla = '1' else hab_calor;
    led_enfriar  <= parpadeo when falla = '1' else hab_frio;
    duty_calor   <= s_duty_calor;
    duty_frio    <= s_duty_frio;

end Behavioral;
