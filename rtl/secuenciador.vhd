-- ============================================================
-- secuenciador.vhd
-- Graba y reproduce secuencias musicales en memoria_eventos.
--
-- Un evento es un conjunto de notas que se mantuvo igual (hasta
-- 3 notas, o silencio si no hay ninguna) y su duracion en ms.
-- Grabando, cada vez que cambia el conjunto pedido se guarda el
-- evento que termina; asi quedan las notas, los acordes, los
-- silencios y sus duraciones, en orden.
--
-- Base de tiempo: tiempo_ms cuenta los ticks de 1 ms todo el
-- tiempo. inicio_evento guarda el ms en que empezo el evento en
-- curso y su duracion es tiempo_ms - inicio_evento (modulo 2**17).
-- Al reproducir, el evento siguiente empieza en inicio_evento +
-- duracion; asi la latencia de la maquina de estados no pierde
-- ticks ni acumula error a lo largo de la secuencia.
--
-- Maquina de estados:
--   ESPERA    no hace nada; la salida es silencio.
--             cmd_grabar                   -> GRABANDO (borra lo anterior)
--             cmd_reproducir y hay eventos -> LEER (evento 0)
--   GRABANDO  si el conjunto cambia, guarda el evento que termina
--             y empieza otro. Un evento que llega a 65 535 ms se
--             guarda y sigue como un evento nuevo.
--             cmd_parar -> guarda el ultimo evento -> ESPERA
--             al guardar el evento 256 (memoria llena) -> ESPERA
--   LEER      la RAM entrega el evento indice_evento -> CARGAR
--   CARGAR    pone las notas del evento en la salida -> TOCAR
--   TOCAR     al cumplirse la duracion pasa al siguiente evento
--             (LEER) o, si era el ultimo, termina en silencio
--             -> ESPERA. cmd_parar -> ESPERA.
--
-- Un evento con duracion 0 no se guarda.
-- posicion: grabando o en espera, eventos guardados;
-- reproduciendo, numero del evento que suena (desde 1).
-- ============================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.synth_pkg.all;

entity secuenciador is
    port (
        clk            : in  std_logic;
        rst            : in  std_logic;   -- sincrono, activo en alto
        tick_1ms       : in  std_logic;
        cmd_grabar     : in  std_logic;   -- pulso: iniciar grabacion
        cmd_reproducir : in  std_logic;   -- pulso: iniciar reproduccion
        cmd_parar      : in  std_logic;   -- finalizar grabacion o detener reproduccion
        conjunto       : in  std_logic_vector(20 downto 0);   -- notas en vivo
        salida         : out std_logic_vector(20 downto 0);   -- notas reproducidas
        estado         : out std_logic_vector(1 downto 0);    -- S_ESPERA, S_GRABANDO, S_REPRODUCE
        eventos        : out std_logic_vector(8 downto 0);    -- 0 a 256
        posicion       : out std_logic_vector(8 downto 0);
        llena          : out std_logic
    );
end entity secuenciador;

architecture rtl of secuenciador is
    type t_estado is (ESPERA, GRABANDO, LEER, CARGAR, TOCAR);
    constant DUR_MAX : natural := 65535;
    constant N_MAX   : natural := 256;

    signal estado_actual   : t_estado := ESPERA;
    signal num_eventos     : natural range 0 to N_MAX := 0;       -- eventos guardados
    signal indice_evento   : natural range 0 to N_MAX - 1 := 0;   -- evento que suena
    signal notas_actuales  : std_logic_vector(20 downto 0) := (others => '0');   -- conjunto que se graba
    signal tiempo_ms       : unsigned(16 downto 0) := (others => '0');
    signal inicio_evento   : unsigned(16 downto 0) := (others => '0');
    signal duracion_evento : unsigned(15 downto 0) := (others => '0');
    signal salida_reg      : std_logic_vector(20 downto 0) := (others => '0');

    signal ahora_ms        : unsigned(16 downto 0);   -- ms, contando el tick de este ciclo
    signal transcurrido_ms : unsigned(16 downto 0);   -- ms transcurridos del evento

    -- puerto de la memoria de eventos
    signal escribir      : std_logic := '0';
    signal direccion     : std_logic_vector(7 downto 0) := (others => '0');
    signal dato_escribir : std_logic_vector(36 downto 0) := (others => '0');
    signal dato_leido    : std_logic_vector(36 downto 0);
