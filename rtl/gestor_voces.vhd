-- ============================================================
-- gestor_voces.vhd
-- Reparte hasta 3 notas pedidas entre las 3 voces (polifonia).
-- Entrada conjunto: notas pedidas, 7 bits cada una (0 = vacia),
-- del teclado o del secuenciador. Cada ciclo de reloj:
--   1) Suelta (gate = '0') toda voz cuya nota ya no se pide. La
--      voz conserva su nota para que la liberacion suene en la
--      misma frecuencia.
--   2) Busca la primera nota pedida que no tenga voz y le da una
--      voz libre (gate = '0'), en este orden de preferencia:
--        a) la voz que ya tenia esa nota (se volvio a presionar
--           durante su liberacion; asi no se duplica la nota),
--        b) una voz en reposo (activa = '0'),
--        c) cualquier voz libre (corta una liberacion).
--      Se asigna una nota por ciclo; un acorde de 3 notas queda
--      repartido en 3 ciclos (120 ns).
-- Como hay 3 voces y a lo mas 3 notas, siempre hay voz libre
-- para cada nota pedida.
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity gestor_voces is
    port (
        clk      : in  std_logic;
        rst      : in  std_logic;   -- sincrono, activo en alto
        conjunto : in  std_logic_vector(20 downto 0);   -- notas pedidas
        activas  : in  std_logic_vector(2 downto 0);    -- voces que aun suenan
        notas_v  : out std_logic_vector(20 downto 0);   -- nota de cada voz
        gates    : out std_logic_vector(2 downto 0)
    );
end entity gestor_voces;

architecture rtl of gestor_voces is
    subtype t_nota is std_logic_vector(6 downto 0);
    type t_notas is array (0 to 2) of t_nota;

    constant VACIA : t_nota := (others => '0');

    -- nota y gate de cada voz: el valor registrado y el que se
    -- calcula para el siguiente ciclo
    signal nota_voz, nota_voz_siguiente : t_notas := (others => VACIA);
    signal gate_voz, gate_voz_siguiente : std_logic_vector(2 downto 0) := (others => '0');

    -- Extrae la nota pedida numero indice_pedida (0 a 2) del bus
    function leer_pedida (notas : std_logic_vector(20 downto 0); indice_pedida : natural) return t_nota is
    begin
        return notas(7 * indice_pedida + 6 downto 7 * indice_pedida);
    end function;
begin

    -- Siguiente estado (combinacional). Parte de lo registrado y lo
    -- corrige en dos pasos; el resultado se registra en el siguiente
    -- flanco.
    asignar_voces : process (conjunto, activas, nota_voz, gate_voz)
        variable gates_nuevos : std_logic_vector(2 downto 0);
        variable notas_nuevas : t_notas;
        variable encontrada   : boolean;   -- resultado de cada busqueda
        variable nota_pedida  : t_nota;
        variable elegida      : integer range -1 to 2;
        variable ya_asigno    : boolean;   -- solo una nota nueva por ciclo
    begin
        gates_nuevos := gate_voz;
        notas_nuevas := nota_voz;

        -- 1) Baja el gate de cada voz cuya nota ya no esta entre las
        --    pedidas; la voz conserva la nota para su liberacion
        for indice_voz in 0 to 2 loop
            encontrada := false;
            for indice_pedida in 0 to 2 loop
                if leer_pedida(conjunto, indice_pedida) /= VACIA and
                   leer_pedida(conjunto, indice_pedida) = nota_voz(indice_voz) then
                    encontrada := true;
                end if;
            end loop;
            if not encontrada then
                gates_nuevos(indice_voz) := '0';
            end if;
        end loop;

        -- 2) Toma la primera nota pedida que no tenga voz sonando y
        --    elige una voz libre para ella
        ya_asigno := false;
        for indice_pedida in 0 to 2 loop
            nota_pedida := leer_pedida(conjunto, indice_pedida);
            if nota_pedida /= VACIA and not ya_asigno then
                encontrada := false;
                for indice_voz in 0 to 2 loop
                    if gates_nuevos(indice_voz) = '1' and nota_voz(indice_voz) = nota_pedida then
                        encontrada := true;
                    end if;
                end loop;
                if not encontrada then
                    -- Las tres busquedas van de la preferencia menor a
                    -- la mayor: la ultima que encuentra voz es la que
                    -- queda. Cada busqueda corre de la voz 2 a la 0, asi
                    -- que entre voces empatadas gana la de numero menor.
                    elegida := -1;
                    for indice_voz in 2 downto 0 loop
                        if gates_nuevos(indice_voz) = '0' then
                            elegida := indice_voz;   -- c) cualquier voz libre
                        end if;
                    end loop;
                    for indice_voz in 2 downto 0 loop
                        if gates_nuevos(indice_voz) = '0' and activas(indice_voz) = '0' then
                            elegida := indice_voz;   -- b) libre y en reposo
                        end if;
                    end loop;
                    for indice_voz in 2 downto 0 loop
                        if gates_nuevos(indice_voz) = '0' and nota_voz(indice_voz) = nota_pedida then
                            elegida := indice_voz;   -- a) libre y con la misma nota
                        end if;
                    end loop;
                    if elegida >= 0 then
                        notas_nuevas(elegida) := nota_pedida;
                        gates_nuevos(elegida) := '1';
                    end if;
                    ya_asigno := true;
                end if;
            end if;
        end loop;

        nota_voz_siguiente <= notas_nuevas;
        gate_voz_siguiente <= gates_nuevos;
    end process;

    -- Registros del estado
    registrar_voces : process (clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                nota_voz <= (others => VACIA);
                gate_voz <= (others => '0');
            else
                nota_voz <= nota_voz_siguiente;
                gate_voz <= gate_voz_siguiente;
            end if;
        end if;
    end process;

    salida : for indice_voz in 0 to 2 generate
        notas_v(7 * indice_voz + 6 downto 7 * indice_voz) <= nota_voz(indice_voz);
    end generate;
    gates <= gate_voz;

end architecture rtl;
