// Pocket 48 kHz I2S output. All clock dividers below are enables, never
// generated clocks feeding FPGA logic. The audio pins run while the 3DO resets.
module pocket_audio (
    input wire clk_sys, clk_74a, run, audio_strobe,
    input wire [15:0] left, right,
    output wire audio_mclk, audio_dac, audio_lrck
);
    wire clk_audio, audio_locked;
    altera_pll #(
        .fractional_vco_multiplier("true"), .reference_clock_frequency("74.25 MHz"),
        .operation_mode("normal"), .number_of_clocks(1),
        .output_clock_frequency0("24.576000 MHz"), .phase_shift0("0 ps"),
        .duty_cycle0(50), .pll_type("General"), .pll_subtype("General")
    ) audio_pll (.refclk(clk_74a), .rst(1'b0), .fbclk(1'b0), .fboutclk(),
                 .locked(audio_locked), .outclk(clk_audio));

    pocket_audio_engine engine(.left(left),.right(right),.*);
endmodule

module pocket_audio_engine(
    input wire clk_sys, clk_audio, audio_locked, run, audio_strobe,
    input wire signed [15:0] left, right,
    output wire audio_mclk,
    output reg audio_dac = 0, audio_lrck = 0
);
    // CLIO writes the two DSP output registers independently. Sample both
    // on the 44.1 kHz word event, even if AUDWS stays high during a pause.
    // Interpolate over one source interval, then hold on a late sample.
    reg ws_prev = 0;
    reg signed [15:0] old_l = 0, old_r = 0, new_l = 0, new_r = 0;
    reg [16:0] weight = 0;
    always @(posedge clk_sys) begin
        ws_prev <= run && audio_strobe;
        if (!run) begin
            old_l <= 0; old_r <= 0; new_l <= 0; new_r <= 0;
            weight <= 0;
        end else if (audio_strobe && !ws_prev) begin
            old_l <= new_l; old_r <= new_r;
            new_l <= left; new_r <= right;
            weight <= 0;
        end else begin
            // round(65536 * 44100 / 50000000) = 58
            weight <= (weight >= 17'd65478) ? 17'd65536 : weight + 17'd58;
        end
    end

    // Time-align the signed differences, unsigned fraction and base samples.
    reg signed [16:0] dl, dr;
    reg signed [17:0] fraction;
    reg signed [15:0] base_l, base_r, base_l2, base_r2;
    reg signed [34:0] product_l, product_r;
    reg [15:0] sample_l, sample_r;
    always @(posedge clk_sys) begin
        dl <= new_l - old_l;
        dr <= new_r - old_r;
        fraction <= {1'b0, weight};
        base_l <= old_l; base_r <= old_r;
        product_l <= dl * fraction;
        product_r <= dr * fraction;
        base_l2 <= base_l; base_r2 <= base_r;
        sample_l <= base_l2 + product_l[31:16];
        sample_r <= base_r2 + product_r[31:16];
    end

    // One request per frame, near the end of the previous right slot.
    // Data is captured before the synchronized acknowledgement arrives
    // and stays constant until the following request crosses back.
    reg request = 0, ack = 0;
    reg [2:0] req_sync = 0, ack_sync = 0;
    reg [31:0] stereo_word = 0;
    always @(posedge clk_sys) begin
        req_sync <= {req_sync[1:0], request};
        if (ack != req_sync[2]) begin
            stereo_word <= run ? {sample_l, sample_r} : 32'd0;
            ack <= req_sync[2];
        end
    end

    reg [2:0] lock_sync = 0, run_sync = 0;
    reg [8:0] phase = 0;
    reg [31:0] shift = 0;
    reg requested = 0;
    assign audio_mclk = phase[0];
    wire [5:0] slot = phase[8:3];
    // Equivalent to a falling SCLK every fourth MCLK rising edge.
    wire falling_sclk = phase[2:0] == 3'd6;
    always @(posedge clk_audio) begin
        lock_sync <= {lock_sync[1:0], audio_locked};
        run_sync <= {run_sync[1:0], run};
        ack_sync <= {ack_sync[1:0], ack};
        if (!lock_sync[2]) begin
            phase <= 0;
            shift <= 0;
            requested <= 0;
            audio_dac <= 0;
            audio_lrck <= 0;
        end else begin
            phase <= phase + 1'b1;
            if (falling_sclk) begin
                audio_lrck <= slot[5];
                audio_dac <= 0;
                if (slot == 6'd59 && ack_sync[2] == request) begin
                    request <= !request;
                    requested <= 1;
                end
                if (slot == 0) begin
                    shift <= (requested && run_sync[2] && ack_sync[2] == request)
                           ? stereo_word : 32'd0;
                    requested <= 0;
                end else if (slot[4:0] >= 1 && slot[4:0] <= 16) begin
                    // LRCK leads each MSB by one SCLK. Send MSB first.
                    audio_dac <= shift[31];
                    shift <= {shift[30:0],1'b0};
                end
            end
        end
    end
endmodule
