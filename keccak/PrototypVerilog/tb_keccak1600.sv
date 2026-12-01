`timescale 1ns / 1ps

module tb_keccak1600;

    // Sygnały zegara i sterowania
    logic        clk = 0;
    logic        aresetn = 0; // Reset aktywny zerem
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
        .aclk(clk),
        .aresetn(aresetn),
        .s_axis_tvalid(valid),
        .s_axis_tkeep(keep),
        .s_axis_tlast(last),
        .s_axis_tdata(data),
        .s_axis_tready(o_ready),
        .m_axis_tdata(o_data),
        .m_axis_tready(ready),
        .m_axis_tvalid(o_valid),
        .m_axis_tlast(o_last)
    );

    // Zegar 100 MHz
    always #5 clk = ~clk;

    // Główna sekwencja testowa
    initial begin
        // Reset
        #25 aresetn = 1;
        wait (o_ready == 1'b1);

        // Nagłówek: [15:0] długość wyjścia w słowach, [16] tryb (1 = SHAKE128)
        @(negedge clk);
        valid = 1'b1;
        last  = 1'b0;
        data  = {47'd0, mode_shake128, squeeze_len};
        keep  = 8'hFF;

        // Nadanie wiadomości "abc" (3 bajty w formacie Little-Endian)
        @(negedge clk);
        valid = 1'b1;
        last  = 1'b1;
        data  = 64'h0000_0000_0063_6261; // 'a'=0x61, 'b'=0x62, 'c'=0x63
        keep  = 8'h07;                    // 3 bajty ważne (8'b0000_0111)

        @(negedge clk);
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
