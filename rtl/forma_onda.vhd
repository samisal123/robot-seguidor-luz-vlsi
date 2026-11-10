-- ============================================================
-- forma_onda.vhd
-- Convierte la fase del DDS (24 bits) en una muestra con signo
-- de 8 bits (-127 a 127), segun la forma elegida:
--   cuadrada   : +127 en la primera mitad del periodo, -127 en la
--                segunda (bit mas alto de la fase).
--   triangular : sube de -127 a 127 en la primera mitad y baja en
--                la segunda (bits 22 a 15 de la fase).
--   sierra     : rampa de -127 a 127 (bits 23 a 16).
--   seno       : tabla de 256 puntos de synth_pkg (bits 23 a 16),
--                guardada en un bloque M4K.
-- La forma se cambia en operacion.
-- Tuberia de 2 etapas: en la primera se lee la ROM del seno y se
-- registran la fase (bits 23 a 15) y la forma; en la segunda se
-- elige la muestra. La salida llega 2 ciclos despues de la fase.
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.synth_pkg.all;

entity forma_onda is
    port (
        clk     : in  std_logic;
        forma   : in  std_logic_vector(1 downto 0);
        fase    : in  std_logic_vector(23 downto 0);
        muestra : out std_logic_vector(7 downto 0)
    );
end entity forma_onda;

architecture rtl of forma_onda is
    type t_rom_seno is array (0 to 255) of std_logic_vector(7 downto 0);

    -- Copia la tabla de synth_pkg al formato de la ROM
    function llenar_rom_seno return t_rom_seno is
        variable tabla : t_rom_seno;
    begin
        for indice in 0 to 255 loop
            tabla(indice) := std_logic_vector(to_signed(leer_seno(indice), 8));
        end loop;
        return tabla;
    end function;

    -- ROM del seno en un bloque de memoria (plantilla de ROM de Quartus)
    signal rom_seno : t_rom_seno := llenar_rom_seno;
    attribute romstyle : string;
    attribute romstyle of rom_seno : signal is "M4K";

    -- etapa 1: lo que se lee y registra en el primer ciclo
    signal seno_reg  : std_logic_vector(7 downto 0) := (others => '0');
    signal fase_reg  : std_logic_vector(8 downto 0) := (others => '0');   -- fase(23 downto 15)
    signal forma_reg : std_logic_vector(1 downto 0) := W_CUADRADA;
    -- etapa 2: muestra calculada y su registro de salida
    signal muestra_siguiente : signed(7 downto 0);
    signal muestra_reg       : signed(7 downto 0) := (others => '0');

    -- Recorta un valor a -127..127; la triangular y la sierra
    -- producen -128 en un punto y asi quedan simetricas
    function limitar (valor : integer) return signed is
    begin
        if valor < -127 then
            return to_signed(-127, 8);
        elsif valor > 127 then
            return to_signed(127, 8);
        else
            return to_signed(valor, 8);
        end if;
    end function;
begin

    -- etapa 1: ROM del seno y registros de la fase y la forma
    leer_rom_seno : process (clk)
    begin
        if rising_edge(clk) then
            seno_reg  <= rom_seno(to_integer(unsigned(fase(23 downto 16))));
            fase_reg  <= fase(23 downto 15);
            forma_reg <= forma;
        end if;
    end process;

    -- etapa 2: muestra de la forma elegida (combinacional)
    elegir_muestra : process (forma_reg, fase_reg, seno_reg)
        variable rampa : integer range 0 to 255;   -- fase dentro de la media onda
    begin
        case forma_reg is
            when W_CUADRADA =>
                -- el bit alto de la fase dice en que mitad del periodo va
                if fase_reg(8) = '0' then
                    muestra_siguiente <= to_signed(127, 8);
                else
                    muestra_siguiente <= to_signed(-127, 8);
                end if;
            when W_TRIANGULAR =>
                -- la misma rampa sube en la primera mitad y baja en la segunda
                rampa := to_integer(unsigned(fase_reg(7 downto 0)));
                if fase_reg(8) = '0' then
                    muestra_siguiente <= limitar(rampa - 128);
                else
                    muestra_siguiente <= limitar(127 - rampa);
                end if;
            when W_SIERRA =>
                -- los 8 bits altos de la fase, centrados en 0
                muestra_siguiente <= limitar(to_integer(unsigned(fase_reg(8 downto 1))) - 128);
            when others =>
                -- seno: ya viene de la ROM
                muestra_siguiente <= signed(seno_reg);
        end case;
    end process;

    -- salida registrada
    registrar_salida : process (clk)
    begin
        if rising_edge(clk) then
            muestra_reg <= muestra_siguiente;
        end if;
    end process;

    muestra <= std_logic_vector(muestra_reg);

end architecture rtl;
