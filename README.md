# SPPU2

A work-in-progress FPGA replacement for the S-PPU2 graphics chip in the SNES and Super Famicom.

This started off as an experiment to see if you could fix an SNES with a dead PPU2 without having to pull one from another console.

![A lighthouse at sunset, rendered by the S-PPU2 simulation](tests/coast.png)

*A little Mode 3 scene from the simulation.*

The original PPU1 handles sprites and tile fetches with the [SystemVerilog core](rtl/ppu2.sv) putting the layers together. Fixing the window edges and Mode 7 mosaic cut RGB mismatches against [Visual 5C78](https://www.qmtpro.com/~nes/chipimages/visual5c78/) by about 98% in one set of rendering tests. The fine scroll tests all pass now too. All four backgrounds share a latch so reading the bus too early on one write could shift the *next* background by a few pixels. The core synthesizes for the Lattice ECP5 but so far it’s only run in simulation. There’s still some timing and tile decoding to sort out and no drop-in board yet to test the analog output in a real SNES.

One thing to watch out for in Visual 5C78 is the TST6 tile decoder connection (nodes `8149` and `8202`). The wire under the yellow arrow goes left in the tracing but appears to go right in the die photo, just like in five neighboring cells. After a change to the simulator’s clock update order, TST6 was the only bit still failing the all-ones test. With that wire routed to the right in a local copy, all 320 samples passed.

![The marked TST6 wire runs left in the tracing. A bright strip extends to the right in the die photo.](tests/tst6.png)

*Cropped and highlighted from [SCSR’s original metal-2 tracing](https://github.com/SCSR-is-too-short-username/snes-ppu-docs/blob/70693e33c5e734f8b86e4254738d1d72620cba34/5c78/layers/5c78-metal2.png "Metal-2 via at (9721, 13430), gates t26490 and t53698") and [John McMaster’s die photo](https://commons.wikimedia.org/wiki/File:Nintendo_s-ppu2-b-5c78-03_mcmaster_mz_ns20x.jpg "5C78-03 near (10459, 14142)") ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)).*

With Python 3 and [Icarus Verilog](https://steveicarus.github.io/iverilog/) installed, this runs the included tests and renders the lighthouse scene to `build/coast.ppm`. No ROM needed.

```sh
python test.py
```

Thanks to [SCSR](https://github.com/SCSR-is-too-short-username/snes-ppu-docs) for documenting the PPUs, [Quietust](https://www.qmtpro.com/~nes/chipimages/visual5c78/) for hosting the simulation, and srg320 and everyone who’s worked on the [MiSTer SNES core](https://github.com/MiSTer-devel/SNES_MiSTer).
