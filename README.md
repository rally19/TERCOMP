# 💾 TERCOMP (Terminal Computer OS)

TERCOMP is an educational, lightweight **16-bit x86 Real Mode Operating System** written from scratch. It boots directly on physical x86 computer hardware, standard PC virtual machines (like QEMU and VirtualBox), and custom-made hardware simulators (written in Python and JavaScript).

The repository includes a complete self-contained environment:
1. **Stage 1 Bootloader**: Loads the OS from floppy/USB disk sectors.
2. **Stage 2 Shell Kernel**: Supports CLI input/output, math operations, and file/program execution.
3. **MicroFS Filesystem**: A custom, lightweight directory structure for managing disk assets.
4. **CLI Emulator & Debugger**: An x86 instruction interpreter written in Python for terminal debugging.
5. **Web Emulation Dashboard**: A visually rich, glowing retro CRT emulator with real-time register and memory trace visualizers running locally in your browser.

---

## ⚡ Quick Start

### 📋 Prerequisites

To assemble and run the OS, you will need:
* **Python 3.x** (pre-installed on most environments)
* **NASM** (Netwide Assembler)
* **QEMU** (Optional, for bare-metal virtual machine testing)

You can easily install NASM and QEMU on Windows via **Winget**:
```powershell
winget install NASM.NASM
winget install SoftwareFreedomConservancy.QEMU
```

---

### 🛠️ How to Build

Run the automated builder to compile the bootloader, kernel, programs, and pack them into the final bootable floppy disk image:
```bash
python build.py
```
This compiles all files and outputs a sector-aligned, `1.44 MB` raw disk image named `tercomp.img`.

---

### 🚀 How to Run

#### 1. Web Emulation Dashboard (Recommended)
Launch the local HTTP server to boot the OS inside a gorgeous retro CRT screen in your web browser, complete with real-time CPU register debugging:
```bash
python run_web.py
```
*Go to `http://localhost:8000/index.html` in your web browser. Click the screen to capture keyboard input, and type commands!*

#### 2. Local CLI Emulator
Run the OS directly in your command prompt using the custom Python x86 interpreter:
```bash
python emu.py tercomp.img
```
To start in **Step-by-Step Debugger Mode** (to inspect registers and step instructions):
```bash
python emu.py tercomp.img --debug
```
*Debugger commands:*
* `s` or `step`: Execute the current instruction.
* `r` or `regs`: Print the current register and flag state.
* `d` or `dump <addr_hex> <len>`: View memory buffer.
* `run`: Exit debug mode and run continuously.

#### 3. QEMU Virtual Machine
To boot the OS in the official QEMU x86 emulation system, run the launcher batch script:
```bash
run_qemu.bat
```

#### 4. Real PC Hardware
To boot on physical bare metal:
1. Insert a USB flash drive.
2. Use a utility like **Rufus** (select "Non-bootable" or "Disk Image" and select `tercomp.img` to write it in DD image mode).
3. Plug the USB into a computer, restart, access your BIOS boot menu, and select the USB drive to boot (ensure legacy BIOS boot support is enabled).

---

## 📂 Repository Structure

* 💾 `boot.asm` — Stage 1 MBR Bootloader (loaded at `0x7C00`).
* ⚙️ `kernel.asm` — Stage 2 OS Shell Kernel (loaded at `0x8000`).
* 📁 `programs/` — Source code for external executable programs:
  * `hello.asm` — Sample green user space program.
* 📁 `fs/` — Raw files packed into the OS disk image:
  * `readme.txt` — File detailing commands and features.
  * `hello.bin` — Compiled executable program.
* 🛠️ `build.py` — Assembler and MicroFS builder.
* 🐍 `emu.py` — Python x86 Real Mode CPU and BIOS simulator.
* 🕸️ `index.html`, `style.css`, `web_emu.js` — Web Emulation Dashboard.
* 🚀 `run_qemu.bat` — QEMU launcher batch script.
* 🌐 `run_web.py` — Local HTTP server runner.

---

## 🖥️ System Architecture & Memory Map

TERCOMP runs in **16-bit x86 Real Mode** with a standard flat 1 MB address space:

```
+---------------------------+ 0x00000 (0x0000:0000)
| Interrupt Vector Table    |
+---------------------------+ 0x07C00 (0x0000:7C00)
| Stage 1 Bootloader        |
+---------------------------+ 0x07E00 (0x0000:7E00)
| Stack (grows downwards)   |
+---------------------------+ 0x08000 (0x0800:0000)
| Stage 2 Kernel            |
+---------------------------+ 0x10000 (0x1000:0000)
| Loaded Program Space      |
+---------------------------+ 0xB8000 (0xB800:0000)
| VGA Color Text Buffer     |
+---------------------------+ 0xFFFFF (0xFFFF:000F)
```

### 💾 MicroFS Disk Layout

The disk is formatted with a custom block structure:
* **Sector 1** (512B): Bootloader.
* **Sectors 2–9** (4KB): Kernel.
* **Sector 10** (512B): File Directory Table (up to 16 file entries).
  * Entry size: 32 bytes (12 bytes null-terminated name, 2 bytes start sector, 2 bytes size in sectors, 2 bytes size in bytes, 14 bytes reserved).
* **Sectors 11+**: File data.

---

## 💬 Operating System Commands

Once booted, you can run these commands inside the shell prompt:

| Command | Usage | Description |
| :--- | :--- | :--- |
| `help` | `help` | Displays available commands. |
| `ver` | `ver` | Prints the OS version information. |
| `clear` | `clear` | Clears the terminal screen. |
| `echo` | `echo <message>` | Echoes back the entered text. |
| `calc` | `calc <num1> <op> <num2>` | Simple integer calculator (e.g. `calc 5 + 10` or `calc 6 * 7`). Supports `+`, `-`, `*`, `/`. |
| `dir` | `dir` | Lists files packed into the MicroFS disk drive. |
| `type` | `type <filename>` | Prints the raw text contents of a file (e.g. `type readme.txt`). |
| `run` | `run <program.bin>` | Loads an executable program from disk into memory and runs it (e.g. `run hello.bin`). |
| `reboot` | `reboot` | Restarts the virtual machine / computer. |
| `shutdown` | `shutdown` | Powers down the system using APM BIOS commands. |

---

## 🛠️ Modifying the OS

1. **Adding files**: Place any text or binary files inside the `fs/` directory and run `python build.py` to compile them into the floppy disk image.
2. **Writing new programs**: Check `programs/hello.asm` as a reference. Ensure your program starts with `[org 0x0000]`, resets segment registers, and ends with `retf` to properly return execution to the kernel. Add it to `build.py` to auto-compile and place it into the `fs/` directory.
