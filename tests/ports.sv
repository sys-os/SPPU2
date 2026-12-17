module ports;
    `include "tests/fixture.svh"
    integer i;
    reg [7:0] temp;
    task write_reg(input [7:0] a,d);
        begin
            pa=a; data_in=d; pawr_n=0;
            repeat(3) begin cycle; if(data_oe) $fatal(1,"write contention"); end
            pawr_n=1; cycle;
        end
    endtask
    task read_reg(input [7:0] a,expected,mask);
        begin
            pa=a; pard_n=0;
            repeat(3) begin
                cycle;
                if(!data_oe || ((data_out^expected)&mask)!==0)
                    $fatal(1,"read %h expected %h mask %h got %h",a,expected,mask,data_out);
            end
            pard_n=1; #1;
            if(data_oe!==0) $fatal(1,"late release");
            cycle;
        end
    endtask
    initial begin
        reset; cycle;
        for(i=0;i<256;i=i+1) begin
            pa=i; pard_n=0; #1;
            if(data_oe!==(i==59 || i==60 || i==61 || i==63)) $fatal(1,"decode %h",pa);
            pawr_n=0; #1; if(data_oe!==0) $fatal(1,"both strobes");
            pard_n=1; #1; if(data_oe!==0) $fatal(1,"write");
            pawr_n=1;
        end
        write_reg(33,255);
        write_reg(34,8'hce); write_reg(34,8'hfe);
        write_reg(34,8'h35); write_reg(34,8'h92);
        write_reg(33,255);
        read_reg(59,8'hce,255); read_reg(59,8'hfe,255);
        read_reg(59,8'h35,255); read_reg(59,8'h12,255);
        write_reg(33,255); write_reg(34,123); write_reg(33,255);
        read_reg(59,8'hce,255);
        pal=1; field=1;
        while(dut.phase!=1) cycle;
        extlatch=0; cycle; extlatch=1; cycle;
        if(dut.latched!==0) $fatal(1,"external pulse between dots");
        temp=dut.h[7:0];
        extlatch=0; cycle;
        read_reg(60,temp,255); read_reg(60,temp&254,255);
        read_reg(63,8'hd3,8'hdf); read_reg(63,8'hd3,8'hdf);
        extlatch=1; repeat(4) cycle;
        read_reg(63,8'hd3,8'hdf); read_reg(63,8'h93,8'hdf);
        while(dut.phase!=2) cycle;
        temp=dut.h[7:0];
        pa=55; pard_n=0; cycle; if(data_oe) $fatal;
        pard_n=1; cycle; read_reg(60,temp,255);
        read_reg(63,8'hd3,8'hdf); read_reg(60,temp,255);
        read_reg(61,0,255); read_reg(61,0,255);
        pa=63; pard_n=0; hvcmode=1; cycle;
        if({data_oe,resout0_n,resout1_n,rgb}!==0) $fatal(1,"reset");
        $display("PASS CPU decode, held strobes, turnaround, CGRAM wrap, MDR and HV latches");
    end
endmodule

module windows;
    reg [7:0] x,a,b,c,d;
    reg [3:0] s;
    reg [1:0] op;
    wire [5:0] mask;
    window_mask dut(x,a,b,c,d,{6{s}},{6{op}},mask);
    integer i,j;
    reg one,two,expected;
    initial begin
        for(i=0;i<256;i=i+1) begin
            {op,s}=i[5:0];
            a=i[6]?200:10; b=126; c=100; d=i[7]?40:255;
            for(j=0;j<256;j=j+1) begin
                x=j; #1;
                one=(x>=a && x<=b)!=s[0]; two=(x>=c && x<=d)!=s[2];
                case({s[3],s[1]})
                    0:expected=0;
                    1:expected=one;
                    2:expected=two;
                    3:case(op)
                      0:expected=one||two;
                      1:expected=one&&two;
                      2:expected=one!=two;
                      3:expected=one==two;
                    endcase
                endcase
                if(mask!=={6{expected}}) $fatal(1,"window %d x=%d",i,j);
            end
        end
        $display("PASS 65536 window configurations/positions");
    end
endmodule
