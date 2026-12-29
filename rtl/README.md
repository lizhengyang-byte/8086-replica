# RTL organization

- decode/: ModR/M, effective-address and bounded opcode decode.
- eu/: ALU, architectural register/FLAGS state and micro-operation execution datapath.
- biu/: segmented address, six-byte prefetch FIFO and abstract bus controller.
