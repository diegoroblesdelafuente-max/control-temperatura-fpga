library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity Maquina_Estados_Moore is
    Port (
        clk            : in  STD_LOGIC;
        temp_actual    : in  INTEGER range 0 to 99;
        setpoint       : in  INTEGER range 0 to 99;
        led_calentar   : out STD_LOGIC;
        led_enfriar    : out STD_LOGIC;
        hab_calentar   : out STD_LOGIC; 
        hab_peltier    : out STD_LOGIC; 
        hab_ventilador : out STD_LOGIC  
    );
end Maquina_Estados_Moore;

architecture Behavioral of Maquina_Estados_Moore is
    type tipo_estado is (REPOSO, CALENTANDO, ENFRIANDO);
    signal estado_actual, estado_siguiente : tipo_estado := REPOSO;
begin
    -- Memoria síncrona
    process(clk)
    begin
        if rising_edge(clk) then
            estado_actual <= estado_siguiente;
        end if;
    end process;

    -- Lógica de transición (Histéresis ±5°C)
    process(estado_actual, temp_actual, setpoint)
    begin
        estado_siguiente <= estado_actual;
        case estado_actual is
            when REPOSO =>
                if setpoint > temp_actual then
                    if (setpoint - temp_actual) >= 5 then
                        estado_siguiente <= CALENTANDO;
                    end if;
                elsif temp_actual > setpoint then
                    if (temp_actual - setpoint) >= 5 then
                        estado_siguiente <= ENFRIANDO;
                    end if;
                end if;

            when CALENTANDO =>
                if temp_actual >= setpoint then
                    estado_siguiente <= REPOSO;
                end if;

            when ENFRIANDO =>
                if temp_actual <= setpoint then
                    estado_siguiente <= REPOSO;
                end if;
        end case;
    end process;

    -- Salidas seguras con los 3 actuadores
    process(estado_actual)
    begin
        -- Interbloqueo por defecto
        led_calentar   <= '0';
        led_enfriar    <= '0';
        hab_calentar   <= '0';
        hab_peltier    <= '0';
        hab_ventilador <= '0';

        case estado_actual is
            when REPOSO => null; 
            
            when CALENTANDO =>
                led_calentar <= '1';
                hab_calentar <= '1';
                
            when ENFRIANDO =>
                led_enfriar    <= '1';
                hab_peltier    <= '1';
                hab_ventilador <= '1'; -- El ventilador enfría el disipador de la Peltier
        end case;
    end process;
end Behavioral;