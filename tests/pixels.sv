module pixels;
    `include "tests/fixture.svh"
    integer fd,image,i,line,dot,p,m,layer,fine,palette_entry,checked=0;
    reg [15:0] words[0:339];
    reg [14:0] even[0:339],odd[0:339];
    task write_reg(input [7:0] a,d);
        begin
            pa=a; data_in=d; pawr_n=0; cycle;
            pawr_n=1; cycle;
        end
    endtask
    task configure;
        begin
            write_reg(5,m);
            write_reg(13+2*layer,fine);
            write_reg(13+2*layer,0);
            write_reg(44,1<<layer);
            write_reg(45,1<<layer);
            write_reg(0,15);
        end
    endtask
    initial begin
        fd=$fopen("build/stimulus.txt","r");
        image=$fopen("build/coast.ppm","w");
        if(!fd || !image) $fatal(1,"unable to open test files");
        $fdisplay(image,"P3\n256 112\n31");
        // Every configuration is written while the previous line is blank.
        for(line=0;line<240;line=line+1) begin
            // 128 layer trials, then a separate 112-line Mode 3 picture.
            if(line%128==0) begin
                reset; cycle;
                write_reg(33,0);
                for(i=0;i<256;i=i+1) begin
                    if($fscanf(fd,"%d",palette_entry)!=1) $fatal(1,"missing palette entry");
                    write_reg(34,palette_entry[7:0]); write_reg(34,palette_entry[15:8]);
                end
            end
            if($fscanf(fd,"%d %d %d",m,layer,fine)!=3) $fatal;
            for(i=0;i<340;i=i+1)
                if($fscanf(fd,"%h %h %h",words[i],even[i],odd[i])!=3) $fatal;
            if(line%128==0) repeat(4*282-1026) cycle;
            configure;
            repeat(1356-4*285) cycle;
            hcld_n=0; repeat(4) cycle;
            hcld_n=1; repeat(4) cycle;
            for(dot=0;dot<282;dot=dot+1) begin
                vd=words[dot];
                for(p=0;p<4;p=p+1) begin
                    dot_in_n=p>=2;
                    if(p==0 && dot>=23 && dot<279) begin
                        if(rgb!==odd[dot-23]) $fatal(1,"main m%0d layer%0d fine%0d x%0d expected %h got %h",m,layer,fine,dot-23,odd[dot-23],rgb);
                        if(line>=128) $fdisplay(image,"%0d %0d %0d",rgb[4:0],rgb[9:5],rgb[14:10]);
                        checked=checked+1;
                    end
                    if(m>=5 && p==2 && dot>=22 && dot<278) begin
                        if(rgb!==even[dot-22]) $fatal(1,"sub m%0d layer%0d fine%0d x%0d expected %h got %h",m,layer,fine,dot-22,even[dot-22],rgb);
                        checked=checked+1;
                    end
                    cycle;
                end
            end
        end
        $fclose(fd);
        $fclose(image);
        if(checked!=67584) $fatal(1,"wrong observation count");
        $display("PASS %0d RGB samples across modes 0-6. Wrote build/coast.ppm",checked);
    end
endmodule
