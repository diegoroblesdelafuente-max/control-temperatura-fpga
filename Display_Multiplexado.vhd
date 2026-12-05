library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity Display_Multiplexado is
    Port (
        clk_1kHz    : in  STD_LOGIC;                      -- Reloj de barrido ya dividido
        temp_actual : in  INTEGER range 0 to 99;          -- Temperatura del sensor
        setpoint    : in  INTEGER range 0 to 99;          -- Temperatura objetivo
        digitos     : out STD_LOGIC_VECTOR(3 downto 0);   -- Pines de selección (0 enciende)
        segmentos   : out STD_LOGIC_VECTOR(6 downto 0)    -- Pines A-G (1 enciende el palito)
    );
end Display_Multiplexado;

architecture Behavioral of Display_Multiplexado is
    signal selector : integer range 0 to 3 := 0;
    signal digito_actual : integer range 0 to 9;
begin

    -- PROCESO 1: El "Policía de Tránsito" (Avanza el turno cada milisegundo)
    process(clk_1kHz)
    begin
        if rising_edge(clk_1kHz) then
            if selector = 3 then
                selector <= 0;
            else
                selector <= selector + 1;
            end if;
        end if;
    end process;

    -- PROCESO 2: Matemática y Activación del Cátodo (La mano izquierda)
    process(selector, temp_actual, setpoint)
    begin
        case selector is
            when 0 =>
                digito_actual <= setpoint mod 10;        -- Extrae Unidades SetPoint
                digitos <= "1110";                       -- Enciende solo el dígito 1 (derecha)
            when 1 =>
                digito_actual <= setpoint / 10;          -- Extrae Decenas SetPoint
                digitos <= "1101";                       -- Enciende solo el dígito 2
            when 2 =>
                digito_actual <= temp_actual mod 10;     -- Extrae Unidades Temperatura
                digitos <= "1011";                       -- Enciende solo el dígito 3
            when 3 =>
                digito_actual <= temp_actual / 10;       -- Extrae Decenas Temperatura
                digitos <= "0111";                       -- Enciende solo el dígito 4 (izquierda)
        end case;
    end process;

    -- PROCESO 3: Decodificador a 7 Segmentos (La mano derecha)
    process(digito_actual)
    begin
        case digito_actual is
            --                  ABCDEFG
            when 0 => segmentos <= "1111110";
            when 1 => segmentos <= "0110000";
            when 2 => segmentos <= "1101101";
            when 3 => segmentos <= "1111001";
            when 4 => segmentos <= "0110011";
            when 5 => segmentos <= "1011011";
            when 6 => segmentos <= "1011111";
            when 7 => segmentos <= "1110000";
            when 8 => segmentos <= "1111111";
            when 9 => segmentos <= "1111011";
            when others => segmentos <= "0000000";
        end case;
    end process;

end Behavioral;