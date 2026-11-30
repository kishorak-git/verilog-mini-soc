module cpu_soc_adapter (
    input req,
    input we,
    input [31:0] addr,
    input [31:0] store_data,
    input [1:0] size,
    input unsigned_load,
    input [31:0] bus_rdata,
    output reg [31:0] load_data,
    output fault,
    output [15:0] bus_addr,
    output bus_we,
    output bus_re,
    output reg [31:0] bus_wdata,
    output reg [3:0] bus_be
);
    wire misaligned = (size == 2'd1 && addr[0]) ||
                      (size == 2'd2 && addr[1:0] != 2'b00);

    assign fault = (addr[31:16] != 16'd0) || misaligned || (size == 2'd3);
    assign bus_addr = {addr[15:2], 2'b00};
    assign bus_we = req && we && !fault;
    assign bus_re = req && !we && !fault;

    always @* begin
        bus_wdata = 32'd0;
        bus_be = 4'b0000;

        if (req && we && !fault) begin
            case (size)
                2'd0: begin
                    bus_wdata = store_data << {addr[1:0], 3'b000};
                    bus_be = 4'b0001 << addr[1:0];
                end
                2'd1: begin
                    bus_wdata = addr[1] ? (store_data << 16) : store_data;
                    bus_be = addr[1] ? 4'b1100 : 4'b0011;
                end
                2'd2: begin
                    bus_wdata = store_data;
                    bus_be = 4'b1111;
                end
                default: begin
                    bus_wdata = 32'd0;
                    bus_be = 4'b0000;
                end
            endcase
        end
    end

    reg [7:0] selected_byte;
    reg [15:0] selected_half;
    always @* begin
        case (addr[1:0])
            2'd0: selected_byte = bus_rdata[7:0];
            2'd1: selected_byte = bus_rdata[15:8];
            2'd2: selected_byte = bus_rdata[23:16];
            default: selected_byte = bus_rdata[31:24];
        endcase

        selected_half = addr[1] ? bus_rdata[31:16] : bus_rdata[15:0];
        case (size)
            2'd0: load_data = unsigned_load ?
                              {24'd0, selected_byte} :
                              {{24{selected_byte[7]}}, selected_byte};
            2'd1: load_data = unsigned_load ?
                              {16'd0, selected_half} :
                              {{16{selected_half[15]}}, selected_half};
            2'd2: load_data = bus_rdata;
            default: load_data = 32'd0;
        endcase
    end
endmodule
