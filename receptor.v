module receptor (
    clock, reset, scl, sda_out, sda_oe, sda_in,
    i2c_address, wr_data, rd_data
);

// ---------------------------------------------------------
// Interfaces (direcciones invertidas respecto al generador)
// ---------------------------------------------------------
input        clock;        // Flanco activo: creciente
input        reset;        // 1 = funcionamiento normal, 0 = reinicio
input        scl;          // Reloj I2C (viene del generador)
input        sda_out;      // Dato serial del generador
input        sda_oe;       // 1 = el generador controla el bus
output reg   sda_in;       // Dato serial hacia el generador (ACK / lectura)

input  [6:0] i2c_address;  // Direccion propia de este receptor
output reg [15:0] wr_data; // 16 bits recibidos en una escritura
input  [15:0] rd_data;     // 16 bits que se envian en una lectura

// ---------------------------------------------------------
// Registros
// ---------------------------------------------------------
reg [2:0] estado, proximo_estado;
reg [3:0] fase, prox_fase;
reg [3:0] cont_bits, prox_cont_bits;

reg [7:0] shift_reg, prox_shift_reg;
reg [7:0] byte_hi, prox_byte_hi;

reg        prox_sda_in;
reg [15:0] prox_wr_data;

reg scl_prev, sda_prev;

// Estados principales
localparam ESPERA   = 3'b001;
localparam LEER     = 3'b010;   // El generador LEE: el receptor ENVIA datos
localparam ESCRIBIR = 3'b100;   // El generador ESCRIBE: el receptor RECIBE datos

// Fases de ESPERA
localparam ESPERAR_START     = 4'd0;
localparam RECIBIR_DIRECCION = 4'd1;

// Fases de LEER
localparam ACK_DIR_L         = 4'd0;
localparam ENVIAR_BYTE_1_L   = 4'd1;
localparam ESPERAR_ACK_1_L   = 4'd2;
localparam ENVIAR_BYTE_2_L   = 4'd3;
localparam ESPERAR_NACK_L    = 4'd4;
localparam ESPERAR_STOP_L    = 4'd5;

// Fases de ESCRIBIR
localparam ACK_DIR_E         = 4'd0;
localparam RECIBIR_BYTE_1_E  = 4'd1;
localparam ENVIAR_ACK_1_E    = 4'd2;
localparam RECIBIR_BYTE_2_E  = 4'd3;
localparam ENVIAR_ACK_2_E    = 4'd4;
localparam ESPERAR_STOP_E    = 4'd5;

// ---------------------------------------------------------
// Deteccion de eventos del bus
// ---------------------------------------------------------
// Valor de SDA que pone el generador (liberado = 1).
wire sda_m = sda_oe ? sda_out : 1'b1;

wire flanco_subida = scl  && !scl_prev;
wire flanco_bajada = !scl &&  scl_prev;

// START: SDA baja con SCL alto. STOP: SDA sube con SCL alto.
wire cond_start = scl && scl_prev &&  sda_prev && !sda_m;
wire cond_stop  = scl && scl_prev && !sda_prev &&  sda_m;


// ---------------------------------------------------------
// Logica secuencial
// ---------------------------------------------------------
always @(posedge clock) begin
    scl_prev <= scl;
    sda_prev <= sda_m;

    if (!reset) begin
        estado     <= ESPERA;
        fase       <= ESPERAR_START;
        cont_bits  <= 0;
        shift_reg  <= 8'b0;
        byte_hi    <= 8'b0;

        sda_in     <= 1'b0;
        wr_data    <= 16'b0;
    end
    else begin
        estado     <= proximo_estado;
        fase       <= prox_fase;
        cont_bits  <= prox_cont_bits;
        shift_reg  <= prox_shift_reg;
        byte_hi    <= prox_byte_hi;

        sda_in     <= prox_sda_in;
        wr_data    <= prox_wr_data;
    end
end


