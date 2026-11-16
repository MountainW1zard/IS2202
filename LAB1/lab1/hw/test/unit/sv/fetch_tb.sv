import riscv_lib::*;
import unit_lib::*;

// Unit test for the fetch stage (Assignment 1.3).
module fetch_tb;
  logic       clk = 0;
  logic       reset = 1;
  logic       run = 0;
  logic       stall = 0;
  Redirect    redirect = '{taken: 1'b0, target: '0};
  Word        pc;
  FetchPacket fetched;
  bit         done = 0;
  int         fails = 0;

  initial while (!done) #5 clk = ~clk;

  fetch #(.BaseAddress(32'h100)) DUT
    (.clk(clk), .reset(reset), .run(run), .stall(stall), .redirect(redirect), .pc(pc), .fetched(fetched));

  task cycle;
    @(posedge clk); #1;
  endtask

  initial begin
    cycle; cycle;
    reset <= 0;
    cycle;
    check(pc == 32'h00000100, "reset: PC = BaseAddress", fails);
    check(fetched.valid == 0, "reset: nothing fetched", fails);

    // Stopped core: PC does not move, nothing is fetched
    cycle;
    check(pc == 32'h00000100 && fetched.valid == 0, "run=0: PC holds, no fetch", fails);

    // Running: one fetch per cycle, PC + 4
    run <= 1;
    cycle;
    check(fetched.pc == 32'h00000100 && fetched.valid == 1, "first fetch at BaseAddress", fails);
    check(pc == 32'h00000104, "PC advanced to +4", fails);
    cycle;
    check(fetched.pc == 32'h00000104 && fetched.valid == 1, "second fetch", fails);
    check(pc == 32'h00000108, "PC advanced to +8", fails);

    cycle;
    check(fetched.pc == 32'h00000108 && fetched.valid == 1, "third fetch", fails);
    check(pc == 32'h0000010C, "PC advanced to +12", fails);

    // Pipeline stall: PC and the IF/ID packet both hold
    stall <= 1;
    cycle;
    check(pc == 32'h0000010C, "stall: PC holds", fails);
    check(fetched.pc == 32'h00000108 && fetched.valid == 1, "stall: IF/ID packet holds", fails);
    cycle;
    check(fetched.pc == 32'h00000108 && fetched.valid == 1, "stall: still holds", fails);
    stall <= 0;
    cycle;
    check(fetched.pc == 32'h0000010C && fetched.valid == 1, "after stall: fetch continues", fails);

    // Redirect (taken branch): PC jumps, the fetch in flight is dropped
    redirect <= '{taken: 1'b1, target: 32'h00000200};
    cycle;
    redirect.taken <= 0;
    check(pc == 32'h00000200, "redirect: PC = target", fails);
    check(fetched.valid == 0, "redirect: wrong-path fetch invalid", fails);
    cycle;
    check(fetched.pc == 32'h00000200 && fetched.valid == 1, "fetch from target", fails);

    // Reset in the middle of running
    reset <= 1;
    cycle;
    reset <= 0;
    check(pc == 32'h00000100 && fetched.valid == 0, "reset again", fails);

    finish("fetch", fails);
    done = 1;
  end
endmodule
