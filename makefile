# ---------------------------------------------------------
# Makefile: sintesis + simulacion RTL y netlist del sistema I2C
# ---------------------------------------------------------

# Archivos fuente
FUENTES      = testbench.v probador.v generador.v receptor.v
FUENTES_SINT = testbench.v probador.v generador_synth.v receptor_synth.v cmos_cells.v

# Script de sintesis
SINTESIS = i2c.ys

# Archivos generados
SALIDA      = salida
SALIDA_SINT = salida_sint
VCD         = resultados.vcd
VCD_SINT    = resultados_sint.vcd
CONFIG      = waveforms.gtkw

.PHONY: tarea clean

# ---------------------------------------------------------
# EJECUCION COMPLETA
# ---------------------------------------------------------

tarea: sintesis sim sim_sint ondas
	@echo "=========================================="
	@echo "Simulaciones completadas"
	@echo "=========================================="

# ---------------------------------------------------------
# SINTESIS CON YOSYS
# ---------------------------------------------------------

sintesis: generador.v receptor.v cmos_cells.lib $(SINTESIS)
	yosys -s $(SINTESIS)

# ---------------------------------------------------------
# SIMULACION RTL
# ---------------------------------------------------------

sim: $(SALIDA)
	vvp $(SALIDA)

$(SALIDA): $(FUENTES)
	iverilog -o $(SALIDA) $(FUENTES)

# ---------------------------------------------------------
# SIMULACION DEL NETLIST SINTETIZADO
# ---------------------------------------------------------

sim_sint: sintesis
	iverilog -DSINTESIS -o $(SALIDA_SINT) $(FUENTES_SINT)
	vvp $(SALIDA_SINT)

# ---------------------------------------------------------
# APERTURA DE FORMAS DE ONDA
# ---------------------------------------------------------

ondas: sim sim_sint
	gtkwave $(VCD) $(CONFIG)
	gtkwave $(VCD_SINT) $(CONFIG)

# ---------------------------------------------------------
# LIMPIEZA
# ---------------------------------------------------------

clean:
	rm -f $(SALIDA) $(SALIDA_SINT) $(VCD) $(VCD_SINT)
	rm -f generador_synth.v receptor_synth.v *.dot
