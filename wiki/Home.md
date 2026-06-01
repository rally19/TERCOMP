# TERCOMP Wiki

Welcome to the official technical documentation and wiki for **TERCOMP (Terminal Computer)**, a retro 16-bit real-mode operating system running on a custom-designed partitioned hierarchical filesystem (**TerFS**), backed by custom x86 emulator environments.

This wiki provides deep technical insights into the architecture, filesystem design, kernel commands, BIOS interrupt hooks, and emulator engine designs.

---

## 📖 Wiki Contents

### 1. [System Architecture & Memory Map](file:///d:/Desktop%20Projects/TERCOMP/wiki/Architecture.md)
Learn about the bootloader sequence, real-mode execution, segmented memory mappings, and MBR partition schemes.

### 2. [TerFS Partitioned Filesystem](file:///d:/Desktop%20Projects/TERCOMP/wiki/TerFS-Filesystem.md)
Explore the custom 2-partition TerFS layout, Sector Allocation Table (SAT) sector allocation/deallocation strategies, and 32-byte directory entry formats.

### 3. [Kernel Commands & Shell Engine](file:///d:/Desktop%20Projects/TERCOMP/wiki/Kernel-Commands.md)
Detailed documentation of all shell commands, navigation, interactive editing, path resolutions, and program execution.

### 4. [BIOS Interrupt Reference Table](file:///d:/Desktop%20Projects/TERCOMP/wiki/BIOS-Interrupts.md)
Refer to the standard and custom BIOS interrupts utilized by the guest OS for screen rendering, keyboard queues, disk read/writes, and clocks.

### 5. [Emulator Backends (Python & Javascript)](file:///d:/Desktop%20Projects/TERCOMP/wiki/Emulator-Backends.md)
Examine the custom instruction decoders, ModR/M and ALU decoding, video memory rendering, and keyboard event routing implementations.

---

## 🛠️ Getting Started

### Prerequisites
* **Assembly Compilation**: [NASM](https://www.nasm.us/) (Netwide Assembler)
* **Emulation / Hosting**: Python 3.x

### Quick Build & Local Python Emulation
To compile the boot sector, kernel, external games, format the partitioned image, and start the Python emulator:
```bash
python build.py
python emu.py tercomp.img
```

### Web Retro Dashboard
To host the immersive retro terminal web dashboard locally:
```bash
python run_web.py
```
Then navigate to `http://localhost:8000/index.html` in your web browser.
