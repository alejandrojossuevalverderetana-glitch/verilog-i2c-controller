module generador (
    clock, reset, start_stb, sda_in, sda_out, sda_oe,
    rnw, i2c_address, wr_data, rd_data, scl
);

input clock, reset, rnw, start_stb, sda_in;
output reg sda_out, sda_oe, scl;

input [6:0]  i2c_address;
input [15:0] wr_data;
output reg [15:0] rd_data;

// Registros de proximo estado
reg prox_sda_out, prox_sda_oe, prox_scl;
reg [15:0] prox_rd_data;

reg [2:0] estado, proximo_estado;
reg [5:0] cont_bits, prox_cont_bits;

reg [1:0] gen_clk_cnt, prox_gen_clk_cnt;

reg [2:0] fase, prox_fase;

// Estados principales
localparam INICIO   = 3'b001;
localparam LEER     = 3'b010;
localparam ESCRIBIR = 3'b100;

// Fases de lectura
localparam INICIAR_LECTURA  = 3'd0;
localparam ENVIAR_DIRECCION = 3'd1;
localparam ESPERAR_ACK_DIR  = 3'd2;
localparam RECIBIR_BYTE_1   = 3'd3;
localparam ENVIAR_ACK       = 3'd4;
localparam RECIBIR_BYTE_2   = 3'd5;
localparam ENVIAR_NACK      = 3'd6;
localparam GENERAR_STOP     = 3'd7;

// Fases de escritura
localparam INICIAR_ESCRITURA = 3'd0;
localparam ENVIAR_DIR_W      = 3'd1;
localparam ESPERAR_ACK_DIR_W = 3'd2;
localparam ENVIAR_DATO_1     = 3'd3;
localparam ESPERAR_ACK_1     = 3'd4;
localparam ENVIAR_DATO_2     = 3'd5;
localparam ESPERAR_ACK_2     = 3'd6;
localparam GENERAR_STOP_W    = 3'd7;

// Control del bus
localparam GENERADOR_CONTROL = 1'b1;
localparam RECEPTOR_CONTROL  = 1'b0;

// ---------------------------------------------------------
// Temporizacion: cada bit dura 4 ciclos de clock 
//   cnt 0,1 -> SCL bajo 
//   cnt 2,3 -> SCL alto  
// ---------------------------------------------------------

// ---------------------------------------------------------
// Logica secuencial
// ---------------------------------------------------------
always @(posedge clock) begin
    if (!reset) begin
        estado       <= INICIO;
        fase         <= INICIAR_LECTURA;
        cont_bits    <= 0;
        gen_clk_cnt  <= 0;

        sda_out      <= 1'b1;
        sda_oe       <= GENERADOR_CONTROL;
        scl          <= 1'b1;
        rd_data      <= 16'b0;
    end
    else begin
        estado       <= proximo_estado;
        fase         <= prox_fase;
        cont_bits    <= prox_cont_bits;
        gen_clk_cnt  <= prox_gen_clk_cnt;

        sda_out      <= prox_sda_out;
        sda_oe       <= prox_sda_oe;
        scl          <= prox_scl;
        rd_data      <= prox_rd_data;
    end
end


