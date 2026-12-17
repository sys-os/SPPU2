// Offline pin-level screen-enable test. Constant Mode 7 byte $81, BG2 only.
// Independently predict each visible pixel from externally driven D and /PAWR.
module markers;
    `include "tests/fixture.svh"
    integer t,regid,on,phase0,width,lag,x,start,tests,points,slot,gate;
    reg [7:0] addr,goal,old;
    reg [14:0] expected;
    localparam [14:0] RED=15'h001f,GREEN=15'h3fef,BLUE=15'h7c00;
    task advance;
        begin
            hcld_n=first_line_hcld_n(t);
            dot_in_n=t%4>=2;
            cycle;
            if(data_oe!==0) $fatal(1,"unexpected drive at %d",t);
            t=t+1;
        end
    endtask
    task put(input [7:0] a,d);
        begin
            pa=a;data_in=d;pawr_n=0;
            repeat(3) advance;
            pawr_n=1;repeat(5) advance;
        end
    endtask
    task color_at(input [7:0] index,input [14:0] value);
        begin
            put(33,index);put(34,value[7:0]);put(34,{1'b0,value[14:8]});
        end
    endtask
    initial begin
        tests=0;points=0;vd=16'h8100;
        for(regid=0;regid<3;regid=regid+1)
        for(on=0;on<2;on=on+1)
        for(phase0=0;phase0<4;phase0=phase0+1) begin
            reset;t=0;
            put(0,143);color_at(0,RED);color_at(1,GREEN);color_at(129,BLUE);
            put(5,7);put(51,regid==2?72:64);put(44,2);put(45,2);
            addr=regid==0?51:regid==1?44:45;
            goal=on ? (regid==0?64:2) : 0;
            old=on ? 0 : (regid==0?64:2);
            put(addr,goal);put(0,15);
            start=1364+120+phase0;
            for(width=2;width<=6;width=width+1)
            for(lag=0;lag<width;lag=lag+1) begin
                while(t<start-1) advance;
                data_in=old;advance;
                pa=addr;
                for(x=0;x<36;x=x+1) begin
                    data_in=x<lag?old:goal;
                    pawr_n=x>=width;
                    // Main starts at 92, pseudo-hires sub starts at 90.
                    slot=((t-(regid==2?90:92))/4)*4+(regid==2?90:92);
                    gate=slot-(regid==0?10:8);
                    expected=(on ^ (gate>=start && gate<start+lag)) ? GREEN : RED;
                    if(regid==2 && t%4<2) expected=GREEN;
                    advance;
                    if(rgb!==expected || transparent_n!==1)
                        $fatal(1,"reg %h phase %d width %d lag %d t %d expected %h got %h",
                               addr,phase0,width,lag,t-1,expected,rgb);
                    points=points+1;
                end
                start=start+44;
                tests=tests+1;
            end
        end
        $display("PASS %0d screen write trials, %0d RGB observations",tests,points);
    end
endmodule