begin

    u_mem : entity work.memoria_eventos
        generic map (
            ANCHO => 37,
            N_DIR => 8
        )
        port map (
            clk  => clk,
            we   => escribir,
            dir  => direccion,
            din  => dato_escribir,
            dout => dato_leido
        );

    -- El tick de este ciclo ya cuenta, asi la decision de la FSM usa
    -- el tiempo al dia sin esperar un ciclo
    ahora_ms        <= tiempo_ms + 1 when tick_1ms = '1' else tiempo_ms;
    transcurrido_ms <= ahora_ms - inicio_evento;

    controlar_secuencia : process (clk)
        variable guardar_evento : boolean;                -- escribir el evento que termina
        variable duracion       : unsigned(15 downto 0);  -- duracion que se guarda con el
    begin
        if rising_edge(clk) then
            escribir  <= '0';
            tiempo_ms <= ahora_ms;

            if rst = '1' then
                estado_actual   <= ESPERA;
                num_eventos     <= 0;
                indice_evento   <= 0;
                notas_actuales  <= (others => '0');
                inicio_evento   <= (others => '0');
                duracion_evento <= (others => '0');
                salida_reg      <= (others => '0');
            else
                case estado_actual is
                    when ESPERA =>
                        salida_reg <= (others => '0');
                        if cmd_grabar = '1' then
                            num_eventos    <= 0;
                            notas_actuales <= conjunto;
                            inicio_evento  <= ahora_ms;
                            estado_actual  <= GRABANDO;
                        elsif cmd_reproducir = '1' and num_eventos > 0 then
                            indice_evento <= 0;
                            direccion     <= (others => '0');
                            inicio_evento <= ahora_ms;
                            estado_actual <= LEER;
                        end if;

                    when GRABANDO =>
                        -- El evento en curso termina por una de tres
                        -- razones: la orden de parar, un cambio en las
                        -- notas o que llegue a la duracion maxima
                        guardar_evento := false;
                        duracion       := transcurrido_ms(15 downto 0);
                        if cmd_parar = '1' then
                            guardar_evento := transcurrido_ms > 0;
                            estado_actual  <= ESPERA;
                        elsif conjunto /= notas_actuales then
                            guardar_evento := transcurrido_ms > 0;
                            notas_actuales <= conjunto;
                            inicio_evento  <= ahora_ms;
                        elsif transcurrido_ms >= DUR_MAX then
                            -- evento muy largo: se guarda un tramo y sigue
                            guardar_evento := true;
                            duracion       := to_unsigned(DUR_MAX, 16);
                            inicio_evento  <= inicio_evento + DUR_MAX;
                        end if;
                        -- Escribe notas y duracion en la siguiente
                        -- direccion libre; al llenar la memoria termina
                        if guardar_evento then
                            escribir      <= '1';
                            direccion     <= std_logic_vector(to_unsigned(num_eventos mod N_MAX, 8));
                            dato_escribir <= notas_actuales & std_logic_vector(duracion);
                            num_eventos   <= num_eventos + 1;
                            if num_eventos = N_MAX - 1 then
                                estado_actual <= ESPERA;   -- memoria llena
                            end if;
                        end if;

                    -- Reproduccion: LEER espera el ciclo de lectura de la
                    -- RAM, CARGAR pone el evento en la salida y TOCAR
                    -- lo sostiene hasta cumplir su duracion
                    when LEER =>
                        if cmd_parar = '1' then
                            salida_reg    <= (others => '0');
                            estado_actual <= ESPERA;
                        else
                            estado_actual <= CARGAR;
                        end if;

                    when CARGAR =>
                        if cmd_parar = '1' then
                            salida_reg    <= (others => '0');
                            estado_actual <= ESPERA;
                        else
                            salida_reg      <= dato_leido(36 downto 16);
                            duracion_evento <= unsigned(dato_leido(15 downto 0));
                            estado_actual   <= TOCAR;
                        end if;

                    when TOCAR =>
                        if cmd_parar = '1' then
                            salida_reg    <= (others => '0');
                            estado_actual <= ESPERA;
                        elsif transcurrido_ms >= duracion_evento then
                            if indice_evento = num_eventos - 1 then
                                salida_reg    <= (others => '0');
                                estado_actual <= ESPERA;   -- fin de la secuencia
                            else
                                -- el siguiente evento empieza justo donde
                                -- termina este, sin perder milisegundos
                                indice_evento <= indice_evento + 1;
                                direccion     <= std_logic_vector(to_unsigned(indice_evento + 1, 8));
                                inicio_evento <= inicio_evento + duracion_evento;
                                estado_actual <= LEER;
                            end if;
                        end if;
                end case;
            end if;
        end if;
    end process;

    salida <= salida_reg;

    with estado_actual select
        estado <= S_ESPERA    when ESPERA,
                  S_GRABANDO  when GRABANDO,
                  S_REPRODUCE when others;

    eventos  <= std_logic_vector(to_unsigned(num_eventos, 9));
    posicion <= std_logic_vector(to_unsigned(indice_evento + 1, 9))
                    when estado_actual = LEER or estado_actual = CARGAR or estado_actual = TOCAR
                    else std_logic_vector(to_unsigned(num_eventos, 9));
    llena    <= '1' when num_eventos = N_MAX else '0';

end architecture rtl;
