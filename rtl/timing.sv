// XIN falling edges. Phase 0 begins a new OPHCT. The partner, not
// a free-running frame generator, determines each line and field end.
module timing(
    input wire xin, reset_n, pal, field, hcld_n, vcld_n, overscan, interlace,
    output reg resout0_n, resout1_n, color_clk, hblank, vblank, ped_n, burst_n, csync_n,
    output wire dot_n, tick,
    output reg [8:0] h,v,
    output reg [2:0] phase
);
    reg started, clear_h, clear_v;
    reg [1:0] divider;
    wire short_line = !pal && field && !interlace && v==240;
    wire stretch = !short_line && h>=321 && h<=327 && h[0];
    assign tick = phase==(stretch ? 4 : 3);
    assign dot_n = phase<2;
    wire [8:0] nx = clear_h ? 0 : h+1'b1;
    wire [8:0] ny = !clear_h ? v : clear_v ? 0 : v+1'b1;
    wire [8:0] first_blank = overscan ? 240 : 225;
    wire [8:0] vs = (pal ? 260 : 236) + (overscan ? 8 : 0);
    // At fixed SETINI, Visual 5C78 starts the sync zones at H300.
    // Interlaced FIELD low starts at H130 of the following line.
    // The burst suppression interval is independent of this offset.
    wire delayed = interlace && !field;
    wire [8:0] zone = ny - (delayed ? (nx<130 ? 9'd2 : 9'd1)
                                     : (nx<300 ? 9'd1 : 9'd0));
    wire equalize = interlace && zone >= vs-3 && zone < vs+6;
    wire vertical = zone >= vs && zone < vs+3;
    wire eq_pulse = (nx>=130 && nx<143) || (nx>=300 && nx<313);
    wire broad = !(nx>=274 && nx<300) && !(interlace && nx>=104 && nx<130);
    wire no_burst = ny>=vs-3 && ny<vs+7;
    always @(negedge xin or negedge reset_n) begin
        if(!reset_n) begin
            started<=0; resout0_n<=0; resout1_n<=0;
            phase<=0; h<=0; v<=0; clear_h<=0; clear_v<=0;
            divider<=0; color_clk<=0; hblank<=1; vblank<=0;
            ped_n<=1; burst_n<=1; csync_n<=1;
        end else begin
            resout1_n<=1;
            resout0_n<=resout1_n;
            started<=1;
            if(started) begin
                if(divider==2) begin divider<=0; color_clk<=!color_clk; end
                else divider<=divider+1'b1;
                if(tick) begin
                    phase<=0;
                    clear_h<=!hcld_n;
                    clear_v<=!vcld_n;
                    h<=nx; v<=ny;
                    if(nx==275) hblank<=1;
                    if(nx==2) hblank<=0;
                    vblank<=v>=first_blank;
                    if(nx==292) ped_n<=0;
                    if(nx==10) ped_n<=1;
                    if(nx==327) burst_n<=no_burst;
                    if(nx==2) burst_n<=1;
                    csync_n<=!(vertical ? broad : equalize ? eq_pulse : nx>=300 && nx<325);
                end else phase<=phase+1'b1;
            end
        end
    end
endmodule
