-- ============================================================
-- voz.vhd
-- Una voz completa del sintetizador:
--
--   nota -> ROM de incrementos -> DDS -> forma de onda --+
--                                                         x -> muestra
--   gate -------------------------------> ADSR ----------+
--
-- La ROM da el incremento de fase de la nota (synth_pkg) y va en
-- un bloque M4K (lectura registrada, 128 x 24 bits); el DDS
-- genera la fase, forma_onda la convierte en muestra (-127..127)
-- y la envolvente la escala:
--     muestra = onda * nivel / 256
-- El producto (8 x 9 bits con signo) cabe en un multiplicador
-- embebido de la Cyclone II.
-- La nota debe quedarse fija mientras dure la liberacion; el
-- gestor de voces solo baja el gate al soltar la tecla.
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.synth_pkg.all;

entity voz is
    port (
        clk     : in  std_logic;
        rst     : in  std_logic;   -- sincrono, activo en alto
        tick_fs : in  std_logic;
        nota    : in  std_logic_vector(6 downto 0);
        gate    : in  std_logic;
        forma   : in  std_logic_vector(1 downto 0);
        atk     : in  std_logic_vector(1 downto 0);
        dec     : in  std_logic_vector(1 downto 0);
        sus     : in  std_logic_vector(1 downto 0);
        rel     : in  std_logic_vector(1 downto 0);
        muestra : out std_logic_vector(7 downto 0);   -- con signo
        nivel   : out std_logic_vector(7 downto 0);   -- envolvente 0..255
        activa  : out std_logic
    );
end entity voz;

architecture estructural of voz is
    type t_rom_inc is array (0 to 127) of std_logic_vector(23 downto 0);

    -- Copia la tabla de incrementos de synth_pkg al formato de la ROM
    function llenar_rom_inc return t_rom_inc is
        constant TABLA_INC : t_tabla_inc := generar_tabla_inc;
        variable tabla_rom : t_rom_inc;
    begin
        for numero_nota in 0 to 127 loop
            tabla_rom(numero_nota) := std_logic_vector(to_unsigned(TABLA_INC(numero_nota), 24));
        end loop;
        return tabla_rom;
    end function;

    -- ROM de incrementos en un bloque de memoria (plantilla de ROM
    -- de Quartus: arreglo constante leido en un proceso con reloj)
    signal rom_incrementos : t_rom_inc := llenar_rom_inc;
    attribute romstyle : string;
    attribute romstyle of rom_incrementos : signal is "M4K";

    signal incremento   : std_logic_vector(23 downto 0) := (others => '0');   -- de la ROM al DDS
    signal fase         : std_logic_vector(23 downto 0);                      -- del DDS a la forma de onda
    signal onda         : std_logic_vector(7 downto 0);                       -- muestra sin envolvente
    signal envolvente   : std_logic_vector(7 downto 0);                       -- nivel del ADSR, 0..255
    signal producto_sig : signed(16 downto 0);                                -- onda * envolvente
    signal producto     : signed(16 downto 0) := (others => '0');
begin

    -- ROM de incrementos: el incremento sale un ciclo despues de la
    -- nota (el DDS solo lo usa en tick_fs)
    leer_incremento : process (clk)
    begin
        if rising_edge(clk) then
            incremento <= rom_incrementos(to_integer(unsigned(nota)));
        end if;
    end process;

    u_dds : entity work.dds
        port map (
            clk     => clk,
            rst     => rst,
            tick_fs => tick_fs,
            inc     => incremento,
            fase    => fase
        );

    u_onda : entity work.forma_onda
        port map (
            clk     => clk,
            forma   => forma,
            fase    => fase,
            muestra => onda
        );

    u_adsr : entity work.adsr
        port map (
            clk     => clk,
            rst     => rst,
            tick_fs => tick_fs,
            gate    => gate,
            atk     => atk,
            dec     => dec,
            sus     => sus,
            rel     => rel,
            nivel   => envolvente,
            etapa   => open,
            activa  => activa
        );

    -- onda (con signo) por nivel (sin signo, se extiende con un 0),
    -- con el producto registrado
    producto_sig <= signed(onda) * signed('0' & envolvente);

    registrar_producto : process (clk)
    begin
        if rising_edge(clk) then
            producto <= producto_sig;
        end if;
    end process;

    -- |producto| < 2**15, asi que los bits 15..8 son producto / 256 con signo
    muestra <= std_logic_vector(producto(15 downto 8));
    nivel   <= envolvente;

end architecture estructural;
