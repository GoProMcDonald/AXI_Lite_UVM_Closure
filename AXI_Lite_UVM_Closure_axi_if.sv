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
