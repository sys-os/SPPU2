// Group bus words into twelve parallel bytes. Bit 7 leaves each lane first.
// In hires PPU1 already fetches the two halves in display order.
module plane_load(
    input wire [127:0] row,
    input wire [2:0] mode,
    output wire [95:0] planes,
    output wire [15:0] attrs
);
    wire [15:0] w[0:7];
    for(genvar j=0;j<8;j=j+1) assign w[j]=row[16*j+:16];
    wire [4:0] a0=w[0][14:10],a1=w[1][14:10],a2=w[2][14:10],a3=w[3][14:10];
    wire [4:0] bg1=mode==0 ? a3 : mode==1 ? a2 : a1;
    wire [4:0] bg2=mode==0 ? a2 : mode==1 ? a1 : a0;
    wire [4:0] bg3=mode==0 ? a1 : a0;
    assign attrs={a0[3:0],bg3[3:0],bg2[3:0],bg1[3:0]};

    function automatic [15:0] pair(input [15:0] word_in,input flip);
        integer i;
        for(i=0;i<16;i=i+1) pair[i]=flip ? word_in[i^7] : word_in[i];
    endfunction
    // Unused pairs read high at load on the diagnostic stream.
    assign planes[15:0]=pair(mode==0 ? w[7] : mode<=2 ? w[6] : w[4],bg1[4]);
    assign planes[31:16]=pair(mode==0 ? 16'hffff : mode<=2 ? w[7] : w[5],bg1[4]);
    assign planes[47:32]=mode>=3 ? pair(w[6],bg1[4]) :
                         pair(mode==0 ? w[5] : mode==1 ? w[3] : 16'hffff,bg3[4]);
    assign planes[63:48]=mode>=3 ? pair(w[7],bg1[4]) :
                         mode==0 ? pair(w[4],a0[4]) : 16'hffff;
    assign planes[79:64]=pair(mode==0 ? w[6] : mode<=2 ? w[4] :
                              mode==4 ? w[3] : mode>=6 ? 16'hffff : w[2],bg2[4]);
    assign planes[95:80]=pair(mode==1 || mode==2 ? w[5] :
                              mode==3 || mode==5 ? w[3] : 16'hffff,bg2[4]);
endmodule

module plane_pixels(
    input wire [11:0] bits_out,
    input wire [15:0] attrs,
    input wire [2:0] mode,
    output wire [11:0] bg1,bg2,bg3,bg4
);
    assign bg1={attrs[3:0],bits_out[7:0] &
        (mode==0 ? 8'h03 : mode==3 || mode==4 ? 8'hff : 8'h0f)};
    assign bg2={attrs[7:4],4'b0,bits_out[11:8] &
        (mode>=6 ? 4'h0 : mode==0 || mode>=4 ? 4'h3 : 4'hf)};
    assign bg3={attrs[11:8],6'b0,mode<=1 ? bits_out[5:4] : 2'b0};
    assign bg4={attrs[15:12],6'b0,mode==0 ? bits_out[7:6] : 2'b0};
endmodule

module tiles(
    input wire xin,reset_n,dot_in_n,over1_n,over2_n,
    input wire [7:0] vda,vdb,ext,
    input wire [8:0] h,
    input wire [2:0] phase,mode,
    input wire extbg,
    input wire [11:0] scroll,
    input wire [7:0] mosaic,
    output wire [11:0] bg1,bg2,bg3,bg4
);
    reg [127:0] capture, ready, prior;
    reg [7:0] m7a,m7b,m7c,ex_a,ex_b,ex_c,m7_out,ex_out;
    reg [1:0] over_a,over_b,over_c,over_out;
    // In Mode 7 the EXT byte is current on both slots. Its overrange
    // qualifier changes between the sub fetch and the main fetch.
    wire [2:0] slot=h[2:0]-3'd3;
    reg [3:0] repeat_count;
    reg [11:0] held[0:3];
    wire [11:0] current[0:3],shown[0:3];
    wire sampled=phase==0 && !dot_in_n;
    always @(negedge xin) begin
        if(sampled) begin
            // Force blank does not stop these latches.
            if(mode!=7) capture[slot*16+:16]<={vdb,vda};
            if(slot==0) begin prior<=ready; ready<=capture; end

            m7c<=m7b; ex_c<=ex_b; over_c<=over_b;
            m7a<=vdb; m7b<=m7a;
            ex_a<=ext; ex_b<=ex_a;
            over_a<={over2_n,over1_n}; over_b<=over_a;
        end
        if(phase==3) begin m7_out<=m7c; ex_out<=ex_c; over_out<=over_c; end
    end
    // Shared horizontal count. Load once ahead of the first displayed dot,
    // then only at terminal count. Enable bits never stop the counter.
    // At sub fetch T the register contains the enable from T-1. e2..e6
    // are successively older samples. Represent clock gating with enables
    // on XIN, including the early main-slot capture seen in Mode 7.
    reg reload;
    reg [3:0] e2,e3,e4,e5,e6,advance,enable_main;
    // A brief opening of the Mode 7 mosaic gate can expose a new pixel
    // even if the earlier two samples would have kept the group.
    wire [3:0] reopen={2'b0, e3[1:0] & ~e4[1:0] & {2{mode==7}}};
    wire [3:0] hold_sub=e5 & e6 & ~reopen & {4{!reload}};
    always @(negedge xin) begin
        e2<=mosaic[3:0]; e3<=e2; e4<=e3; e5<=e4; e6<=e5;
        if(phase==0) begin
            advance<=mosaic[3:0] & ~e2 & {4{repeat_count!=0}};
            enable_main<=e3;
        end
        if(!reset_n) begin repeat_count<=0; reload<=1; end
        else if(phase==1) begin
            reload<=h<=20 || repeat_count==0;
            repeat_count<=h<=20 || repeat_count==0 ? mosaic[7:4] : repeat_count-1'b1;
        end
    end
    // Two stages share the BG2 latch gate. At the sub fetch T the first
    // opening depends on T-6/T-5 and the group boundary. A second opening
    // depends on T-4/T-3. Each transfers the prior qualifier to the output.
    reg ext_in_range,held_range,range_main;
    wire open_first=reload || !e6[1] || !e5[1];
    wire open_second=!e4[1] || !e3[1];
    wire first_in=open_first ? over_out[1] : ext_in_range;
    wire first_out=open_first ? ext_in_range : held_range;
    wire second_in=open_second ? over_out[1] : first_in;
    wire second_out=open_second ? first_in : first_out;
    // A gate closing between half dots can expose the next stage early.
    wire range_sub=e3[1] && !e4[1] ? first_in : first_out;
    wire close_early=mosaic[1] && !e2[1] && repeat_count!=0;
    always @(negedge xin) if(phase==0) begin
        ext_in_range<=second_in;
        held_range<=second_out;
        range_main<=close_early ? second_in : second_out;
    end
    // Mosaic samples the delayed SETINI gate with the EXT byte. Even
    // width one can hold the sub slot's gate across the main slot.
    reg held_ext;
    always @(negedge xin) if(phase==0 && !hold_sub[1]) held_ext<=extbg;
    wire use_held_ext=phase[1] ? enable_main[1] : hold_sub[1];
    wire show_ext=(use_held_ext ? held_ext : extbg) && (phase[1] ? range_main : range_sub);
    // Sample the fine scroll before the next load decision. Each offset
    // changes the load pulse, never the bit already in the output latch.
    reg [11:0] fine_a,fine_b;
    wire [2:0] position=h[2:0]-3'd4;
    wire [3:0] load;
    reg [15:0] attrs;
    wire [15:0] next_attrs;
    wire [95:0] planes;
    wire [11:0] bits_out,decoded[0:3];
    wire hires=mode==5 || mode==6;
    // At slot zero the new row has already advanced from ready to prior.
    plane_load unpack_row(slot<=1 ? prior : ready,mode,planes,next_attrs);
    always @(negedge xin) if(phase==0) begin
        fine_a<=scroll;
        fine_b<=fine_a;
    end
    for(genvar k=0;k<4;k=k+1) begin: pulses
        wire [2:0] fine=fine_b[3*k+:3];
        assign load[k]=phase==3 && position==(3'd0-fine);
        always @(negedge xin) if(load[k]) attrs[k*4+:4]<=next_attrs[k*4+:4];
    end
    for(genvar j=0;j<12;j=j+1) begin: lanes
        reg [7:0] data;
        wire take=j<4 ? load[0] : j>=8 ? load[1] :
                  mode>=2 ? load[0] : j<6 ? load[2] : load[3];
        wire tail;
        if(j<4) assign tail=bits_out[j+4];
        else if(j==8 || j==9) assign tail=bits_out[j+2];
        else assign tail=1'b0;
        always @(negedge xin) begin
            if(!reset_n) data<=0;
            else if(take) data<=planes[8*j+:8];
            else if(phase==3 || (hires && phase==1)) data<={data[6:0],tail};
        end
        assign bits_out[j]=data[7];
    end
    plane_pixels unpack_pixel(bits_out,attrs,mode,decoded[0],decoded[1],decoded[2],decoded[3]);

    for(genvar k=0;k<4;k=k+1) begin: layers
        if(k==0)
            assign current[k]=mode==7 ? {4'b0,over_out[0] ? m7_out : 8'b0} : decoded[k];
        else if(k==1)
            assign current[k]=mode>=6 ? {ex_out[7],4'b0,
                (mode==7 || (extbg && over_out[1])) ? ex_out[6:0] : 7'b0} : decoded[k];
        else assign current[k]=decoded[k];
        // The sub slot can still show the old value while the main
        // slot admits the current one. Keep that value for the next dot.
        wire capture_main=mode==7 && k<2 && !e3[k];
        always @(negedge xin) if(phase==0 && (!hold_sub[k] || capture_main)) held[k]<=current[k];
        wire [11:0] ahead=k==0 ? {4'b0,over_c[0] ? m7c : 8'b0} :
                                  {ex_c[7],4'b0,ex_c[6:0]};
        assign shown[k]=phase[1] ?
            (mode==7 && k<2 && advance[k] ? ahead :
                enable_main[k] ? held[k] : current[k]) :
            (hold_sub[k] ? held[k] : current[k]);
    end
    assign bg1=shown[0];
    assign bg2=mode==7 && !show_ext ? {shown[1][11],11'b0} : shown[1];
    assign bg3=shown[2];
    assign bg4=shown[3];
endmodule
