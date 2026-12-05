library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- PWM de 100 pasos. Corre con el reloj de 50 MHz y avanza con un pulso
-- de habilitacion (tick de 1 ms) -> periodo de 100 ms.
-- Salida ESTANDAR: '1' = encendido.
entity Control_PWM is
    Port (
        clk         : in  STD_LOGIC;               -- 50 MHz
        tick        : in  STD_LOGIC;               -- Pulso de 1 ciclo cada 1 ms
        Duty_Cycle  : in  INTEGER range 0 to 100;  -- 0 % a 100 %
        Habilitador : in  STD_LOGIC;               -- 1 = permite encender
        PWM_Out     : out STD_LOGIC
    );
end Control_PWM;

architecture Behavioral of Control_PWM is
    signal contador : integer range 0 to 99 := 0;
    signal salida   : std_logic := '0';
begin
    process(clk)
    begin
        if rising_edge(clk) then
            if tick = '1' then
                if contador = 99 then
                    contador <= 0;
                else
                    contador <= contador + 1;
                end if;
            end if;

            if Habilitador = '1' and contador < Duty_Cycle then
                salida <= '1';
            else
                salida <= '0';
            end if;
        end if;
    end process;

    PWM_Out <= salida;
end Behavioral;
