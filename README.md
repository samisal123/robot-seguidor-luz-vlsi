# Sintetizador musical digital en FPGA

Proyecto final de Diseño Digital VLSI, Facultad de Ingeniería, UNAM. La descripción del diseño, las decisiones y los resultados están en el reporte: `entregas/reporte_final/reporte_final.pdf`.

## Requisitos

- Tarjeta EP2C5T144 (Cyclone II EP2C5T144C8) y un USB-Blaster.
- Quartus II 13.0 SP1 Web Edition, la última versión que soporta Cyclone II.
- GHDL para las simulaciones.
- pdflatex con circuitikz, solo si se quiere recompilar el reporte.

## Compilar y programar la tarjeta

1. Abrir `quartus/sintetizador.qpf` en Quartus II 13.0 SP1. El nivel superior es `quartus/sintetizador.bdf` y los pines ya están asignados en `quartus/sintetizador.qsf`.
2. Compilar con Processing > Start Compilation.
3. Conectar el USB-Blaster al conector JTAG de la tarjeta, abrir Tools > Programmer, elegir el modo JTAG, agregar `quartus/output_files/sintetizador.sof` y presionar Start.

## Simular

Cada testbench se analiza junto con todo `rtl/` y los modelos de `sim/`, y termina con `tb_<modulo>: OK` si todos sus `assert` pasan. Por ejemplo, para el ADSR:

```bash
ghdl -i rtl/*.vhd sim/modelo_*.vhd sim/tb_adsr.vhd
ghdl -m tb_adsr
ghdl -r tb_adsr --assert-level=error --ieee-asserts=disable-at-0
```

Para ver las ondas, agregar `--wave=tb_adsr.ghw` al último comando y abrir el archivo en GTKWave. La prueba del sistema completo (`tb_sinte_top`) simula 4.65 s de operación y tarda unos 25 minutos.

## Recompilar el reporte

```bash
cd entregas/reporte_final
pdflatex reporte_final.tex
pdflatex reporte_final.tex
```
