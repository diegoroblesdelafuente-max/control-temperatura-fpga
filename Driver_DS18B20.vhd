library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity Driver_DS18B20 is
    Port (
        clk_50mhz   : in    STD_LOGIC;                      -- Reloj principal de la Cyclone II
        dq          : inout STD_LOGIC;                      -- El único cable de comunicación (1-Wire)
        temp_out    : out   INTEGER range 0 to 99;          -- La temperatura limpia y recortada
        frac_out    : out   INTEGER range 0 to 15           -- Fracción en dieciseisavos de °C (para el PID)
    );
end Driver_DS18B20;

architecture Behavioral of Driver_DS18B20 is

    -- 1. EL CRONÓMETRO DE 1 MICROSEGUNDO (Frena los 50 MHz)
    signal cont_50      : integer range 0 to 49 := 0;
    signal tic_1us      : std_logic := '0';
    signal reloj_us     : integer range 0 to 1000000 := 0;

    -- 2. LOS 8 ESTADOS ORIGINALES DE TUS APUNTES
    type tipo_estado is (
        INICIO,         -- Preparar todo
        RESET_PULSO,    -- Fase 1: El Jefe grita (Jala a 0)
        RESET_ESPERA,   -- Fase 1: Escucha al empleado
        MANDA_SKIP,     -- Fase 2: Envía Skip ROM (0xCC) + Convert T (0x44)
        ESPERA_750MS,   -- Fase 3: La espera pacífica de conversión
        MANDA_SKIP_2,   -- Fase 4: Envía Skip ROM (0xCC) + Read (0xBE)
        LEE_DATOS,      -- Fase 4: Tomar las 16 fotografías
        PROCESAR        -- Fase 5: Cortar los bits con tijera y validar
    );
    signal estado : tipo_estado := INICIO;

    -- 3. VARIABLES PARA LA "FOTOGRAFÍA" Y EL CABLE
    signal dq_control   : std_logic := '0';                 -- 1 = Jala a tierra, 0 = Suelta el cable
    signal bits_leidos  : STD_LOGIC_VECTOR(15 downto 0) := (others => '0');
    signal contador_bit : integer range 0 to 15 := 0;       -- Cuenta de 0 a 15 bits
    signal temp_entera  : integer range 0 to 99 := 25;      -- Arranca en 25°C
    signal temp_frac    : integer range 0 to 15 := 0;       -- Los 4 bits bajos de la lectura

    -- Comandos unidos en 16 bits para no hacer estados extra
    constant CMD_CONVERTIR : STD_LOGIC_VECTOR(15 downto 0) := x"44CC";
    constant CMD_LEER      : STD_LOGIC_VECTOR(15 downto 0) := x"BECC";

