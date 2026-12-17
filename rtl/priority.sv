// Tile pixel = {priority, palette[2:0], non-padding color bits in low byte}.
module pick_pixel(
    input wire [2:0] mode,
    input wire bg3_high, direct_enable,
    input wire [4:0] enable,
    input wire [11:0] bg1,bg2,bg3,bg4,
    input wire [8:0] obj,
    output reg [7:0] index,
    output reg [5:0] source,
    output wire direct,
    output wire [14:0] direct_color
);
    wire [2:0] p=bg1[10:8];
    wire eight=mode==3 || mode==4 || mode==7;
    assign direct=direct_enable && source[0] && eight;
    assign direct_color={index[7:6],p[2],2'b0,index[5:3],p[1],1'b0,index[2:0],p[0],1'b0};
    wire [7:0] i1=eight ? bg1[7:0] : mode==0 ? {3'b0,p,bg1[1:0]} : {1'b0,p,bg1[3:0]};
    wire [7:0] i2=mode==7 || mode==6 ? {1'b0,bg2[6:0]} :
                   mode==0 ? {3'b001,bg2[10:8],bg2[1:0]} :
                   mode==4 || mode==5 ? {3'b0,bg2[10:8],bg2[1:0]} :
                   {1'b0,bg2[10:8],bg2[3:0]};
    reg [3:0] r1,r2,r3,r4,ro,best;
    always @* begin
        // Sparse ranks leave room for the four object priorities.
        r1=bg1[11]?12:5; r2=bg2[11]?8:2; r3=0; r4=0;
        ro={obj[8:7],2'b00}+3;
        case(mode)
          0,1: begin
            r1=bg1[11]?12:9; r2=bg2[11]?11:8;
            r3=bg3_high && mode==1 && bg3[11] ? 14 : bg3[11]?6:2;
            if(mode==0) r4=bg4[11]?5:1;

            case(obj[8:7])
              0:ro=3; 1:ro=7; 2:ro=10; 3:ro=13;
            endcase
          end
          7: begin r1=4; r2=bg2[11]?8:1; ro={obj[8:7],2'b00}+2; end
          default: ;
        endcase
        best=0; source=32; index=0;
        if(enable[0] && |bg1[7:0]) begin best=r1; source=1; index=i1; end
        if(enable[1] && |bg2[7:0] && r2>best) begin best=r2; source=2; index=i2; end
        if(enable[2] && |bg3[7:0] && r3>best) begin
            best=r3; source=4; index={1'b0,mode==0,1'b0,bg3[10:8],bg3[1:0]};
        end
        if(enable[3] && |bg4[7:0] && r4>best) begin
            best=r4; source=8; index={3'b011,bg4[10:8],bg4[1:0]};
        end
        if(enable[4] && |obj[3:0] && ro>best) begin
            source=16; index={1'b1,obj[6:0]};
        end
    end
endmodule

