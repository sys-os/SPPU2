module mixer(
    input wire [14:0] a, previous, fixed_color,
    input wire clip, prevent, math_enable, subtract, halve, use_sub, previous_backdrop,
    output wire [14:0] result
);
    wire active = math_enable && !prevent;
    wire half_result = active && !clip && halve && !(use_sub && previous_backdrop);
    wire [14:0] left = clip ? 0 : a;
    wire [14:0] right = !active ? 0 : use_sub && !previous_backdrop ? previous : fixed_color;
    for(genvar c=0;c<3;c=c+1) begin: channel
        wire [5:0] x = {1'b0,left[c*5+:5]};
        wire [5:0] y = {1'b0,right[c*5+:5]};
        wire [5:0] z = subtract ? ((x<y) ? 6'd0 : x-y) : x+y;
        assign result[c*5+:5] = half_result ? z[5:1] : z[5] ? 5'd31 : z[4:0];
    end
endmodule

module window_mask(
    input wire [7:0] x, left1,right1,left2,right2,
    input wire [23:0] select_bits,
    input wire [11:0] operators,
    output wire [5:0] mask
);
    wire inside1 = x>=left1 && x<=right1;
    wire inside2 = x>=left2 && x<=right2;
    window_logic combine(inside1,inside2,select_bits,operators,mask);
endmodule

module window_logic(
    input wire inside1,inside2,
    input wire [23:0] select_bits,
    input wire [11:0] operators,
    output wire [5:0] mask
);
    for(genvar k=0;k<6;k=k+1) begin: layer
        wire [3:0] s=select_bits[4*k+:4];
        wire a=inside1^s[0], b=inside2^s[2];
        wire [1:0] op=operators[2*k+:2];
        assign mask[k]=!s[1] ? s[3] && b : !s[3] ? a :
                       op==0 ? a|b : op==1 ? a&b : (a^b^op[0]);
    end
endmodule

// A comparison sticks for the rest of the line, even if the CPU changes
// the register. A prior right edge inhibits reopening. Equal edges expose
// one dot.
module window_edges(
    input wire xin,reset_n,tick,
    input wire [8:0] h,
    input wire [7:0] left_edge,right_edge,
    output reg delayed
);
    reg active,right_seen;
    wire [7:0] x=h[7:0]-8'd18;
    always @(negedge xin or negedge reset_n) begin
        if(!reset_n) begin
            active<=0; right_seen<=0; delayed<=0;
        end else if(tick) begin
            delayed<=active;
            if(h==15) begin
                active<=0; right_seen<=0;
            end else if(h>=18 && h<=273) begin
                active<=!right_seen && (active || x==left_edge);
                if(x==right_edge) right_seen<=1;
            end else if(right_seen) active<=0;
        end
    end
endmodule
