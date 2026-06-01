# System Architecture & Memory Map

TERCOMP operates as an IBM PC-compatible 16-bit real-mode system. It initializes execution from a Master Boot Record (MBR), transitions control to a kernel, and manages user-space execution within defined segments.

---

## 1. Physical Memory Layout

Real-mode memory addressing uses a `Segment:Offset` format ($Segment \times 16 + Offset$) to access up to 1 MB of physical memory. TERCOMP maps its software components and buffers to the following addresses:

| Memory Address Range | Segment:Offset Range | Size | Description |
| :--- | :--- | :--- | :--- |
| `0x00000 - 0x07BFF` | `0x0000:0x0000 - 0x0000:0x7BFF` | ~31 KB | Interrupt Vector Table (IVT), BIOS Data Area, and stack. |
| `0x07C00 - 0x07DFF` | `0x0000:0x7C00 - 0x0000:0x7DFF` | 512 B | MBR Bootloader loading location. |
| `0x08000 - 0x09FFF` | `0x0800:0x0000 - 0x0800:0x1FFF` | 8 KB | **TERCOMP OS Kernel** (`kernel.bin`). |
| `0x0A000 - 0x0DFFF` | `0x0800:0x2000 - 0x0800:0x5FFF` | 16 KB | Disk buffers (`dir_buffer`, `file_buffer`) and working space. |
| `0x10000 - 0x1FFFF` | `0x1000:0x0000 - 0x1000:0xFFFF` | 64 KB | **User Program Segment** (e.g. `SNAKE.BIN`, `PONG.BIN`). |
| `0xB8000 - 0xB8F9F` | `0xB800:0x0000 - ` | 4000 B | CGA Text Video Memory (80x25 characters, 2 bytes per cell). |

---

## 2. Bootloader and MBR Layout

The first sector (LBA 0) of the disk image `tercomp.img` contains the MBR bootloader ([boot.asm](https://github.com/rally19/TERCOMP/blob/main/boot.asm)).

### Bootloader Sequence:
1. BIOS reads LBA 0 to physical address `0x7C00` and executes it.
2. The bootloader saves the BIOS boot drive index (e.g., `0x00` for floppy, `0x80` for hard drive).
3. The bootloader loads **16 sectors** (Sectors 2 to 17, representing `kernel.bin`) into memory at segment `0x0800`.
4. It sets up the segment registers, restores `DL` to the saved boot drive index, and executes a far jump:
   ```asm
   jmp 0x0800:0000
   ```

### Partition Table Layout:
Offset `446` (0x1BE) in the MBR sector contains the partition table entries mapping the drives:

| Partition | Drive Letter | Type | Start LBA | Sector Count | Size |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Partition 1** | `C:` | TerFS (0x7F) | `17` (0x11) | `1399` | 716.3 KB |
| **Partition 2** | `D:` | TerFS (0x7F) | `1416` (0x588) | `1440` | 737.3 KB |

---

## 3. Real-Mode Segment Boundaries

TERCOMP enforces strict segment boundaries during operations:
* **Code/Data Segment (`CS` / `DS`)**: Set to `0x0800` during kernel operations ([kernel.asm](https://github.com/rally19/TERCOMP/blob/main/kernel.asm)). Data structures, file buffers, and shell string variables reside within this segment.
* **Stack Segment (`SS`)**: Set to `0x0000` with the stack pointer `SP` initialized to `0x7C00` (growing downwards), providing a safe stack region.
* **User-Space Segments**: When running binaries (via `run`), the kernel reads the binary from disk to segment `0x1000`, sets `ES` and `DS` to `0x1000`, and executes a far call:
  ```asm
  call 0x1000:0000
  ```
  On termination, programs return control to the kernel via a far return (`retf`), allowing the kernel to restore segment registers and resume shell loop execution.
