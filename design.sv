// =====================================
// AXI-Lite interface + SVA + Coverage
// =====================================
interface axi_if(
  input  logic clk,
  input  logic rst_n
);

  // Write address channel
  logic [31:0] awaddr;
  logic        awvalid;
  logic        awready;

  // Write data channel
  logic [31:0] wdata;
  logic  [3:0] wstrb;
  logic        wvalid;
  logic        wready;

  // Write response channel
  logic  [1:0] bresp;
  logic        bvalid;
  logic        bready;

  // Read address channel
  logic [31:0] araddr;
  logic        arvalid;
  logic        arready;

  // Read data channel
  logic [31:0] rdata;
  logic  [1:0] rresp;
  logic        rvalid;
  logic        rready;

  // 默认驱动：复位后清零 master 侧
  task automatic drive_defaults();
    awaddr  <= '0; awvalid <= 0;
    wdata   <= '0; wstrb   <= 4'hF; wvalid <= 0;
    bready  <= 0;
    araddr  <= '0; arvalid <= 0;
    rready  <= 0;
  endtask

  // ----------------- SVA -----------------
  `define DISABLE_IF disable iff(!rst_n)

  // 1) VALID 保持直到 READY
  property p_valid_stays_high(valid, ready);
    @(posedge clk) `DISABLE_IF (valid && !ready) |=> valid;
  endproperty
  a_awvalid_hold: assert property (p_valid_stays_high(awvalid, awready));
  a_wvalid_hold : assert property (p_valid_stays_high(wvalid,  wready));
  a_arvalid_hold: assert property (p_valid_stays_high(arvalid, arready));
  a_rvalid_hold : assert property (p_valid_stays_high(rvalid,  rready));
  a_bvalid_hold : assert property (p_valid_stays_high(bvalid,  bready));

  // 2) 等待握手期间，地址/数据保持稳定
  property p_stable_when_wait(valid, ready, sig);
    @(posedge clk) `DISABLE_IF (valid && !ready) |=> $stable(sig);
  endproperty
  a_awaddr_stable: assert property (p_stable_when_wait(awvalid, awready, awaddr));
  a_araddr_stable: assert property (p_stable_when_wait(arvalid, arready, araddr));
  a_wdata_stable : assert property (p_stable_when_wait(wvalid,  wready,  wdata));

  // ----------------- Functional Coverage -----------------
  covergroup cg_axi @(posedge clk);
    option.per_instance = 1;
    coverpoint awvalid iff (rst_n) { bins awv0 = {0}; bins awv1 = {1}; }
    coverpoint wvalid  iff (rst_n) { bins wv0  = {0}; bins wv1  = {1}; }
    coverpoint arvalid iff (rst_n) { bins arv0 = {0}; bins arv1 = {1}; }
    coverpoint awaddr  iff (rst_n) { bins low  = {[0:255]}; bins high = {[256:4095]}; }
    coverpoint wdata   iff (rst_n) {
      bins bin_small  = {[0:127]};
      bins bin_medium = {[128:255]};
      bins bin_large  = {[256:65535]};
    }
    cross awvalid, wvalid;
  endgroup
  cg_axi u_cg_axi = new();

endinterface : axi_if

// =====================================
// 简化的 AXI-Lite 从设备（寄存器阵列）
// - ready 恒 1，方便闭环打通
// - 写支持 WSTRB
// =====================================
module axi_lite_slave_regs(
  input  logic        clk,
  input  logic        rst_n,

  // AW
  input  logic [31:0] awaddr,
  input  logic        awvalid,
  output logic        awready,

  // W
  input  logic [31:0] wdata,
  input  logic  [3:0] wstrb,
  input  logic        wvalid,
  output logic        wready,

  // B
  output logic  [1:0] bresp,
  output logic        bvalid,
  input  logic        bready,

  // AR
  input  logic [31:0] araddr,
  input  logic        arvalid,
  output logic        arready,

  // R
  output logic [31:0] rdata,
  output logic  [1:0] rresp,
  output logic        rvalid,
  input  logic        rready
);

  // 256 x 32-bit
  logic [31:0] mem [0:255];

  // 就绪恒 1（smoke）
  assign awready = 1'b1;
  assign wready  = 1'b1;
  assign arready = 1'b1;

  // 写响应 & 写入
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      bvalid <= 1'b0; bresp <= 2'b00;
    end else begin
      if (awvalid && wvalid) begin
        if (wstrb[0]) mem[awaddr[9:2]][ 7: 0] <= wdata[ 7: 0];
        if (wstrb[1]) mem[awaddr[9:2]][15: 8] <= wdata[15: 8];
        if (wstrb[2]) mem[awaddr[9:2]][23:16] <= wdata[23:16];
        if (wstrb[3]) mem[awaddr[9:2]][31:24] <= wdata[31:24];
        bvalid <= 1'b1; bresp <= 2'b00; // OKAY
        $display("[%0t] DUT >>> set BVALID=1 (AW/W handshake)", $time);
      end 
      else if (bvalid && bready) begin
        bvalid <= 1'b0;
        $display("[%0t] DUT >>> clear BVALID (bready=1)", $time);
      end
    end
  end

  // 读通道
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rvalid <= 1'b0; rresp <= 2'b00; rdata <= '0;
    end else begin
      if (arvalid) begin
        rdata  <= mem[araddr[9:2]];
        rresp  <= 2'b00; // OKAY
        rvalid <= 1'b1;
      end else if (rvalid && rready) begin
        rvalid <= 1'b0;
      end
    end
  end

endmodule
