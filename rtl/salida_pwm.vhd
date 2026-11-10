-- ============================================================
-- salida_pwm.vhd
-- DAC de 1 bit: PWM de 8 bits a 25 MHz / 256 = 97.7 kHz.
-- El filtro RC de la tarjeta de audio quita la portadora y deja la
-- senal de audio (Fs = 48.8 kHz, 2 periodos de PWM por muestra).
--   duty = muestra + 128   (muestra con signo -128..127 -> 0..255)
--   pwm = '1' los primeros duty ciclos de cada periodo de 256
-- El duty nuevo se toma solo al final de cada periodo (contador
-- = 255), para que ningun periodo quede con un ancho intermedio.
-- La salida sale de un registro (sin glitches). Despues del
-- reset el duty es 128 (silencio).
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity salida_pwm is
    port (
        clk     : in  std_logic;
        rst     : in  std_logic;   -- sincrono, activo en alto
        muestra : in  std_logic_vector(7 downto 0);   -- con signo
        pwm     : out std_logic
    );
end entity salida_pwm;

architecture rtl of salida_pwm is
    signal contador    : unsigned(7 downto 0) := (others => '0');
    signal duty_actual : unsigned(7 downto 0) := to_unsigned(128, 8);
    signal pwm_reg     : std_logic := '0';
begin

    -- El contador recorre 0..255 sin parar. La salida esta en '1'
    -- mientras el contador va por debajo del duty, y el duty solo se
    -- actualiza en el ultimo ciclo del periodo.
    generar_pwm : process (clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                contador    <= (others => '0');
                duty_actual <= to_unsigned(128, 8);
                pwm_reg     <= '0';
            else
                contador <= contador + 1;   -- de 255 regresa a 0
                if contador = 255 then
                    duty_actual <= unsigned(muestra) + 128;
                end if;
                if contador < duty_actual then
                    pwm_reg <= '1';
                else
                    pwm_reg <= '0';
                end if;
            end if;
        end if;
    end process;

    pwm <= pwm_reg;

end architecture rtl;
