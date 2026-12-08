// ---------------------------------------------------------
// Testbench: interconexion del generador, el receptor
// y el probador. Tambien genera el CLK.
// ---------------------------------------------------------
module testbench;

reg clock;
initial clock = 1'b0;
always #5 clock = !clock;

// Senales del probador
wire        reset;
wire        start_stb;
wire        rnw;
wire [6:0]  gen_i2c_address;
wire [15:0] gen_wr_data;
wire [6:0]  rec_i2c_address;

// Salidas observadas
wire [15:0] gen_rd_data;
wire [15:0] rec_wr_data;

// Bus I2C entre generador y receptor
wire scl, sda_out, sda_oe, sda_in;

// Generador de transacciones
generador gen (
    .clock       (clock),
    .reset       (reset),
    .start_stb   (start_stb),
    .sda_in      (sda_in),
    .sda_out     (sda_out),
    .sda_oe      (sda_oe),
    .rnw         (rnw),
    .i2c_address (gen_i2c_address),
    .wr_data     (gen_wr_data),
    .rd_data     (gen_rd_data),
    .scl         (scl)
);

// Receptor de transacciones.
// El dato escrito (wr_data) se realimenta a rd_data: hace de registro del CPU,
// asi una lectura devuelve lo ultimo que se escribio.
receptor rec (
    .clock       (clock),
    .reset       (reset),
    .scl         (scl),
    .sda_out     (sda_out),
    .sda_oe      (sda_oe),
    .sda_in      (sda_in),
    .i2c_address (rec_i2c_address),
    .wr_data     (rec_wr_data),
    .rd_data     (rec_wr_data)
);

// Probador (plan de pruebas)
probador prb (
    .clock(clock),
    .reset(reset),
    .start_stb(start_stb),
    .rnw(rnw),
    .gen_i2c_address(gen_i2c_address),
    .gen_wr_data(gen_wr_data),
    .rec_i2c_address(rec_i2c_address)
);

// Formas de onda
initial begin
`ifdef SINTESIS
    $dumpfile("resultados_sint.vcd");
`else
    $dumpfile("resultados.vcd");
`endif     
    $dumpvars(0, testbench);
end

endmodule