// ---------------------------------------------------------
// Logica combinacional
// ---------------------------------------------------------
always @(*) begin

    proximo_estado = estado;
    prox_fase      = fase;
    prox_cont_bits = cont_bits;
    prox_shift_reg = shift_reg;
    prox_byte_hi   = byte_hi;

    prox_sda_in    = sda_in;
    prox_wr_data   = wr_data;

    // START (o START repetido) y STOP tienen prioridad en cualquier estado.
    if (cond_start) begin
        proximo_estado = ESPERA;
        prox_fase      = RECIBIR_DIRECCION;
        prox_cont_bits = 0;
        prox_sda_in    = 1'b1;
    end
    else if (cond_stop) begin
        proximo_estado = ESPERA;
        prox_fase      = ESPERAR_START;
        prox_cont_bits = 0;
        prox_sda_in    = 1'b1;
    end
    else begin
        case (estado)

            // -----------------------------------------
            // Estado de reposo y recepcion de direccion
            // -----------------------------------------
            ESPERA: begin
                prox_sda_in = 1'b1;     // bus liberado

                case (fase)

                    // ---------------------------------
                    // 1. Esperar un START
                    // ---------------------------------
                    ESPERAR_START: begin
                        prox_cont_bits = 0;
                    end


                    // ---------------------------------
                    // 2. Recibir direccion + R/W
                    // ---------------------------------
                    RECIBIR_DIRECCION: begin
                        // Muestrear en el flanco creciente de SCL.
                        if (flanco_subida) begin
                            prox_shift_reg = {shift_reg[6:0], sda_m};

                            if (cont_bits == 7) begin
                                prox_cont_bits = 0;

                                // Octavo bit (R/W): decidir el estado.
                                if (shift_reg[6:0] == i2c_address) begin
                                    if (sda_m)
                                        proximo_estado = LEER;
                                    else
                                        proximo_estado = ESCRIBIR;
                                    prox_fase = ACK_DIR_L;   // = ACK_DIR_E (0)
                                end
                                else begin
                                    // No es para mi: ignorar hasta otro START.
                                    prox_fase = ESPERAR_START;
                                end
                            end
                            else begin
                                prox_cont_bits = cont_bits + 1'b1;
                            end
                        end
                    end


                    default: begin
                        prox_fase      = ESPERAR_START;
                        prox_cont_bits = 0;
                    end

                endcase
            end


            // -----------------------------------------
            // Transaccion de lectura: el receptor envia rd_data
            // -----------------------------------------
            LEER: begin
                case (fase)

                    // ---------------------------------
                    // 1. ACK de direccion
                    // ---------------------------------
                    ACK_DIR_L: begin
                        // Tras el flanco decreciente (fin del bit 8): ACK.
                        if (flanco_bajada && cont_bits == 0) begin
                            prox_sda_in    = 1'b0;
                            prox_cont_bits = 1;
                        end
                        // Fin del reloj de ACK (flanco creciente).
                        else if (flanco_subida && cont_bits == 1) begin
                            prox_cont_bits = 0;
                            prox_fase      = ENVIAR_BYTE_1_L;
                        end
                    end


                    // ---------------------------------
                    // 2. Enviar byte alto (rd_data[15:8])
                    // ---------------------------------
                    ENVIAR_BYTE_1_L: begin
                        // Presentar el bit con SCL bajo.
                        if (flanco_bajada)
                            prox_sda_in = rd_data[15-cont_bits];

                        // El maestro muestrea en el flanco creciente.
                        if (flanco_subida) begin
                            if (cont_bits == 7) begin
                                prox_cont_bits = 0;
                                prox_fase      = ESPERAR_ACK_1_L;
                            end
                            else begin
                                prox_cont_bits = cont_bits + 1'b1;
                            end
                        end
                    end


                    // ---------------------------------
                    // 3. ACK del generador tras el primer byte
                    // ---------------------------------
                    ESPERAR_ACK_1_L: begin
                        // Liberar SDA para que el maestro pueda dar ACK.
                        if (flanco_bajada)
                            prox_sda_in = 1'b1;

                        if (flanco_subida) begin
                            prox_cont_bits = 0;
                            if (!sda_m)
                                prox_fase = ENVIAR_BYTE_2_L;   // ACK
                            else
                                prox_fase = ESPERAR_STOP_L;    // NACK
                        end
                    end


                    // ---------------------------------
                    // 4. Enviar byte bajo (rd_data[7:0])
                    // ---------------------------------
                    ENVIAR_BYTE_2_L: begin
                        if (flanco_bajada)
                            prox_sda_in = rd_data[7-cont_bits];

                        if (flanco_subida) begin
                            if (cont_bits == 7) begin
                                prox_cont_bits = 0;
                                prox_fase      = ESPERAR_NACK_L;
                            end
                            else begin
                                prox_cont_bits = cont_bits + 1'b1;
                            end
                        end
                    end


                    // ---------------------------------
                    // 5. NACK final del generador
                    // ---------------------------------
                    ESPERAR_NACK_L: begin
                        if (flanco_bajada)
                            prox_sda_in = 1'b1;

                        if (flanco_subida)
                            prox_fase = ESPERAR_STOP_L;
                    end


                    // ---------------------------------
                    // 6. Esperar STOP
                    // ---------------------------------
                    ESPERAR_STOP_L: begin
                        if (flanco_bajada)
                            prox_sda_in = 1'b1;
                    end


                    default: begin
                        proximo_estado = ESPERA;
                        prox_fase      = ESPERAR_START;
                        prox_cont_bits = 0;
                        prox_sda_in    = 1'b1;
                    end

                endcase
            end


            // -----------------------------------------
            // Transaccion de escritura: el receptor guarda wr_data
            // -----------------------------------------
            ESCRIBIR: begin
                case (fase)

                    // ---------------------------------
                    // 1. ACK de direccion
                    // ---------------------------------
                    ACK_DIR_E: begin
                        if (flanco_bajada && cont_bits == 0) begin
                            prox_sda_in    = 1'b0;
                            prox_cont_bits = 1;
                        end
                        else if (flanco_subida && cont_bits == 1) begin
                            prox_cont_bits = 0;
                            prox_fase      = RECIBIR_BYTE_1_E;
                        end
                    end


                    // ---------------------------------
                    // 2. Recibir primer byte (alto)
                    // ---------------------------------
                    RECIBIR_BYTE_1_E: begin
                        // Liberar el ACK anterior.
                        if (flanco_bajada)
                            prox_sda_in = 1'b1;

                        if (flanco_subida) begin
                            prox_shift_reg = {shift_reg[6:0], sda_m};

                            if (cont_bits == 7) begin
                                prox_byte_hi   = {shift_reg[6:0], sda_m};
                                prox_cont_bits = 0;
                                prox_fase      = ENVIAR_ACK_1_E;
                            end
                            else begin
                                prox_cont_bits = cont_bits + 1'b1;
                            end
                        end
                    end


                    // ---------------------------------
                    // 3. ACK del primer byte
                    // ---------------------------------
                    ENVIAR_ACK_1_E: begin
                        if (flanco_bajada && cont_bits == 0) begin
                            prox_sda_in    = 1'b0;
                            prox_cont_bits = 1;
                        end
                        else if (flanco_subida && cont_bits == 1) begin
                            prox_cont_bits = 0;
                            prox_fase      = RECIBIR_BYTE_2_E;
                        end
                    end


                    // ---------------------------------
                    // 4. Recibir segundo byte (bajo)
                    // ---------------------------------
                    RECIBIR_BYTE_2_E: begin
                        if (flanco_bajada)
                            prox_sda_in = 1'b1;

                        if (flanco_subida) begin
                            prox_shift_reg = {shift_reg[6:0], sda_m};

                            if (cont_bits == 7) begin
                                // wr_data se actualiza completo (16 bits).
                                prox_wr_data   = {byte_hi, shift_reg[6:0], sda_m};
                                prox_cont_bits = 0;
                                prox_fase      = ENVIAR_ACK_2_E;
                            end
                            else begin
                                prox_cont_bits = cont_bits + 1'b1;
                            end
                        end
                    end


                    // ---------------------------------
                    // 5. ACK del segundo byte
                    // ---------------------------------
                    ENVIAR_ACK_2_E: begin
                        if (flanco_bajada && cont_bits == 0) begin
                            prox_sda_in    = 1'b0;
                            prox_cont_bits = 1;
                        end
                        else if (flanco_subida && cont_bits == 1) begin
                            prox_cont_bits = 0;
                            prox_fase      = ESPERAR_STOP_E;
                        end
                    end


                    // ---------------------------------
                    // 6. Esperar STOP o START repetido
                    // ---------------------------------
                    ESPERAR_STOP_E: begin
                        if (flanco_bajada)
                            prox_sda_in = 1'b1;
                    end


                    default: begin
                        proximo_estado = ESPERA;
                        prox_fase      = ESPERAR_START;
                        prox_cont_bits = 0;
                        prox_sda_in    = 1'b1;
                    end

                endcase
            end


            default: begin
                proximo_estado = ESPERA;
                prox_fase      = ESPERAR_START;
                prox_cont_bits = 0;
                prox_sda_in    = 1'b1;
            end

        endcase
    end
end

endmodule