reg xin=1,reset_n=1,hvcmode=0,pal=0,field=0,hcld_n=1,vcld_n=1,dot_in_n=1;
reg over1_n=1,over2_n=1,extlatch=1,pard_n=1,pawr_n=1;
reg [7:0] pa=0,data_in=0;
reg [15:0] vd=0;
reg [8:0] obj=0;
reg split_ext=0;
reg [7:0] ext_input=0;
wire [7:0] vda=vd[7:0],vdb=vd[15:8],ext=split_ext ? ext_input : vdb,data_out;
wire [2:0] color=obj[6:4];
wire [1:0] prio=obj[8:7];
wire [3:0] chr=obj[3:0],brightness;
wire data_oe,dot_n,resout0_n,resout1_n,hblank,vblank,csync_n,ped_n,burst_n,color_clk,transparent_n;
wire [14:0] rgb;
ppu2 dut(.*);
task cycle;
    begin #2; xin=0; #2; xin=1; #1; end
endtask
task reset;
    begin reset_n=0; repeat(4) cycle; reset_n=1; end
endtask
// For tests counting the first falling edge after reset as zero. Visual
// 5C77 drives /HCLD low after edges 1357..1360, sampled one edge later.
function automatic first_line_hcld_n(input integer edge_no);
    first_line_hcld_n=!(edge_no>=1358 && edge_no<1362);
endfunction
