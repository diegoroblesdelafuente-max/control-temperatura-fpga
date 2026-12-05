library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

-- ============================================================================
-- Antirrebote + detector de flanco para un boton ACTIVO EN BAJO.
--  1) Sincroniza la entrada con 2 flip-flops (evita metaestabilidad).
--  2) Solo acepta un cambio si la entrada se mantiene estable CICLOS ciclos
--     seguidos (20 ms a 50 MHz por defecto). Los rebotes reinician la cuenta.
--  3) Genera UN pulso de 1 ciclo de reloj en el momento en que el boton
--     queda presionado. Mantenerlo apretado no genera mas pulsos.
-- ============================================================================
entity Antirrebote is
    Generic (
        CICLOS : integer := 1000000   -- 20 ms con reloj de 50 MHz
    );
    Port (
        clk     : in  STD_LOGIC;
        boton_n : in  STD_LOGIC;      -- '0' = presionado
        pulso   : out STD_LOGIC       -- '1' durante 1 ciclo por cada pulsacion
    );
end Antirrebote;

architecture Behavioral of Antirrebote is
    signal sinc1, sinc2  : std_logic := '1';
    signal estable       : std_logic := '1';
    signal estable_ant   : std_logic := '1';
    signal contador      : integer range 0 to CICLOS := 0;
    signal s_pulso       : std_logic := '0';
begin
    process(clk)
    begin
        if rising_edge(clk) then
            -- 1. Sincronizador
            sinc1 <= boton_n;
            sinc2 <= sinc1;

            -- 2. Filtro de rebote
            if sinc2 = estable then
                contador <= 0;
            elsif contador = CICLOS then
                estable  <= sinc2;
                contador <= 0;
            else
                contador <= contador + 1;
            end if;

            -- 3. Detector de flanco de bajada (soltado -> presionado)
            estable_ant <= estable;
            if estable_ant = '1' and estable = '0' then
                s_pulso <= '1';
            else
                s_pulso <= '0';
            end if;
        end if;
    end process;

    pulso <= s_pulso;
end Behavioral;