// ---------------------------------------------------------
// Logica combinacional
// ---------------------------------------------------------
always @(*) begin
    // Valores por defecto
    proximo_estado   = estado;
    prox_fase        = fase;
    prox_cont_bits   = cont_bits;
    prox_gen_clk_cnt = gen_clk_cnt;

    prox_sda_out     = sda_out;
    prox_sda_oe      = GENERADOR_CONTROL;
    prox_scl         = scl;
    prox_rd_data     = rd_data;

    case (estado)

        // -----------------------------------------
        // Estado de reposo
        // -----------------------------------------
        INICIO: begin
            prox_scl         = 1'b1;
            prox_sda_out     = 1'b1;
            prox_sda_oe      = GENERADOR_CONTROL;
            prox_gen_clk_cnt = 2'b00;
            prox_cont_bits   = 0;
            prox_fase        = INICIAR_LECTURA;

            if (start_stb) begin
                if (rnw)
                    proximo_estado = LEER;
                else
                    proximo_estado = ESCRIBIR;
            end
        end


        // -----------------------------------------
        // Estado de lectura
        // -----------------------------------------
        LEER: begin

            // Inicia el divisor de frecuencia para SCL (alineado con el contador).
            prox_gen_clk_cnt = gen_clk_cnt + 2'd1;
            prox_scl         = prox_gen_clk_cnt[1];

            case (fase)

                // ---------------------------------
                // 1. Generar START
                // ---------------------------------
                INICIAR_LECTURA: begin
                    prox_sda_oe = GENERADOR_CONTROL;

                    // SCL alto mientras SDA baja = START.
                    prox_scl     = 1'b1;
                    prox_sda_out = 1'b0; 

                    // Tras mantener el START, bajar SCL y pasar a la direccion.
                    if (gen_clk_cnt == 2'd3) begin
                        prox_scl       = 1'b0;
                        prox_cont_bits = 0;
                        prox_fase      = ENVIAR_DIRECCION;
                    end
                end


                // ---------------------------------
                // 2. Enviar direccion + R/W
                // ---------------------------------
                ENVIAR_DIRECCION: begin
                    prox_sda_oe = GENERADOR_CONTROL;

                    // Preparar el dato al inicio del SCL bajo.
                    if (gen_clk_cnt == 2'd0) begin
                        if (cont_bits < 7)
                            prox_sda_out = i2c_address[6-cont_bits];
                        else
                            prox_sda_out = rnw;
                    end

                    // Al final del bit (SCL alto) avanzar.
                    if (gen_clk_cnt == 2'd3) begin
                        if (cont_bits == 7) begin
                            prox_cont_bits = 0;
                            prox_fase      = ESPERAR_ACK_DIR;
                        end
                        else begin
                            prox_cont_bits = cont_bits + 1'b1;
                        end
                    end
                end


                // ---------------------------------
                // 3. Esperar ACK de direccion
                // ---------------------------------
                ESPERAR_ACK_DIR: begin
                    prox_sda_oe = RECEPTOR_CONTROL;

                    if (gen_clk_cnt == 2'd3) begin
                        if (!sda_in) begin
                            prox_cont_bits = 0;
                            prox_fase      = RECIBIR_BYTE_1;
                        end
                        else begin
                            prox_fase = GENERAR_STOP;
                        end
                    end
                end


                // ---------------------------------
                // 4. Recibir primer byte
                // ---------------------------------
                RECIBIR_BYTE_1: begin
                    prox_sda_oe = RECEPTOR_CONTROL;

                    // Muestrear con SCL alto, al final del bit.
                    if (gen_clk_cnt == 2'd3) begin
                        prox_rd_data = {rd_data[14:0], sda_in};

                        if (cont_bits == 7) begin
                            prox_cont_bits = 0;
                            prox_fase      = ENVIAR_ACK;
                        end
                        else begin
                            prox_cont_bits = cont_bits + 1'b1;
                        end
                    end
                end


                // ---------------------------------
                // 5. Enviar ACK
                // ---------------------------------
                ENVIAR_ACK: begin
                    prox_sda_oe = GENERADOR_CONTROL;

                    // Preparar ACK durante SCL bajo.
                    if (gen_clk_cnt == 2'd0)
                        prox_sda_out = 1'b0;

                    if (gen_clk_cnt == 2'd3) begin
                        prox_cont_bits = 8;
                        prox_fase      = RECIBIR_BYTE_2;
                    end
                end


                // ---------------------------------
                // 6. Recibir segundo byte
                // ---------------------------------
                RECIBIR_BYTE_2: begin
                    prox_sda_oe = RECEPTOR_CONTROL;

                    if (gen_clk_cnt == 2'd3) begin
                        prox_rd_data = {rd_data[14:0], sda_in};

                        if (cont_bits == 15) begin
                            prox_fase = ENVIAR_NACK;
                        end
                        else begin
                            prox_cont_bits = cont_bits + 1'b1;
                        end
                    end
                end


                // ---------------------------------
                // 7. Enviar NACK final
                // ---------------------------------
                ENVIAR_NACK: begin
                    // Mantener SDA en alto.
                    prox_sda_oe  = GENERADOR_CONTROL;
                    prox_sda_out = 1'b1;
                    

                    if (gen_clk_cnt == 2'd3)
                        prox_fase = GENERAR_STOP;
                end


                // ---------------------------------
                // 8. Generar STOP
                // ---------------------------------
                GENERAR_STOP: begin
                    prox_sda_oe = GENERADOR_CONTROL;

                    // SDA baja con SCL bajo (cnt 0,1) y sube con SCL alto (cnt 2,3).
                    prox_sda_out = 1'b0;

                    if (gen_clk_cnt == 2'd3) begin
                        prox_scl       = 1'b1;   // SCL se queda alto (reposo)
                        prox_sda_out     = 1'b1;   // SDA sube
                        prox_cont_bits = 0;
                        prox_fase      = INICIAR_LECTURA;
                        proximo_estado = INICIO;
                    end
                end


                default: begin
                    prox_cont_bits = 0;
                    prox_fase      = INICIAR_LECTURA;
                    proximo_estado = INICIO;
                end

            endcase
        end


        // -----------------------------------------
        // Estado de escritura
        // -----------------------------------------
        ESCRIBIR: begin
            // valores por defecto
            prox_gen_clk_cnt = gen_clk_cnt + 2'd1;
            prox_scl         = prox_gen_clk_cnt[1];

            case (fase)

                // ---------------------------------
                // 1. Generar START
                // ---------------------------------
                INICIAR_ESCRITURA: begin
                    prox_sda_oe  = GENERADOR_CONTROL;
                    // Mantener SCL alto mientras SDA baja = START.
                    prox_scl     = 1'b1;
                    prox_sda_out = 1'b0;

                    if (gen_clk_cnt == 2'd3) begin
                        prox_scl       = 1'b0;
                        prox_cont_bits = 0;
                        prox_fase      = ENVIAR_DIR_W;
                    end
                end


                // ---------------------------------
                // 2. Transmitir direccion + R/W (=0)
                // ---------------------------------
                ENVIAR_DIR_W: begin
                    prox_sda_oe = GENERADOR_CONTROL;

                    if (gen_clk_cnt == 2'd0) begin
                        if (cont_bits < 7)
                            prox_sda_out = i2c_address[6-cont_bits];
                        else
                            prox_sda_out = 1'b0;      // R/W = escritura
                    end

                    if (gen_clk_cnt == 2'd3) begin
                        if (cont_bits == 7) begin
                            prox_cont_bits = 0;
                            prox_fase      = ESPERAR_ACK_DIR_W;
                        end
                        else begin
                            prox_cont_bits = cont_bits + 1'b1;
                        end
                    end
                end


                // ---------------------------------
                // 3. Esperar ACK de direccion
                // ---------------------------------
                ESPERAR_ACK_DIR_W: begin
                    prox_sda_oe = RECEPTOR_CONTROL;

                    if (gen_clk_cnt == 2'd3) begin
                        prox_cont_bits = 0;
                        if (!sda_in)
                            prox_fase = ENVIAR_DATO_1;
                        else
                            prox_fase = GENERAR_STOP_W;   // sin ACK: abortar
                    end
                end


                // ---------------------------------
                // 4. Transmitir primer byte (wr_data[15:8])
                // ---------------------------------
                ENVIAR_DATO_1: begin
                    prox_sda_oe = GENERADOR_CONTROL;

                    if (gen_clk_cnt == 2'd0)
                        prox_sda_out = wr_data[15-cont_bits];

                    if (gen_clk_cnt == 2'd3) begin
                        if (cont_bits == 7) begin
                            prox_cont_bits = 0;
                            prox_fase      = ESPERAR_ACK_1;
                        end
                        else begin
                            prox_cont_bits = cont_bits + 1'b1;
                        end
                    end
                end


                // ---------------------------------
                // 5. Esperar ACK del primer byte
                // ---------------------------------
                ESPERAR_ACK_1: begin
                    prox_sda_oe = RECEPTOR_CONTROL;

                    if (gen_clk_cnt == 2'd3) begin
                        prox_cont_bits = 0;
                        if (!sda_in)
                            prox_fase = ENVIAR_DATO_2;
                        else
                            prox_fase = GENERAR_STOP_W;
                    end
                end


                // ---------------------------------
                // 6. Transmitir segundo byte (wr_data[7:0])
                // ---------------------------------
                ENVIAR_DATO_2: begin
                    prox_sda_oe = GENERADOR_CONTROL;

                    if (gen_clk_cnt == 2'd0)
                        prox_sda_out = wr_data[7-cont_bits];

                    if (gen_clk_cnt == 2'd3) begin
                        if (cont_bits == 7) begin
                            prox_cont_bits = 0;
                            prox_fase      = ESPERAR_ACK_2;
                        end
                        else begin
                            prox_cont_bits = cont_bits + 1'b1;
                        end
                    end
                end


                // ---------------------------------
                // 7. Esperar ACK del segundo byte
                // ---------------------------------
                ESPERAR_ACK_2: begin
                    prox_sda_oe = RECEPTOR_CONTROL;

                    if (gen_clk_cnt == 2'd3) begin
                        prox_cont_bits = 0;
                        prox_fase      = GENERAR_STOP_W;   // ACK o NACK, se termina
                    end
                end


                // ---------------------------------
                // 8. Generar STOP
                // ---------------------------------
                GENERAR_STOP_W: begin
                    prox_sda_oe  = GENERADOR_CONTROL;
                    prox_sda_out = 1'b0;   // SDA baja con SCL bajo (cnt 0,1) y sube con SCL alto (cnt 2,3).

                    if (gen_clk_cnt == 2'd3) begin
                        prox_scl       = 1'b1;
                        prox_cont_bits = 0;
                        prox_fase      = INICIAR_ESCRITURA;
                        proximo_estado = INICIO;
                    end
                end


                default: begin
                    prox_cont_bits = 0;
                    prox_fase      = INICIAR_ESCRITURA;
                    proximo_estado = INICIO;
                end

            endcase
        end


        default: begin
            proximo_estado = INICIO;
            prox_fase      = INICIAR_LECTURA;
        end

    endcase
end

endmodule
