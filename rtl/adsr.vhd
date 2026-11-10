-- ============================================================
-- adsr.vhd
-- Envolvente ADSR de una voz. El nivel vive en un acumulador de
-- 24 bits y la salida son sus 8 bits altos (0 a 255). En cada
-- muestra (tick_fs) el acumulador avanza un paso de synth_pkg
-- hacia la meta de la etapa en curso:
--
--   REPOSO      nivel 0; con gate = '1' pasa a ATAQUE.
--   ATAQUE      sube con el paso de attack hasta el maximo y pasa
--               a DECAIMIENTO.
--   DECAIMIENTO baja con el paso de decay hasta el nivel de
--               sustain y pasa a SOSTENIDO.
--   SOSTENIDO   se queda en el sustain mientras gate = '1'. Si el
--               sustain cambia en operacion, se mueve al nivel
--               nuevo con el paso de decay, sin saltos.
--   LIBERACION  baja con el paso de release hasta 0 y vuelve a
--               REPOSO.
--
-- Soltar la nota (gate = '0') lleva a LIBERACION desde el nivel
-- en que este. Si la nota vuelve durante la liberacion, el ataque
-- arranca desde ese nivel y no desde 0, asi no hay chasquido.
-- Attack, decay y release son tiempos para recorrer toda la
-- escala; sustain es un nivel. activa = '1' fuera de REPOSO.
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.synth_pkg.all;

entity adsr is
    port (
        clk     : in  std_logic;
        rst     : in  std_logic;   -- sincrono, activo en alto
        tick_fs : in  std_logic;
        gate    : in  std_logic;
        atk     : in  std_logic_vector(1 downto 0);
        dec     : in  std_logic_vector(1 downto 0);
        sus     : in  std_logic_vector(1 downto 0);
        rel     : in  std_logic_vector(1 downto 0);
        nivel   : out std_logic_vector(7 downto 0);
        etapa   : out std_logic_vector(2 downto 0);   -- 0 reposo .. 4 liberacion
        activa  : out std_logic
    );
end entity adsr;

architecture rtl of adsr is
    type t_etapa is (REPOSO, ATAQUE, DECAIMIENTO, SOSTENIDO, LIBERACION);
    constant MAXIMO : unsigned(23 downto 0) := (others => '1');

    -- Lleva el nivel de sustain (0 a 255) a la escala de 24 bits del
    -- acumulador. 255 se trata aparte para que sea el maximo exacto.
    function convertir_sustain_24 (seleccion : std_logic_vector(1 downto 0)) return unsigned is
    begin
        if obtener_nivel_sustain(seleccion) = 255 then
            return MAXIMO;
        else
            return to_unsigned(obtener_nivel_sustain(seleccion) * 65536, 24);
        end if;
    end function;

    signal etapa_actual : t_etapa := REPOSO;
    signal acumulador   : unsigned(23 downto 0) := (others => '0');

    -- La voz usa un solo sumador/restador. La etapa elige el paso,
    -- el sentido (subiendo) y la meta; suma = acumulador +/- paso,
    -- con el bit 24 como acarreo o prestamo, y llega_meta dice si
    -- la suma alcanzo o paso la meta. Cada etapa compara asi:
    --   ATAQUE      acumulador + paso >= maximo
    --   DECAIMIENTO acumulador - paso <= sustain
    --   SOSTENIDO   hacia el sustain, de arriba o de abajo
    --   LIBERACION  acumulador - paso <= 0
    signal paso       : unsigned(23 downto 0);
    signal objetivo   : unsigned(23 downto 0);   -- sustain en 24 bits
    signal meta       : unsigned(23 downto 0);
    signal subiendo   : std_logic;
    signal suma       : unsigned(24 downto 0);
    signal es_menor   : std_logic;               -- suma(23..0) < meta
    signal es_igual   : std_logic;               -- suma(23..0) = meta
    signal llega_meta : std_logic;
begin

    objetivo <= convertir_sustain_24(sus);

    -- 1) Paso y meta de la etapa en curso
    with etapa_actual select
        paso <= to_unsigned(obtener_paso_attack(atk), 24)  when ATAQUE,
                to_unsigned(obtener_paso_release(rel), 24) when LIBERACION,
                to_unsigned(obtener_paso_decay(dec), 24)   when others;

    with etapa_actual select
        meta <= MAXIMO          when ATAQUE,
                (others => '0') when LIBERACION,
                objetivo        when others;

    -- 2) Sentido: sube en el ataque y en el sostenido si el sustain
    --    nuevo quedo arriba del nivel actual; en lo demas baja
    subiendo <= '1' when etapa_actual = ATAQUE or
                         (etapa_actual = SOSTENIDO and acumulador < objetivo)
                else '0';

    suma <= ('0' & acumulador) + ('0' & paso) when subiendo = '1' else
            ('0' & acumulador) - ('0' & paso);

    -- 3) Llegada: subiendo, si hubo desborde o suma >= meta;
    --    bajando, si hubo prestamo (suma < 0) o suma <= meta
    es_menor <= '1' when suma(23 downto 0) < meta else '0';
    es_igual <= '1' when suma(23 downto 0) = meta else '0';

    llega_meta <= (suma(24) or not es_menor) when subiendo = '1' else
                  (suma(24) or es_menor or es_igual);

    -- 4) Una vez por muestra: cambia de etapa o avanza el nivel
    avanzar_envolvente : process (clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                etapa_actual <= REPOSO;
                acumulador   <= (others => '0');
            elsif tick_fs = '1' then
                if etapa_actual = REPOSO then
                    acumulador <= (others => '0');
                    if gate = '1' then
                        etapa_actual <= ATAQUE;
                    end if;
                elsif gate = '0' and etapa_actual /= LIBERACION then
                    etapa_actual <= LIBERACION;   -- se solto: libera desde el nivel actual
                elsif gate = '1' and etapa_actual = LIBERACION then
                    etapa_actual <= ATAQUE;       -- se volvio a tocar: ataca desde ahi
                elsif llega_meta = '1' then
                    -- se queda justo en la meta y pasa a la etapa siguiente
                    acumulador <= meta;
                    case etapa_actual is
                        when ATAQUE      => etapa_actual <= DECAIMIENTO;
                        when DECAIMIENTO => etapa_actual <= SOSTENIDO;
                        when LIBERACION  => etapa_actual <= REPOSO;
                        when others      => null;    -- SOSTENIDO no cambia
                    end case;
                else
                    acumulador <= suma(23 downto 0);
                end if;
            end if;
        end if;
    end process;

    nivel  <= std_logic_vector(acumulador(23 downto 16));
    activa <= '0' when etapa_actual = REPOSO else '1';

    with etapa_actual select
        etapa <= "000" when REPOSO,
                 "001" when ATAQUE,
                 "010" when DECAIMIENTO,
                 "011" when SOSTENIDO,
                 "100" when LIBERACION;

end architecture rtl;
