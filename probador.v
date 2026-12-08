// ---------------------------------------------------------
// Probador: secuencia de pruebas del sistema generador + receptor I2C
// La verificacion del funcionamiento se realiza manualmente
// mediante GTKWave.
// ---------------------------------------------------------

module probador (
    clock,
    reset,
    start_stb,
    rnw,
    gen_i2c_address,
    gen_wr_data,
    rec_i2c_address
);

input clock;

// Estimulos
output reg        reset;
output reg        start_stb;
output reg        rnw;
output reg [6:0]  gen_i2c_address;
output reg [15:0] gen_wr_data;
output reg [6:0]  rec_i2c_address;

// ---------------------------------------------------------
// Parametros
// ---------------------------------------------------------

localparam [6:0] DIR_RECEPTOR = 7'd82;
localparam [6:0] DIR_AJENA    = 7'd83;

// Una transaccion dura aproximadamente 116 ciclos.
// Se deja margen para completar la operacion.
localparam CICLOS_TRANS = 150;

// ---------------------------------------------------------
// Tareas
// ---------------------------------------------------------

// Lanza un START y espera a que termine la transaccion.
// rw = 1: lectura
// rw = 0: escritura
task transaccion;
    input        rw;
    input [6:0]  dir;
    input [15:0] dato;

    begin
        rnw             = rw;
        gen_i2c_address = dir;
        gen_wr_data     = dato;

        @(posedge clock); #1 start_stb = 1'b1;
        @(posedge clock); #1 start_stb = 1'b0;

        repeat (CICLOS_TRANS) @(posedge clock);
        #1;
    end
endtask

// ---------------------------------------------------------
// Secuencia de pruebas
// ---------------------------------------------------------

initial begin

    // -----------------------------------------------------
    // Inicializacion
    // -----------------------------------------------------

    reset           = 1'b0;
    start_stb       = 1'b0;
    rnw             = 1'b0;
    gen_i2c_address = DIR_RECEPTOR;
    gen_wr_data     = 16'h0000;
    rec_i2c_address = DIR_RECEPTOR;

    // -----------------------------------------------------
    // RESET inicial
    // -----------------------------------------------------

    $display("--- RESET inicial ---");

    repeat (5) @(posedge clock);
    #1 reset = 1'b1;

    repeat (10) @(posedge clock);


    // -----------------------------------------------------
    // E1: escritura dir 82, dato A55A
    // -----------------------------------------------------

    $display("--- E1: escritura dir 82, A55A ---");

    transaccion(1'b0, DIR_RECEPTOR, 16'hA55A);


    // -----------------------------------------------------
    // L1: lectura dir 82
    // Se espera recibir A55A
    // -----------------------------------------------------

    $display("--- L1: lectura dir 82 ---");

    transaccion(1'b1, DIR_RECEPTOR, 16'h0000);


    // -----------------------------------------------------
    // E2: escritura dir 82, dato 3CC3
    // Reemplaza el dato anterior
    // -----------------------------------------------------

    $display("--- E2: escritura dir 82, 3CC3 ---");

    transaccion(1'b0, DIR_RECEPTOR, 16'h3CC3);


    // -----------------------------------------------------
    // L2: lectura dir 82
    // Se espera recibir 3CC3
    // -----------------------------------------------------

    $display("--- L2: lectura dir 82 ---");

    transaccion(1'b1, DIR_RECEPTOR, 16'h0000);


    // -----------------------------------------------------
    // E3: escritura dir 83 (direccion ajena)
    // -----------------------------------------------------

    $display("--- E3: escritura dir 83 (ajena) ---");

    transaccion(1'b0, DIR_AJENA, 16'hFFFF);


    // -----------------------------------------------------
    // L3: lectura dir 83 (direccion ajena)
    // -----------------------------------------------------

    $display("--- L3: lectura dir 83 (ajena) ---");

    transaccion(1'b1, DIR_AJENA, 16'h0000);


    // -----------------------------------------------------
    // RESET durante una transaccion
    // -----------------------------------------------------

    $display("--- RESET durante una transaccion ---");

    rnw             = 1'b0;
    gen_i2c_address = DIR_RECEPTOR;
    gen_wr_data     = 16'hDEAD;

    @(posedge clock); #1 start_stb = 1'b1;
    @(posedge clock); #1 start_stb = 1'b0;

    // Interrumpir a mitad del primer byte de datos
    repeat (60) @(posedge clock);

    // Aplicar RESET
    #1 reset = 1'b0;

    repeat (3) @(posedge clock);
    #1 reset = 1'b1;

    // Esperar para observar el estado de reposo
    repeat (20) @(posedge clock);


    // -----------------------------------------------------
    // Recuperacion: escritura dir 82, dato 5AA5
    // -----------------------------------------------------

    $display("--- Recuperacion: escritura dir 82, 5AA5 ---");

    transaccion(1'b0, DIR_RECEPTOR, 16'h5AA5);


    // -----------------------------------------------------
    // Recuperacion: lectura dir 82
    // Se espera recibir 5AA5
    // -----------------------------------------------------

    $display("--- Recuperacion: lectura dir 82 ---");

    transaccion(1'b1, DIR_RECEPTOR, 16'h0000);


    // -----------------------------------------------------
    // Fin de la secuencia
    // -----------------------------------------------------

    $display("--- Fin de la secuencia de pruebas ---");

    #20;
    $finish;

end

endmodule
