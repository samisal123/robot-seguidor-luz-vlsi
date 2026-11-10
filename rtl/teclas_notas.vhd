-- ============================================================
-- teclas_notas.vhd
-- Traduce el estado de las 32 teclas a notas y funciones.
-- En cada teclado las tres primeras columnas son notas, en orden
-- de lectura (cromatico), y la cuarta columna son funciones:
--      1  2  3  A        C   C#  D   | A
--      4  5  6  B   ->   D#  E   F   | B
--      7  8  9  C        F#  G   G#  | C
--      *  0  #  D        A   A#  B   | D
-- El teclado 1 toca la octava base y el teclado 2 la siguiente.
-- Nota n = 12 * octava + semitono (synth_pkg).
-- Salidas:
--   notas : hasta 3 notas presionadas, de la mas grave a la mas
--           aguda (nota i en los bits 7i+6..7i; 0 = vacia). Con
--           mas de 3 teclas se quedan las 3 mas graves.
--   func  : pulso de un ciclo al presionar A, B, C, D del teclado 1
--           (bits 0 a 3) y del teclado 2 (bits 4 a 7).
--
-- Las notas se buscan en serie, una tecla por ciclo, con un solo
-- sumador (nota_base + indice_nota) en lugar de 24 comparaciones
-- en paralelo:
--   ciclo 24     copia las 24 teclas de nota (foto) y la octava,
--                publica el resultado anterior y reinicia la busqueda
--   ciclos 0-23  si la tecla indice_nota de la foto esta presionada
--                y aun cabe, guarda nota_base + indice_nota como la
--                siguiente nota hallada
-- Una vuelta dura 25 ciclos (1 us a 25 MHz); las teclas cambian
-- cada milisegundo, asi que la latencia no se nota.
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity teclas_notas is
    port (
        clk    : in  std_logic;
        rst    : in  std_logic;   -- sincrono, activo en alto
        teclas : in  std_logic_vector(31 downto 0);
        octava : in  std_logic_vector(2 downto 0);
        notas  : out std_logic_vector(20 downto 0);
        func   : out std_logic_vector(7 downto 0)
    );
end entity teclas_notas;

architecture rtl of teclas_notas is
    -- Bit de teclas que corresponde a la nota numero posicion (0..23):
    -- teclado posicion / 12, semitono posicion mod 12, tres semitonos
    -- por fila en las columnas 0 a 2
    function calcular_tecla_nota (posicion : natural) return natural is
        variable teclado, semitono : natural;
    begin
        teclado  := posicion / 12;
        semitono := posicion mod 12;
        return 16 * teclado + 4 * (semitono / 3) + (semitono mod 3);
    end function;

    -- Bit de teclas de la funcion numero (0..7): teclado numero / 4,
    -- fila numero mod 4, columna 3
    function calcular_tecla_funcion (numero : natural) return natural is
    begin
        return 16 * (numero / 4) + 4 * (numero mod 4) + 3;
    end function;

    subtype t_nota is unsigned(6 downto 0);
    type t_notas_halladas is array (0 to 2) of t_nota;

    signal indice_nota    : natural range 0 to 24 := 24;   -- tecla que se revisa; 24 = cierre
    signal foto           : std_logic_vector(23 downto 0) := (others => '0');   -- nota k en el bit k
    signal nota_base      : t_nota := (others => '0');
    signal notas_halladas : t_notas_halladas := (others => (others => '0'));
    signal num_halladas   : natural range 0 to 3 := 0;

    signal funciones_previas : std_logic_vector(7 downto 0) := (others => '0');
    signal funciones_ahora   : std_logic_vector(7 downto 0);
    signal notas_reg         : std_logic_vector(20 downto 0) := (others => '0');
    signal funciones_reg     : std_logic_vector(7 downto 0) := (others => '0');
begin

    -- Las 8 teclas de funcion, en el orden de bits de func
    gen_func : for indice_funcion in 0 to 7 generate
        funciones_ahora(indice_funcion) <= teclas(calcular_tecla_funcion(indice_funcion));
    end generate;

    -- Dos tareas en paralelo: detectar el flanco de las teclas de
    -- funcion y recorrer las 24 teclas de nota una por ciclo
    buscar_notas : process (clk)
        variable nota : t_nota;
    begin
        if rising_edge(clk) then
            -- funciones: pulso de un ciclo en el flanco de subida
            funciones_previas <= funciones_ahora;
            funciones_reg     <= funciones_ahora and not funciones_previas;

            if rst = '1' then
                indice_nota    <= 24;
                foto           <= (others => '0');
                notas_halladas <= (others => (others => '0'));
                num_halladas   <= 0;
                notas_reg      <= (others => '0');
                funciones_reg  <= (others => '0');
            elsif indice_nota = 24 then
                -- publica la busqueda anterior y toma la foto nueva
                notas_reg <= std_logic_vector(notas_halladas(2)) &
                             std_logic_vector(notas_halladas(1)) &
                             std_logic_vector(notas_halladas(0));
                for indice in 0 to 23 loop
                    foto(indice) <= teclas(calcular_tecla_nota(indice));
                end loop;
                nota_base      <= to_unsigned(12 * to_integer(unsigned(octava)), 7);
                notas_halladas <= (others => (others => '0'));
                num_halladas   <= 0;
                indice_nota    <= 0;
            else
                -- una tecla por ciclo, de la mas grave a la mas aguda;
                -- despues de 3 notas las demas se ignoran
                if foto(indice_nota) = '1' and num_halladas < 3 then
                    nota := nota_base + to_unsigned(indice_nota, 7);
                    notas_halladas(num_halladas) <= nota;
                    num_halladas                 <= num_halladas + 1;
                end if;
                indice_nota <= indice_nota + 1;
            end if;
        end if;
    end process;

    notas <= notas_reg;
    func  <= funciones_reg;

end architecture rtl;
