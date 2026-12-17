// Stock straps. Digital boundary before level translation and RGB DAC.
// All state uses falling XIN. CPU strobes must span a sample and an idle gap.
module ppu2 #(
    parameter [3:0] REVISION=3
)(
    input wire xin,reset_n,hvcmode,pal,field,hcld_n,vcld_n,dot_in_n,
    input wire over1_n,over2_n,extlatch,
    input wire [7:0] pa, data_in,vda,vdb,ext,
    input wire [2:0] color,
    input wire [1:0] prio,
    input wire [3:0] chr,
    input wire pard_n,pawr_n,
    output wire [7:0] data_out,
    output wire data_oe,
    output wire dot_n,resout0_n,resout1_n,hblank,vblank,csync_n,ped_n,burst_n,color_clk,
    output wire transparent_n,
    output wire [14:0] rgb,
    output reg [3:0] brightness
);
    wire run=reset_n && !hvcmode;
    wire [8:0] h,v;
    wire [2:0] phase;
    wire tick;
    reg [7:0] setini, mosaic, cgwsel, cgadsub;
    reg [3:0] bgmode;
    reg [11:0] scroll,operators;
    reg [2:0] scroll_latch;
    reg [4:0] tm,ts,tmw,tsw;
    reg [23:0] select_bits;
    reg [7:0] wh0,wh1,wh2,wh3;
    reg [14:0] fixed_color;
    reg forced,old_write;
    timing raster(xin,run,pal,field,hcld_n,vcld_n,setini[2],setini[0],
        resout0_n,resout1_n,color_clk,hblank,vblank,ped_n,burst_n,csync_n,dot_n,tick,h,v,phase);

    wire [2:0] mode=bgmode[2:0];
    wire hires=mode==5 || mode==6 || setini[3];
    wire [11:0] bg1,bg2,bg3,bg4;
    reg [8:0] obj;
    always @(negedge xin) if(phase==2) obj<={prio,color,chr};
    wire write=!pawr_n && pard_n;
    wire new_write=write && !old_write;
    // Follow D while MOSAIC is selected. Forward the current size on a
    // reload, but keep the registered layer enables in the pixel pipeline.
    wire mosaic_write=write && pa==8'h06;
    wire [3:0] mosaic_size=mosaic_write ? data_in[7:4] : mosaic[7:4];
    // At a Mode 7 display fetch, EXTBG uses the enable from five
    // falling edges earlier. The register accounts for the first edge.
    reg [3:0] ext_delay;
    always @(negedge xin) ext_delay<={ext_delay[2:0],setini[6]};
    tiles backgrounds(xin,run,dot_in_n,over1_n,over2_n,vda,vdb,ext,h,phase,mode,
                      mode==7 ? ext_delay[3] : setini[6],scroll,{mosaic_size,mosaic[3:0]},bg1,bg2,bg3,bg4);
    // Both the stored bound and the comparator see D throughout /PAWR.
    // A hit stays latched even if the same write later changes the bound.
    wire [7:0] left1=write && pa==8'h26 ? data_in : wh0;
    wire [7:0] right1=write && pa==8'h27 ? data_in : wh1;
    wire [7:0] left2=write && pa==8'h28 ? data_in : wh2;
    wire [7:0] right2=write && pa==8'h29 ? data_in : wh3;
    wire w1,w2;
    window_edges region1(xin,run,tick,h,left1,right1,w1);
    window_edges region2(xin,run,tick,h,left2,right2,w2);
    wire [5:0] combined;
    reg [5:0] mask,next_mask;
    window_logic windows(w1,w2,select_bits,operators,combined);
    wire main=phase==2;
    reg [4:0] tm_dot,ts_dot,tmw_dot,tsw_dot;
    always @(negedge xin) begin
        if(phase==0) begin
            next_mask<=combined;
            tmw_dot<=tmw;
        end
        if(phase==2) tsw_dot<=tsw;
        if(tick) mask<=next_mask;
    end
    wire [4:0] enable=main ? tm_dot & ~(mask[4:0]&tmw_dot) : ts_dot & ~(mask[4:0]&tsw_dot);
    wire [7:0] index;
    wire [5:0] source;
    wire direct;
    wire [14:0] direct_color;
    pick_pixel priority_mux(mode,bgmode[3],cgwsel[0],enable,bg1,bg2,bg3,bg4,
                            obj,index,source,direct,direct_color);
    // Display and CPU share CGRAM. Address selection occurs at access time.
    // Active reads follow delayed palette data even under direct color.
    reg [14:0] palette[0:255];
    // Deterministic FPGA configuration only. A console reset does not
    // erase CGRAM. No startup value is inferred for an original chip.
    initial begin : palette_init
        integer i;
        for(i=0;i<256;i=i+1) palette[i]=15'b0;
    end
    reg [7:0] cgaddr,low_byte,mdr;
    reg high_byte,h_high,v_high,latched,old_ext,old_read;
    reg [8:0] saved_h,saved_v,prior_h,prior_v;
    reg slhv_taken,status_pending;
    // INIDISP can change the owner of the current CGRAM slot.
    wire inidisp_write=write && pa==8'h00;
    wire force_request=inidisp_write ? data_in[7] : forced;
    wire outside_display=vblank || v==0 || h<21 || h>=277;
    wire cpu_window=force_request || outside_display;
    wire [7:0] address=cpu_window ? cgaddr : index;
    reg [7:0] read_addr;
    // Keep PA and the pixel selector off the asynchronous RAM address
    // path to D. Hold the pre-increment pointer throughout a read.
    wire [7:0] read_index=old_read ? read_addr : cgaddr;
    wire [14:0] display_color=palette[index];
    reg [14:0] fetched_color,returned_color;
    reg fetched_cpu,returned_cpu;
    wire [14:0] read_color=palette[read_index];
    // The last CPU slot can supply the preceding math operand for
    // the first pseudo-hires sub pixel. Both consumers see the same RAM.
    wire [14:0] palette_fetch=cpu_window ? read_color : display_color;
    wire half_start=phase==0 || phase==2;
    wire half_end=phase==1 || phase==3;
    always @(negedge xin) begin
        if(half_start) begin
            fetched_color<=palette_fetch;
            fetched_cpu<=cpu_window;
        end
        if(half_end) begin
            returned_color<=fetched_color;
            returned_cpu<=fetched_cpu;
        end
    end
    // During uninterrupted CPU ownership the pointer can be read directly.
    // Carry the previous source through the pipeline at both boundaries.
    // A CPU read cannot coincide with an INIDISP write. Use registered
    // blanking here to keep the live PA/D write decode off the read path.
    wire bypass=(forced || outside_display) && returned_cpu;
    wire [14:0] cpu_color=bypass ? read_color : returned_color;
    wire [14:0] next_return=bypass ? read_color : half_end ? fetched_color : returned_color;
    function automatic [7:0] cgbyte(input [14:0] word_in,input upper,input bit7);
        cgbyte=upper ? {bit7,word_in[14:8]} : word_in[7:0];
    endfunction
    wire read=!pard_n && pawr_n;
    wire slhv=read && pa==8'h37;
    wire new_read=read && !old_read;
    wire owned=pa==8'h3b || pa==8'h3c || pa==8'h3d || pa==8'h3f;
    assign data_oe=run && resout1_n && read && owned;
    reg [7:0] read_value;
    always @* begin
        case(pa)
          8'h3b:read_value=cgbyte(cpu_color,high_byte,mdr[7]);
          8'h3c:read_value=h_high ? {mdr[7:1],saved_h[8]} : saved_h[7:0];
          8'h3d:read_value=v_high ? {mdr[7:1],saved_v[8]} : saved_v[7:0];
          8'h3f:read_value={field,latched,mdr[5],pal,REVISION};
          default:read_value=0;
        endcase
    end
    assign data_out=old_read ? mdr : read_value;

    // A word transfer is armed on release of the second byte. The first
    // subsequent half-pixel fetch supplies the shared address. Keep the
    // CPU destination from before the pointer increment for blanking.
    reg writing_upper,word_pending;
    reg [7:0] word_pointer;
    reg [14:0] write_word;
    wire upper_write=old_write ? writing_upper : high_byte;
    wire commit_word=word_pending && half_start;
    wire [7:0] word_address=cpu_window ? word_pointer : index;
    always @(negedge xin)
        if(run && commit_word) palette[word_address]<=write_word;
    always @(negedge xin or negedge run) begin
        if(!run) begin
            writing_upper<=0;
            word_pending<=0;
        end else begin
            if(commit_word) word_pending<=0;
            if(writing_upper && !write) word_pending<=1;
            if(new_write) writing_upper<=pa==8'h22 && high_byte;
            else if(!write) writing_upper<=0;
        end
    end
    always @(negedge xin) begin
        if(new_write && pa==8'h22 && high_byte) word_pointer<=cgaddr;
        if(write && pa==8'h22 && upper_write)
            write_word<={data_in[6:0],low_byte};
    end

    always @(negedge xin or negedge run) begin
        if(!run) begin
            forced<=1; brightness<=0; setini<=0; mosaic<=0; bgmode<=0;
            scroll<=0; scroll_latch<=0; operators<=0; select_bits<=0;
            tm<=0; ts<=0; tmw<=0; tsw<=0;
            wh0<=0; wh1<=0; wh2<=0; wh3<=0;
            cgwsel<=0; cgadsub<=0; fixed_color<=0;
            high_byte<=0; low_byte<=0; cgaddr<=0; mdr<=0;
            prior_h<=0; prior_v<=0; slhv_taken<=0; status_pending<=0;
            saved_h<=0; saved_v<=0; latched<=0;
            h_high<=0; v_high<=0; old_ext<=1; old_read<=0; old_write<=0;
        end else begin
            old_read<=read; old_write<=write;
            if(inidisp_write) begin
                forced<=data_in[7]; brightness<=data_in[3:0];
            end
            // Both byte latches follow the strobe. The selector and
            // pointer still advance only once per transfer.
            if(write && pa==8'h22 && !upper_write) low_byte<=data_in;
            // CGADD data may settle after /PAWR asserts. Retain the last
            // sampled byte. Only the leading edge resets the byte selector.
            if(write && pa==8'h21) cgaddr<=data_in;
            wh0<=left1; wh1<=right1; wh2<=left2; wh3<=right2;
            // Follow D throughout these writes. A previous bus value
            // overlapping /PAWR can affect a pixel before D settles.
            if(mosaic_write) mosaic<=data_in;
            if(write && pa==8'h2c) tm<=data_in[4:0];
            if(write && pa==8'h2d) ts<=data_in[4:0];
            if(write && pa==8'h33) setini<=data_in;
            // Each HOFS strobe transfers the prior shared fine offset once.
            // Follow D for the next transfer until the last selected sample.
            if(write && (pa==8'h0d || pa==8'h0f || pa==8'h11 || pa==8'h13))
                scroll_latch<=data_in[2:0];
            if(new_write) case(pa)
              8'h05:bgmode<=data_in[3:0];
              8'h0d,8'h0f,8'h11,8'h13:begin
                case(pa)
                  8'h0d:scroll[2:0]<=scroll_latch;
                  8'h0f:scroll[5:3]<=scroll_latch;
                  8'h11:scroll[8:6]<=scroll_latch;
                  8'h13:scroll[11:9]<=scroll_latch;
                  default: ;
                endcase
              end
              8'h21:high_byte<=0;
              8'h22:begin
                if(high_byte) cgaddr<=cgaddr+1'b1;
                high_byte<=!high_byte;
              end
              8'h23:select_bits[7:0]<=data_in;
              8'h24:select_bits[15:8]<=data_in;
              8'h25:select_bits[23:16]<=data_in;
              8'h2a:operators[7:0]<=data_in;
              8'h2b:operators[11:8]<=data_in[3:0];
              8'h2e:tmw<=data_in[4:0];
              8'h2f:tsw<=data_in[4:0];
              8'h30:cgwsel<=data_in;
              8'h31:cgadsub<=data_in;
              8'h32:begin
                if(data_in[5]) fixed_color[4:0]<=data_in[4:0];
                if(data_in[6]) fixed_color[9:5]<=data_in[4:0];
                if(data_in[7]) fixed_color[14:10]<=data_in[4:0];
              end
              default: ;
            endcase
            if(new_read) read_addr<=cgaddr;
            if(new_read && data_oe) begin
                if(pa!=8'h3b) mdr<=read_value;
                case(pa)
                  8'h3b:begin
                    mdr<=cgbyte(next_return,high_byte,mdr[7]);
                    high_byte<=!high_byte;
                    if(high_byte) cgaddr<=cgaddr+1'b1;
                  end
                  8'h3c:h_high<=!h_high;
                  8'h3d:v_high<=!v_high;
                  8'h3f:begin h_high<=0; v_high<=0; end
                  default: ;
                endcase
            end
            // Byte selection advances only once. The bus itself can
            // change throughout an active-display read.
            if(read && old_read && pa==8'h3b)
                mdr<=cgbyte(next_return,!high_byte,mdr[7]);

            prior_h<=h; prior_v<=v;
            if(tick) old_ext<=extlatch;
            status_pending<=data_oe && pa==8'h3f;
            if(status_pending && !read && old_ext) latched<=0;
            if(!slhv) slhv_taken<=0;
            if(slhv && old_ext) begin
                if(new_read) latched<=1;
                if(!slhv_taken && half_start) begin
                    saved_h<=prior_h; saved_v<=prior_v;
                    slhv_taken<=1;
                end
            end
            if(tick && old_ext && !extlatch) begin
                latched<=1; saved_h<=h; saved_v<=v;
            end
        end
    end

    // Each even phase selects a new half-pixel. The enable bits, window
    // controls, subtract and halve are sampled at distinct points.
    reg [14:0] selected,first,second,left,right,operand,video;
    reg [5:0] eligible;
    reg blank_slot,blank_output;
    reg window_a,window_b,paired_window,active,backdrop,previous_bd,prior_bd,bd;
    wire color_inside=main ? window_b : paired_window;
    reg clip,prevent,math_enable,subtract,use_sub;
    wire halve=new_write && pa==8'h31 ? data_in[6] : cgadsub[6];
    wire [14:0] mixed;
    mixer arithmetic(left,right,operand,clip,prevent,math_enable,
                     subtract,halve,use_sub,bd,mixed);
    always @(negedge xin) begin
        if(phase==0 || phase==2) begin
            blank_slot<=forced;
            tm_dot<=tm; ts_dot<=ts;
            selected<=direct ? direct_color : palette_fetch;
            eligible<=source & {1'b1,index[6],4'hf};
            window_a<=mask[5];
            backdrop<=source[5];

            first<=selected; second<=first;
            active<=|(cgadsub[5:0]&eligible);
            window_b<=window_a;
            previous_bd<=backdrop; prior_bd<=previous_bd;

            subtract<=cgadsub[7];
            if(main || hires) begin
                left<=first; right<=second; operand<=fixed_color;
                if(main) paired_window<=window_b;
                clip<=color_inside ? cgwsel[7] : cgwsel[6];
                prevent<=color_inside ? cgwsel[5] : cgwsel[4];
                if(main) math_enable<=active;
                use_sub<=cgwsel[1];
                if(main) bd<=prior_bd;
            end
        end
        // Output blanking samples D7 two clocks before each displayed
        // slot. Hold through both halves of a low-resolution dot.
        if(tick || (hires && phase==1)) blank_output<=blank_slot;
        // Color math can still change between low-resolution halves.
        if(tick || phase==1) video<=mixed;
    end
    wire visible=v>0 && !vblank && (hires && phase[1] ? h>=22 && h<278 : h>=23 && h<279);
    assign rgb=run && visible && !blank_output ? video : 15'b0;
    assign transparent_n=|rgb;
endmodule


