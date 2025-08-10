// AXI_Lite_UVM_Closure_my_pkg.sv
`include "uvm_macros.svh"
package my_pkg;
  import uvm_pkg::*;

  // ------------------------------------------------------------
  // Types
  // ------------------------------------------------------------
  typedef enum {READ, WRITE} axi_cmd_e;

  // ------------------------------------------------------------
  // 3.1 Sequence Item
  // ------------------------------------------------------------
  class axi_seq_item extends uvm_sequence_item;
    rand axi_cmd_e  cmd;
    rand bit [31:0] addr;
    rand bit [31:0] wdata;
         logic [31:0] rdata;
    rand bit [3:0]  wstrb;

    `uvm_object_utils_begin(axi_seq_item)
      `uvm_field_enum(axi_cmd_e, cmd,  UVM_ALL_ON)
      `uvm_field_int(addr,  UVM_ALL_ON)
      `uvm_field_int(wdata, UVM_ALL_ON)
      `uvm_field_int(rdata, UVM_ALL_ON | UVM_NOPRINT)
      `uvm_field_int(wstrb, UVM_ALL_ON)
    `uvm_object_utils_end

    constraint c_wstrb { wstrb inside {4'hF, 4'h1, 4'h3, 4'hC}; }

    function new(string name="axi_seq_item"); super.new(name); endfunction
  endclass

  // ------------------------------------------------------------
  // 3.2 Driver  —— 采用 negedge+阻塞赋值，电平等待不丢拍
  // ------------------------------------------------------------
  class axi_driver extends uvm_driver #(axi_seq_item);
    `uvm_component_utils(axi_driver)
    virtual axi_if vif;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db#(virtual axi_if)::get(this, "", "vif", vif))
        `uvm_fatal("NOVIF", "No virtual interface for driver")
    endfunction

    task drive_write(axi_seq_item tr);
      // 提前半拍准备信号（阻塞赋值避免 NBA 竞态）
      @(negedge vif.clk);
      vif.bready  = 0;
      vif.awaddr = tr.addr;
      vif.wdata  = tr.wdata;
      vif.wstrb  = tr.wstrb;
      vif.awvalid = 1;
      vif.wvalid  = 1;
      `uvm_info("DRV", $sformatf("SET VALID: awv=%0b wv=%0b @%0t",
          vif.awvalid, vif.wvalid, $time), UVM_LOW)
      // 让 DUT 在下个 posedge 采样 VALID=1
      @(posedge vif.clk);
      
      while (vif.bvalid == 0) @(posedge vif.clk);
      @(negedge vif.clk) vif.bready = 1;
      @(posedge vif.clk);                  // DUT 清 bvalid 的采样沿
      @(negedge vif.clk) begin
        vif.bready  = 0;
        vif.awvalid = 0;
        vif.wvalid  = 0;
      end
    endtask

    task drive_read(axi_seq_item tr);
      int cycles;
      // 提前半拍准备地址与 rready
      @(negedge vif.clk);
      vif.araddr  = tr.addr;
      vif.arvalid = 1;
      vif.rready  = 1;

      // DUT 在下个 posedge 采到 ARVALID=1
      @(posedge vif.clk);

      // 收尾拉低 ARVALID
      @(negedge vif.clk);
      vif.arvalid = 0;

      // 电平等待：直到 rvalid 为 1（不丢边沿）
      cycles = 0;
      while (!vif.rvalid && cycles < 2000) begin
        @(posedge vif.clk);
        cycles++;
      end
      if (!vif.rvalid) begin
        `uvm_fatal("DRV", $sformatf("TIMEOUT waiting RVALID @addr %h (waited %0d cycles)", tr.addr, cycles))
      end else begin
        `uvm_info("DRV", $sformatf("RVALID seen after %0d cycles", cycles), UVM_LOW)
      end

      // 取数
      tr.rdata = vif.rdata;

      // 收尾：拉低 rready
      @(negedge vif.clk);
      vif.rready = 0;
    endtask

    task run_phase(uvm_phase phase);
      axi_seq_item tr;
      forever begin
        `uvm_info("DRV", "waiting get_next_item...", UVM_LOW)
        seq_item_port.get_next_item(tr);
        `uvm_info("DRV", $sformatf("got item: cmd=%0d addr=%h", tr.cmd, tr.addr), UVM_LOW)
        if (tr.cmd == WRITE) drive_write(tr);
        else                 drive_read(tr);
        seq_item_port.item_done();
      end
    endtask
  endclass

  // ------------------------------------------------------------
  // 3.3 Monitor
  // ------------------------------------------------------------
  class axi_monitor extends uvm_monitor;
    `uvm_component_utils(axi_monitor)
    virtual axi_if vif;
    uvm_analysis_port #(axi_seq_item) ap;

    function new(string name, uvm_component parent);
      super.new(name, parent);
      ap = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db#(virtual axi_if)::get(this, "", "vif", vif))
        `uvm_fatal("NOVIF", "No virtual interface for monitor")
    endfunction

    task run_phase(uvm_phase phase);
      fork
        collect_write();
        collect_read();
      join_none
    endtask

    task collect_write();
      axi_seq_item tr;
      forever begin
        @(posedge vif.clk);
        if (vif.awvalid && vif.awready && vif.wvalid && vif.wready) begin
          tr = axi_seq_item::type_id::create("wr_tr", this);
          tr.cmd   = WRITE;
          tr.addr  = vif.awaddr;
          tr.wdata = vif.wdata;
          tr.wstrb = vif.wstrb;
          ap.write(tr);
        end
      end
    endtask

    task collect_read();
      axi_seq_item tr;
      forever begin
        @(posedge vif.clk);
        if (vif.arvalid && vif.arready) begin
          tr = axi_seq_item::type_id::create("rd_req", this);
          tr.cmd   = READ;
          tr.addr  = vif.araddr;
          tr.rdata = 'x;
          ap.write(tr);
        end
        if (vif.rvalid && vif.rready) begin
          tr = axi_seq_item::type_id::create("rd_rsp", this);
          tr.cmd   = READ;
          tr.rdata = vif.rdata;
          ap.write(tr);
        end
      end
    endtask
  endclass

  // ------------------------------------------------------------
  // 3.4 Scoreboard（黄金参考模型）
  // ------------------------------------------------------------
  class axi_scoreboard extends uvm_component;
    `uvm_component_utils(axi_scoreboard)
    uvm_analysis_imp #(axi_seq_item, axi_scoreboard) imp;

    bit [31:0] ref_mem [int unsigned];
    mailbox #(bit [31:0]) rd_addr_mbx;

    function new(string name, uvm_component parent);
      super.new(name, parent);
      imp = new("imp", this);
      rd_addr_mbx = new();
    endfunction

    // 修好 else/end 配对
    function void write(axi_seq_item tr);
      bit [31:0] newval, addr_q, exp_val;

      if (tr.cmd == WRITE) begin
        newval = ref_mem.exists(tr.addr[9:2]) ? ref_mem[tr.addr[9:2]] : '0;
        if (tr.wstrb[0]) newval[ 7: 0] = tr.wdata[ 7: 0];
        if (tr.wstrb[1]) newval[15: 8] = tr.wdata[15: 8];
        if (tr.wstrb[2]) newval[23:16] = tr.wdata[23:16];
        if (tr.wstrb[3]) newval[31:24] = tr.wdata[31:24];
        ref_mem[tr.addr[9:2]] = newval;
        `uvm_info("SCB", $sformatf("REF WRITE @%0h = %0h (WSTRB=%0h)", tr.addr, newval, tr.wstrb), UVM_MEDIUM)
      end
      else begin
        if (tr.rdata === 'x) begin
          void'(rd_addr_mbx.try_put(tr.addr)); // 读请求入队
        end
        else begin
          if (!rd_addr_mbx.try_get(addr_q)) begin
            `uvm_warning("SCB", "Read response without queued address, skipping compare")
            return;
          end
          exp_val = ref_mem.exists(addr_q[9:2]) ? ref_mem[addr_q[9:2]] : '0;
          if (tr.rdata !== exp_val)
            `uvm_error("SCB", $sformatf("READ MISMATCH @%0h: got=%0h exp=%0h", addr_q, tr.rdata, exp_val))
          else
            `uvm_info("SCB", $sformatf("READ OK @%0h = %0h", addr_q, tr.rdata), UVM_LOW)
        end
      end
    endfunction
  endclass

  // ------------------------------------------------------------
  // 3.5 Agent
  // ------------------------------------------------------------
  class axi_agent extends uvm_agent;
    `uvm_component_utils(axi_agent)
    virtual axi_if vif;
    uvm_sequencer #(axi_seq_item) sqr;
    axi_driver   drv;
    axi_monitor  mon;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db#(virtual axi_if)::get(this, "", "vif", vif))
        `uvm_fatal("NOVIF", "No virtual interface for agent")
      sqr = uvm_sequencer#(axi_seq_item)::type_id::create("sqr", this);
      drv = axi_driver::type_id::create("drv", this);
      mon = axi_monitor::type_id::create("mon", this);
      uvm_config_db#(virtual axi_if)::set(this, "drv", "vif", vif);
      uvm_config_db#(virtual axi_if)::set(this, "mon", "vif", vif);
    endfunction

    function void connect_phase(uvm_phase phase);
      drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction
  endclass

  // ------------------------------------------------------------
  // 3.6 Env
  // ------------------------------------------------------------
  class axi_env extends uvm_env;
    `uvm_component_utils(axi_env)
    axi_agent      agent;
    axi_scoreboard scb;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      agent = axi_agent     ::type_id::create("agent", this);
      scb   = axi_scoreboard::type_id::create("scb"  , this);
    endfunction

    function void connect_phase(uvm_phase phase);
      agent.mon.ap.connect(scb.imp);
    endfunction
  endclass

  // ------------------------------------------------------------
  // 3.7 Sequences
  // ------------------------------------------------------------
  class axi_smoke_seq extends uvm_sequence #(axi_seq_item);
    `uvm_object_utils(axi_smoke_seq)
    function new(string name="axi_smoke_seq"); super.new(name); endfunction

    task body();
      axi_seq_item tr;

      // wr 0x0 = A5A5_0001
      tr = axi_seq_item::type_id::create("wr0");
      start_item(tr); tr.cmd=WRITE; tr.addr='h0; tr.wdata='hA5A5_0001; tr.wstrb=4'hF; finish_item(tr);

      // rd 0x0
      tr = axi_seq_item::type_id::create("rd0");
      start_item(tr); tr.cmd=READ;  tr.addr='h0;                        finish_item(tr);

      // wr 0x4 = DEAD_BEEF
      tr = axi_seq_item::type_id::create("wr1");
      start_item(tr); tr.cmd=WRITE; tr.addr='h4; tr.wdata='hDEAD_BEEF; tr.wstrb=4'hF; finish_item(tr);

      // rd 0x4
      tr = axi_seq_item::type_id::create("rd1");
      start_item(tr); tr.cmd=READ;  tr.addr='h4;                        finish_item(tr);
    endtask
  endclass

  class axi_cov_seq extends uvm_sequence #(axi_seq_item);
    `uvm_object_utils(axi_cov_seq)
    function new(string name="axi_cov_seq"); super.new(name); endfunction

    task body();
      axi_seq_item tr;
      bit [31:0] addrs[4] = '{32'h0000_0000, 32'h0000_0004, 32'h0000_0008, 32'h0000_0010};
      bit [31:0] wvals[3] = '{32'h0000_0011, 32'h0000_00AA, 32'h0000_FF00};

      foreach (addrs[i]) begin
        foreach (wvals[k]) begin
          tr = axi_seq_item::type_id::create($sformatf("wr_%0d_%0d", i, k));
          start_item(tr);
            tr.cmd   = WRITE;
            tr.addr  = addrs[i];
            tr.wdata = wvals[k];
            tr.wstrb = (k==0)?4'h1 : (k==1)?4'h3 : 4'hF;
          finish_item(tr);
        end
        tr = axi_seq_item::type_id::create($sformatf("rd_%0d", i));
        start_item(tr);
          tr.cmd  = READ;
          tr.addr = addrs[i];
        finish_item(tr);
      end
    endtask
  endclass

  // ------------------------------------------------------------
  // 3.8 Tests
  // ------------------------------------------------------------
  class axi_base_test extends uvm_test;
    `uvm_component_utils(axi_base_test)
    axi_env m_env;

    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      m_env = axi_env::type_id::create("m_env", this);
    endfunction

    function void final_phase(uvm_phase phase);
      real cov;
      int  fd;
      cov = m_env.agent.vif.u_cg_axi.get_inst_coverage(); // 0~100
      `uvm_info("COV", $sformatf("Functional coverage (cg_axi) = %0.2f%%", cov), UVM_NONE)
      fd = $fopen("fcov.txt", "w");
      if (fd==0)begin
        `uvm_warning("COV","$fopen fcov.txt failed");
      end
      else begin
        $fdisplay(fd, "cg_axi = %0.2f%%", cov);
        $fclose(fd);
      end
    endfunction

  endclass

  class axi_smoke_test extends axi_base_test;
    `uvm_component_utils(axi_smoke_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    task run_phase(uvm_phase phase);
      axi_smoke_seq seq;
      `uvm_info("TEST", "axi_smoke_test BEGIN", UVM_LOW)
      phase.raise_objection(this);
        seq = axi_smoke_seq::type_id::create("seq");
        seq.start(m_env.agent.sqr);
      phase.drop_objection(this);
      `uvm_info("TEST", "axi_smoke_test END", UVM_LOW)
    endtask
  endclass

  class axi_cov_test extends axi_base_test;
    `uvm_component_utils(axi_cov_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    task run_phase(uvm_phase phase);
      axi_cov_seq seq;
      phase.raise_objection(this);
        seq = axi_cov_seq::type_id::create("seq");
        seq.start(m_env.agent.sqr);
      phase.drop_objection(this);
    endtask
  endclass

endpackage

          