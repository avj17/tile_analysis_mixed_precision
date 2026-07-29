module spatial_adder_tree(input wire signed[23:0] p0,//we used signed here bcz the o/p of prev stage(mac lane) is signed...
                          input wire signed[23:0] p1,
                          input wire signed[23:0] p2,//we can also write input signed p2 , exactly same both aare...
                          input wire signed[23:0] p3,
                          input wire signed[23:0] p4,
                          input wire signed[23:0] p5,
                          input wire signed[23:0] p6,
                          input wire signed[23:0] p7,
                          input wire signed[23:0] p8,
                          input wire signed[23:0] p9,
                          input wire signed[23:0] p10,
                          input wire signed[23:0] p11,
                          input wire signed[23:0] p12,
                          input wire signed[23:0] p13,
                          input wire signed[23:0] p14,
                          input wire signed[23:0] p15,
                          output wire signed [27:0] tree_sum);


    wire signed [24:0] l1_0,l1_1,l1_2,l1_3,l1_4,l1_5,l1_6,l1_7;
    assign l1_0 = p0 + p1;
    assign l1_1 = p2 + p3;
    assign l1_2 = p4 + p5;
    assign l1_3 = p6 + p7;
    assign l1_4 = p8 + p9;
    assign l1_5 = p10 + p11;
    assign l1_6 = p12 + p13;
    assign l1_7 = p14 + p15;

    wire signed [25:0] l2_0,l2_1,l2_2,l2_3;
    assign l2_0 = l1_0 + l1_1;
    assign l2_1 = l1_2 + l1_3;
    assign l2_2 = l1_4 + l1_5;
    assign l2_3 = l1_6 + l1_7;

    wire signed [26:0] l3_0,l3_1;
    assign l3_0 = l2_0 + l2_1;
    assign l3_1 = l2_2 + l2_3;

    assign tree_sum = l3_0 + l3_1;

endmodule
