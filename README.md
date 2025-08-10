AXI_Lite_UVM_Closure/
├─ README.md
├─ design.sv
├─ AXI_Lite_UVM_Closure_my_pkg.sv
├─ testbench.sv
├─ run.sh
└─ .gitignore

This repo is a minimal yet complete AXI-Lite verification “closure” in UVM: a synthesizable AXI-Lite slave (register file) plus an interface with SVA and a compact functional coverage model, and a UVM package that contains sequence item/driver/monitor/scoreboard/agent/env and two tests (smoke and coverage); the scoreboard is a golden reference memory that mirrors writes with WSTRB masks and checks readbacks, the interface asserts VALID-hold/stability rules and the covergroup tracks aw/ar/wvalid bins, addr/data ranges and a small cross; the driver is race-free (negedge prepare, posedge sample, level-based wait) so it works with simple DUTs; the base test prints functional coverage at final_phase and also writes fcov.txt; to run locally with VCS: bash run.sh (it compiles with -cm line+cond+branch+tgl+fsm+assert+fcover, runs +UVM_TESTNAME=axi_cov_test, writes wave dump.vcd and coverage DB simv.vdb, then calls urg to generate cov_html/summary.html), or switch to the quick smoke test by running ./simv +UVM_TESTNAME=axi_smoke_test -l sim.log -cm_dir simv.vdb -cm_name smoke; key files: design.sv (AXI interface + SVA + covergroup, DUT), AXI_Lite_UVM_Closure_my_pkg.sv (all UVM components + tests, scoreboard closure + coverage print), testbench.sv (top that binds vif, resets and run_test), run.sh (compile/run/report); artifacts to ignore are already in .gitignore.

<img width="1836" height="786" alt="image" src="https://github.com/user-attachments/assets/b72e74be-4de3-4576-9440-85bce8aa9b3e" />
<img width="1277" height="814" alt="image" src="https://github.com/user-attachments/assets/3f7c47c8-ecfc-485c-924d-95326702d704" />
