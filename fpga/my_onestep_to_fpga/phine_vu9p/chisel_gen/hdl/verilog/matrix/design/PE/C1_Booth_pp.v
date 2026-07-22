module booth_pp_generator #(
  parameter WIDTH = 12
)(
  input  [WIDTH-1:0] i_a_in,
  input  [2:0]       i_code_in,
  output [WIDTH:0]   o_pp_out,
  output             o_neg_sig
);
  wire [WIDTH:0] mag_one = {i_a_in[WIDTH-1], i_a_in};
  wire [WIDTH:0] mag_two = {i_a_in, 1'b0};

  wire code_neg  = i_code_in[2] & ~(&i_code_in);
  wire code_two  = (~i_code_in[2] &  i_code_in[1] &  i_code_in[0]) |
                   ( i_code_in[2] & ~i_code_in[1] & ~i_code_in[0]);
  wire code_one  = (~i_code_in[2] & ~i_code_in[1] &  i_code_in[0]) |
                   (~i_code_in[2] &  i_code_in[1] & ~i_code_in[0]) |
                   ( i_code_in[2] & ~i_code_in[1] &  i_code_in[0]) |
                   ( i_code_in[2] &  i_code_in[1] & ~i_code_in[0]);

  wire [WIDTH:0] pp_base = code_two ? mag_two :
                           code_one ? mag_one :
                           { (WIDTH+1){1'b0} };

  assign o_pp_out = code_neg ? ~pp_base : pp_base;
  assign o_neg_sig = code_neg;

endmodule
