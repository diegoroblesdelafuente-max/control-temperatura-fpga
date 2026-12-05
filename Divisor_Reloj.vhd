library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity Divisor_Reloj is
    Port (
        CLK_50MHz : in  STD_LOGIC;
        CLK_1MHz  : out STD_LOGIC; -- Onda cuadrada de 1 MHz
        CLK_1KHz  : out STD_LOGIC; -- Onda cuadrada de 1 kHz (display)
        CLK_2Hz   : out STD_LOGIC; -- Onda cuadrada de 2 Hz
        TICK_1KHz : out STD_LOGIC; -- Pulso de 1 ciclo de 50 MHz cada 1 ms (PWM)
        TICK_2Hz  : out STD_LOGIC  -- Pulso de 1 ciclo de 50 MHz cada 0.5 s (PID)
    );
end Divisor_Reloj;

architecture Behavioral of Divisor_Reloj is
    signal contador_1MHz : integer range 0 to 24 := 0;
    signal estado_1MHz   : STD_LOGIC := '0';

    signal contador_1KHz : integer range 0 to 24999 := 0;
    signal estado_1KHz   : STD_LOGIC := '0';
    signal tick_1k       : STD_LOGIC := '0';

    signal contador_2Hz  : integer range 0 to 12499999 := 0;
    signal estado_2Hz    : STD_LOGIC := '0';
    signal tick_2        : STD_LOGIC := '0';
begin
    process(CLK_50MHz)
    begin
        if rising_edge(CLK_50MHz) then
            tick_1k <= '0';
            tick_2  <= '0';

            -- 1 MHz
            if contador_1MHz = 24 then
                estado_1MHz   <= not estado_1MHz;
                contador_1MHz <= 0;
            else
                contador_1MHz <= contador_1MHz + 1;
            end if;

            -- 1 kHz (el tick sale una vez por periodo completo)
            if contador_1KHz = 24999 then
                estado_1KHz   <= not estado_1KHz;
                contador_1KHz <= 0;
                if estado_1KHz = '1' then
                    tick_1k <= '1';
                end if;
            else
                contador_1KHz <= contador_1KHz + 1;
            end if;

            -- 2 Hz (el tick sale una vez por periodo completo)
            if contador_2Hz = 12499999 then
                estado_2Hz   <= not estado_2Hz;
                contador_2Hz <= 0;
                if estado_2Hz = '1' then
                    tick_2 <= '1';
                end if;
            else
                contador_2Hz <= contador_2Hz + 1;
            end if;
        end if;
    end process;

    CLK_1MHz  <= estado_1MHz;
    CLK_1KHz  <= estado_1KHz;
    CLK_2Hz   <= estado_2Hz;
    TICK_1KHz <= tick_1k;
    TICK_2Hz  <= tick_2;
end Behavioral;
