module Ks48add (
    input  [47:0] a,
    input  [47:0] b,
    output [47:0] sum,
    output        co
);
    CSLA #(.W(48), .BLK(4)) u_csla (
        .a   (a),
        .b   (b),
        .sum (sum),
        .co  (co)
    );

endmodule
