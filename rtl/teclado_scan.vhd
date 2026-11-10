-- ============================================================
-- teclado_scan.vhd
-- Barrido de dos teclados matriciales de 4x4 de membrana.
-- Cada ms activa una fila (la misma en los dos teclados): pone
-- esa fila en '0' y las demas quedan en alta impedancia (el top
-- convierte el '1' de filas en 'Z'). Las columnas tienen pull-up,
-- asi que una tecla presionada en la fila activa lee '0'.
-- Antes de cambiar de fila lee las 8 columnas; el barrido completo
-- tarda 4 ms.
-- Antirrebote: cada tecla cambia de estado solo despues de N_DEB
-- lecturas seguidas distintas a su estado (5 lecturas = 20 ms).
-- Salida teclas: '1' = presionada. Teclado k, fila r, columna c
-- en el bit 16k + 4r + c. Varias teclas a la vez se detectan
-- (polifonia); con tres teclas en esquinas de un rectangulo de la
-- misma matriz aparece una cuarta fantasma (el teclado no tiene
-- diodos).
-- col1 y col2 ya deben venir sincronizadas (sync_2ff).
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;

entity teclado_scan is
    generic (
        N_DEB : positive := 5
    );
    port (
        clk      : in  std_logic;
        rst      : in  std_logic;   -- sincrono, activo en alto
        tick_1ms : in  std_logic;
        filas    : out std_logic_vector(3 downto 0);   -- '0' = fila activa
        col1     : in  std_logic_vector(3 downto 0);   -- teclado 1, '0' = tecla
        col2     : in  std_logic_vector(3 downto 0);   -- teclado 2
        teclas   : out std_logic_vector(31 downto 0)
    );
end entity teclado_scan;

architecture rtl of teclado_scan is
    type t_contadores is array (0 to 31) of natural range 0 to N_DEB - 1;
    signal fila_activa     : natural range 0 to 3 := 0;
    signal estable         : std_logic_vector(31 downto 0) := (others => '0');   -- estado ya filtrado
    signal contador_rebote : t_contadores := (others => 0);   -- lecturas seguidas distintas a estable
begin

    -- Cada ms lee las columnas de la fila activa, filtra cada tecla y
    -- pasa a la siguiente fila
    barrer_teclados : process (clk)
        variable lectura      : std_logic;
        variable indice_tecla : natural range 0 to 31;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                fila_activa     <= 0;
                estable         <= (others => '0');
                contador_rebote <= (others => 0);
            elsif tick_1ms = '1' then
                -- 1) Lee la fila activa en los dos teclados. Una tecla
                --    cambia de estado solo si N_DEB lecturas seguidas
                --    son distintas a su estado; una lectura igual
                --    reinicia su contador
                for teclado in 0 to 1 loop
                    for columna in 0 to 3 loop
                        indice_tecla := 16 * teclado + 4 * fila_activa + columna;
                        if teclado = 0 then
                            lectura := not col1(columna);
                        else
                            lectura := not col2(columna);
                        end if;
                        if lectura = estable(indice_tecla) then
                            contador_rebote(indice_tecla) <= 0;
                        elsif contador_rebote(indice_tecla) = N_DEB - 1 then
                            contador_rebote(indice_tecla) <= 0;
                            estable(indice_tecla)         <= lectura;
                        else
                            contador_rebote(indice_tecla) <= contador_rebote(indice_tecla) + 1;
                        end if;
                    end loop;
                end loop;
                -- 2) Siguiente fila
                if fila_activa = 3 then
                    fila_activa <= 0;
                else
                    fila_activa <= fila_activa + 1;
                end if;
            end if;
        end if;
    end process;

    salidas : for indice_fila in 0 to 3 generate
        filas(indice_fila) <= '0' when fila_activa = indice_fila else '1';
    end generate;

    teclas <= estable;

end architecture rtl;
