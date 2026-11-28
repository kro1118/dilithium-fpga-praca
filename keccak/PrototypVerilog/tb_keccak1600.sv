`timescale 1ns / 1ps

module tb_keccak1600;

    // Sygnały zegara i sterowania
    logic        clk = 0;
    logic        rst = 1;
    logic        first = 0;
    logic        valid = 0;
    logic        ready = 1; // Zawsze gotowy na odbiór wyjścia
    logic        mode_shake128 = 0; // 0 = SHAKE-256
    logic [7:0]  keep = 8'h00;
    logic [15:0] squeeze_len = 16'd4; // 4 słowa = 32 bajty (256 bitów)
    logic        last = 0;
    logic [63:0] data = 64'd0;

    // Wyjścia modułu
    wire         o_ready;
    wire         o_valid;
    wire         o_last;
    wire [63:0]  o_data;

    // Oczekiwany hash dla SHAKE256("abc", 32 bajty):
    // 483366601360a877 1c6863080cc4114d 8db44530f8f1e1ee 4f94ea37e78b5739
    localparam [63:0] EXP [0:3] = '{
        64'h77a8_6013_6066_3348,
        64'h4d11_c40c_0863_681c,
        64'heee1_f1f8_3045_b48d, 
        64'h3957_8be7_37ea_944f
    };

    // Instancja testowanego modułu (DUT)
    Keccak1600 dut (
        .i_clk(clk),
        .i_rst(rst),
        .i_first(first),
        .i_valid(valid),
        .i_ready(ready),
        .i_mode_shake128(mode_shake128),
        .i_keep(keep),
        .i_squeeze_len(squeeze_len),
        .i_last(last),
        .i_data(data),
        .o_ready(o_ready),
        .o_valid(o_valid),
        .o_last(o_last),
        .o_data(o_data)
    );

    // Zegar 100 MHz
    always #5 clk = ~clk;

    // Główna sekwencja testowa
    initial begin
        // Reset
        #25 rst = 0;
        wait (o_ready == 1'b1);

        // Nadanie wiadomości "abc" (3 bajty w formacie Little-Endian)
        @(posedge clk);
        first = 1'b1;
        valid = 1'b1;
        last  = 1'b1;
        data  = 64'h0000_0000_0063_6261; // 'a'=0x61, 'b'=0x62, 'c'=0x63
        keep  = 8'h07;                    // 3 bajty ważne (8'b0000_0111)

        @(posedge clk);
        first = 1'b0;
        valid = 1'b0;
        last  = 1'b0;
        data  = 64'd0;
        keep  = 8'd0;

        // Oczekiwanie na koniec symulacji (sterowane przez monitor)
        #2000;
        $display("\n[TIMEOUT]");
        $finish;
    end

    // Monitor odbierający i weryfikujący wyjście
    int word_idx = 0;
    bit error_flag = 0;

    always @(posedge clk) begin
        if (o_valid && ready) begin
            // Wyświetlenie bajtów w kolejności hex (Little-Endian)
            for (int b = 0; b < 8; b++) begin
                $write("%02x", (o_data >> (b * 8)) & 8'hFF);
            end

            // Weryfikacja słowa z wzorcem
            if (o_data !== EXP[word_idx]) begin
                error_flag = 1;
            end
            word_idx++;

            // Koniec przy ostatnim słowie
            if (o_last) begin
                $display("\n%s", error_flag ? "[FAIL]" : "[PASS]");
                $finish;
            end
        end
    end

endmodule