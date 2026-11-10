-- ============================================================
-- interfaz_teclados.vhd
-- Conexion de los dos teclados 4x4 con los pines del GPIO:
--   - sincroniza las 8 columnas (sync_2ff)
--   - barre las filas y filtra rebotes (teclado_scan)
--   - maneja las filas en colector abierto: la fila activa va a
--     '0' y las demas a alta impedancia, para que dos teclas de
--     la misma columna nunca pongan en corto dos salidas
-- Las columnas necesitan pull-up (el interno de la FPGA,
-- asignado en quartus/sintetizador.qsf).
-- teclas: '1' = presionada; teclado k, fila r, columna c en el
-- bit 16k + 4r + c.
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;

entity interfaz_teclados is
    generic (
        N_DEB : positive := 5
    );
    port (
        clk      : in  std_logic;
        rst      : in  std_logic;   -- sincrono, activo en alto
        tick_1ms : in  std_logic;
        tec1_col : in  std_logic_vector(3 downto 0);
        tec2_col : in  std_logic_vector(3 downto 0);
        tec1_fil : out std_logic_vector(3 downto 0);   -- '0' o 'Z'
        tec2_fil : out std_logic_vector(3 downto 0);   -- '0' o 'Z'
        teclas   : out std_logic_vector(31 downto 0)
    );
end entity interfaz_teclados;

architecture estructural of interfaz_teclados is
    signal columnas_crudas : std_logic_vector(7 downto 0);   -- como llegan de los pines
    signal columnas_sinc   : std_logic_vector(7 downto 0);   -- ya en el dominio del reloj
    signal filas           : std_logic_vector(3 downto 0);   -- '0' = fila activa
begin

    -- Las 8 columnas pasan por el sincronizador antes del barrido.
    -- Arranca en '1' porque en reposo las columnas estan en alto.
    columnas_crudas <= tec2_col & tec1_col;

    u_sync : entity work.sync_2ff
        generic map (WIDTH => 8, INIT => '1')
        port map (clk => clk, d => columnas_crudas, q => columnas_sinc);

    u_scan : entity work.teclado_scan
        generic map (
            N_DEB => N_DEB
        )
        port map (
            clk      => clk,
            rst      => rst,
            tick_1ms => tick_1ms,
            filas    => filas,
            col1     => columnas_sinc(3 downto 0),
            col2     => columnas_sinc(7 downto 4),
            teclas   => teclas
        );

    -- Las filas nunca se manejan en '1': la activa va a '0' y las
    -- demas quedan en alta impedancia
    colector_abierto : for indice_fila in 0 to 3 generate
        tec1_fil(indice_fila) <= '0' when filas(indice_fila) = '0' else 'Z';
        tec2_fil(indice_fila) <= '0' when filas(indice_fila) = '0' else 'Z';
    end generate;

end architecture estructural;
