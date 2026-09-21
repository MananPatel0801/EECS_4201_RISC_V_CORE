# Stage 1 - Logic Holes Checklist

Every hole is marked in the source with `LH<n>???`. Search with: `grep -rn "LH[0-9]" code/`

| LH | File | What must be filled in | Owner | Status |
|----|------|------------------------|-------|--------|
| LH1 | `code/rv_core.sv` | Next-PC selection into `f_pc` and the `jump_branch_i` input of `fetch` | | TODO |
| LH2 | `code/decode.sv` | `rs1_o`, `rs2_o` source register assignment | | TODO |
| LH3 | `code/igen.sv` | Immediate generation for I / I-load / JALR / S / B / U (LUI, AUIPC) / J | | TODO |
| LH4 | `code/control.sv` | `pcsel`, `rs1sel`, `rs2sel`, `regwren`, `wbsel`, `alusel` per opcode | | TODO |
| LH5 | `code/rv_core.sv` | ALU operand muxes: `alu_A`, `mux_B`, `alu_B` | | TODO |
| LH6 | `code/execute.sv` | `brtaken_o` for all 6 branches, and all ALU operations | | TODO |
| LH7 | `code/writeback.sv` | Write-back data mux driven by `wbsel` | | TODO |

## Definition of done (Stage 1)
- `make compile-tb WARN=1 -C verif/` builds with no errors, warnings reviewed
- `make run -C verif/ TEST_DIR=insn-bmarks` : all pass
- `make run -C verif/ TEST_DIR=sample-bmarks` : all pass
- Own unit testbenches for `igen`, `alu`, `control`, `decode` written in `verif/`
- Tag the commit: `git tag stage1-done`
