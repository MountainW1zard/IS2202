import riscv_lib::*;
import unit_lib::*;

// Unit test for the fetch stage (Lab 1, Assignment 1.3), extended for the
// two-instruction fetch block and the stall from the pre-decode buffer of
// Lab 2, Assignment 1.3 (stall = do not fetch; every
// block fetched is taken, so the packet is never held).
// SlotValid is [0:1], so 2'b10 = slot 0 only and 2'b01 = slot 1 only, as
// the VHDL strings "10" and "01".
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

  fetch #(.BaseAddress('h100)) DUT
    (.clk(clk), .reset(reset), .run(run), .stall(stall), .redirect(redirect), .pc(pc), .fetched(fetched));

  task cycle;
    @(posedge clk); #1;
  endtask

  initial begin
    cycle; cycle;
    reset <= 0;
    cycle;
    check(pc == 32'h00000100, "reset: PC = BaseAddress", fails);
    check(fetched.valid == 2'b00, "reset: nothing fetched", fails);

    // Stopped core: PC does not move, nothing is fetched
    cycle;
    check(pc == 32'h00000100 && fetched.valid == 2'b00, "run=0: PC holds, no fetch", fails);

    // Running: one block of two instructions per cycle, PC + 8
    run <= 1;
    cycle;
    check(fetched.pc == 32'h00000100 && fetched.valid == 2'b11, "first block at BaseAddress, both slots", fails);
    check(pc == 32'h00000108, "PC advanced to the next block (+8)", fails);
    cycle;
    check(fetched.pc == 32'h00000108 && fetched.valid == 2'b11, "second block", fails);
    check(pc == 32'h00000110, "PC advanced to +16", fails);
    cycle;
    check(fetched.pc == 32'h00000110 && fetched.valid == 2'b11, "third block", fails);
    check(pc == 32'h00000118, "PC advanced to +24", fails);

    // Stall (pre-decode buffer full): no fetch, the PC holds
    stall <= 1;
    cycle;
    check(pc == 32'h00000118, "stall: PC holds", fails);
    check(fetched.valid == 2'b00, "stall: no block fetched", fails);
    cycle;
    check(pc == 32'h00000118 && fetched.valid == 2'b00, "stall: still nothing fetched", fails);
    stall <= 0;
    cycle;
    check(fetched.pc == 32'h00000118 && fetched.valid == 2'b11, "after stall: fetch continues", fails);
    check(pc == 32'h00000120, "after stall: PC advances", fails);

    // A redirect is taken even while stalled
    stall <= 1;
    redirect <= '{taken: 1'b1, target: 32'h00000180};
    cycle;
    redirect.taken <= 0;
    check(pc == 32'h00000180 && fetched.valid == 2'b00, "redirect during a stall: PC = target", fails);
    cycle;
    check(pc == 32'h00000180 && fetched.valid == 2'b00, "stall after the redirect: nothing fetched", fails);
    stall <= 0;
    cycle;
    check(fetched.pc == 32'h00000180 && fetched.valid == 2'b11, "block at the target after the stall", fails);
    check(pc == 32'h00000188, "then the next block", fails);

    // Redirect to the first word of a block: the fetch in flight is dropped
    redirect <= '{taken: 1'b1, target: 32'h00000200};
    cycle;
    redirect.taken <= 0;
    check(pc == 32'h00000200, "redirect: PC = target", fails);
    check(fetched.valid == 2'b00, "redirect: wrong-path block invalid", fails);
    cycle;
    check(fetched.pc == 32'h00000200 && fetched.valid == 2'b11, "block at the target, both slots", fails);
    check(pc == 32'h00000208, "then the next block", fails);

    // Redirect to the second word of a block: only slot 1 is valid, and
    // the following block is aligned again
    redirect <= '{taken: 1'b1, target: 32'h00000304};
    cycle;
    redirect.taken <= 0;
    check(pc == 32'h00000304, "redirect to an odd word: PC = target", fails);
    check(fetched.valid == 2'b00, "redirect to an odd word: wrong-path block invalid", fails);
    cycle;
    check(fetched.pc == 32'h00000300 && fetched.valid == 2'b01, "odd target: block address, slot 1 only", fails);
    check(pc == 32'h00000308, "odd target: next block is aligned", fails);
    cycle;
    check(fetched.pc == 32'h00000308 && fetched.valid == 2'b11, "aligned block after the odd target", fails);

    // A stall at an odd target keeps slot 0 invalid
    redirect <= '{taken: 1'b1, target: 32'h00000404};
    cycle;
    redirect.taken <= 0;
    stall <= 1;
    cycle;
    check(pc == 32'h00000404 && fetched.valid == 2'b00, "stall right after a redirect", fails);
    stall <= 0;
    cycle;
    check(fetched.pc == 32'h00000400 && fetched.valid == 2'b01, "odd target after a stall: slot 1 only", fails);

    // Reset in the middle of running
    reset <= 1;
    cycle;
    reset <= 0;
    check(pc == 32'h00000100 && fetched.valid == 2'b00, "reset again", fails);

    finish("fetch", fails);
    done = 1;
  end
endmodule