begin

    -- REGLA FÍSICA DEL CABLE (Colector abierto)
    dq <= '0' when dq_control = '1' else 'Z';
    temp_out <= temp_entera;
    frac_out <= temp_frac;

    -- PROCESO 1: EL REDUCTOR DE VELOCIDAD (Generador de Tics de 1 us)
    process(clk_50mhz)
    begin
        if rising_edge(clk_50mhz) then
            if cont_50 = 49 then
                cont_50 <= 0;
                tic_1us <= '1';
            else
                cont_50 <= cont_50 + 1;
                tic_1us <= '0';
            end if;
        end if;
    end process;

    -- PROCESO 2: LA CONVERSACIÓN (Máquina de Estados corta)
    process(clk_50mhz)
        variable dato_recortado : integer;
    begin
        if rising_edge(clk_50mhz) then
            if tic_1us = '1' then
                reloj_us <= reloj_us + 1;

                case estado is
                    
                    when INICIO =>
                        if reloj_us = 1000 then
                            reloj_us <= 0;
                            estado <= RESET_PULSO;
                        end if;

                    -- FASE 1: RESET Y PRESENCIA
                    when RESET_PULSO =>
                        dq_control <= '1';
                        if reloj_us = 500 then
                            dq_control <= '0';
                            estado <= RESET_ESPERA;
                        end if;

                    when RESET_ESPERA =>
                        if reloj_us = 1000 then 
                            reloj_us <= 0;
                            contador_bit <= 0;
                            estado <= MANDA_SKIP;
                        end if;

                    -- FASE 2: ENVIAR ORDEN DE MEDIR (0xCC y 0x44)
                    when MANDA_SKIP =>
                        if reloj_us < 3 then
                            dq_control <= '1';
                        elsif reloj_us < 60 then
                            if CMD_CONVERTIR(contador_bit) = '1' then
                                dq_control <= '0';
                            else
                                dq_control <= '1';
                            end if;
                        elsif reloj_us < 70 then
                            dq_control <= '0';
                        else
                            reloj_us <= 0;
                            if contador_bit = 15 then
                                contador_bit <= 0;
                                estado <= ESPERA_750MS;
                            else
                                contador_bit <= contador_bit + 1;
                            end if;
                        end if;

                    -- FASE 3: ESPERA DE 750 MS + SEGUNDO RESET AL FINAL
                    when ESPERA_750MS =>
                        if reloj_us < 749000 then
                            dq_control <= '0';
                        elsif reloj_us < 749500 then
                            dq_control <= '1'; -- Pulso de reset antes de leer
                        elsif reloj_us < 750000 then
                            dq_control <= '0'; -- Espera presencia
                        else
                            reloj_us <= 0;
                            contador_bit <= 0;
                            estado <= MANDA_SKIP_2;
                        end if;

                    -- FASE 4: ENVIAR ORDEN DE LECTURA (0xCC y 0xBE)
                    when MANDA_SKIP_2 =>
                        if reloj_us < 3 then
                            dq_control <= '1';
                        elsif reloj_us < 60 then
                            if CMD_LEER(contador_bit) = '1' then
                                dq_control <= '0';
                            else
                                dq_control <= '1';
                            end if;
                        elsif reloj_us < 70 then
                            dq_control <= '0';
                        else
                            reloj_us <= 0;
                            if contador_bit = 15 then
                                contador_bit <= 0;
                                estado <= LEE_DATOS;
                            else
                                contador_bit <= contador_bit + 1;
                            end if;
                        end if;

                    -- FASE 4 (Muestreo): TOMAR LA FOTOGRAFÍA A LOS 16 BITS
                    when LEE_DATOS =>
                        if reloj_us < 3 then
                            dq_control <= '1';
                        elsif reloj_us < 60 then
                            dq_control <= '0';
                            if reloj_us = 14 then
                                bits_leidos(contador_bit) <= dq; -- Fotografía en el us 14
                            end if;
                        else
                            reloj_us <= 0;
                            if contador_bit = 15 then
                                contador_bit <= 0;
                                estado <= PROCESAR;
                            else
                                contador_bit <= contador_bit + 1;
                            end if;
                        end if;

                    -- FASE 5: CONVERTIR LA LECTURA A GRADOS ENTEROS
                    when PROCESAR =>
                        dato_recortado := to_integer(unsigned(bits_leidos(10 downto 4)));

                        if bits_leidos = x"FFFF" or bits_leidos = x"0550" then
                            -- FFFF = el sensor no contesto; 0550 = 85 °C de encendido.
                            -- Se conserva la ultima lectura buena.
                            null;
                        elsif bits_leidos(15) = '1' then
                            -- Temperatura bajo cero: se muestra 0
                            temp_entera <= 0;
                            temp_frac   <= 0;
                        elsif dato_recortado > 99 then
                            temp_entera <= 99;
                            temp_frac   <= 0;
                        else
                            temp_entera <= dato_recortado;
                            temp_frac   <= to_integer(unsigned(bits_leidos(3 downto 0)));
                        end if;

                        reloj_us <= 0;
                        estado <= INICIO;

                    when others =>
                        estado <= INICIO;

                end case;
            end if;
        end if;
    end process;

end Behavioral;