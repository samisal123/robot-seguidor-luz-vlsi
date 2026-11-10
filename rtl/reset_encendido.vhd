-- ============================================================
-- reset_encendido.vhd
-- Reset del sistema: rst = '1' desde que se configura la FPGA
-- hasta 16 ciclos despues de que el PLL se engancha (listo = '1').
-- El boton RESET de la tarjeta (boton_n, activo en bajo) repite
-- lo mismo: rst sube mientras esta presionado y baja 16 ciclos
-- despues de soltarlo. Las dos entradas son asincronas y pasan
-- por un sincronizador de 2 flip-flops. Los registros de la
-- Cyclone II arrancan con su valor inicial; este reset garantiza
-- que todos los modulos empiecen juntos y con el reloj estable.
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity reset_encendido is
    port (
        clk     : in  std_logic;
        listo   : in  std_logic;   -- PLL enganchado
        boton_n : in  std_logic;   -- boton RESET, '0' = presionado
        rst     : out std_logic
    );
end entity reset_encendido;

architecture rtl of reset_encendido is
    signal entradas      : std_logic_vector(1 downto 0);
    signal entradas_sinc : std_logic_vector(1 downto 0);
    signal contador      : unsigned(3 downto 0) := (others => '0');
    signal reset_reg     : std_logic := '1';
begin

    -- Las dos condiciones para salir del reset, sincronizadas.
    -- INIT = '0' hace que el sistema arranque en reset.
    entradas <= boton_n & listo;

    u_sync : entity work.sync_2ff
        generic map (WIDTH => 2, INIT => '0')
        port map (clk => clk, d => entradas, q => entradas_sinc);

    -- Mientras falte alguna condicion el contador se queda en 0 y rst
    -- en '1'. Cuando las dos se cumplen, rst baja tras 16 ciclos.
    generar_reset : process (clk)
    begin
        if rising_edge(clk) then
            if entradas_sinc /= "11" then
                contador  <= (others => '0');
                reset_reg <= '1';
            elsif contador /= 15 then
                contador  <= contador + 1;
                reset_reg <= '1';
            else
                reset_reg <= '0';
            end if;
        end if;
    end process;

    rst <= reset_reg;

end architecture rtl;
