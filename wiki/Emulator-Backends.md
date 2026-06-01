# Emulator Backends (Python & Javascript)

TERCOMP is executed on two separate custom-built x86 real-mode emulation environments:
1. **Python Emulator ([emu.py](https://github.com/rally19/TERCOMP/blob/main/emu.py))**: Runs directly in the terminal, rendering CGA VRAM to standard terminal console cells.
2. **Javascript Emulator ([web_emu.js](https://github.com/rally19/TERCOMP/blob/main/web_emu.js))**: Runs in the browser web dashboard, rendering CGA VRAM to an HTML5 canvas CRT display simulation.

---

## 1. Emulator Core Structure

Both emulators implement a standard Von Neumann fetch-decode-execute loop simulating x86 real-mode execution:

```mermaid
graph TD
    A[Fetch Instruction] --> B[Decode Opcode]
    B --> C[Decode ModR/M / Displacement]
    C --> D[Execute Operation]
    D --> E[Update Instruction Pointer (IP)]
    E --> A
```

### Supported registers:
* **General Purpose**: `ax` (ah/al), `bx` (bh/bl), `cx` (ch/cl), `dx` (dh/dl)
* **Pointers & Indexes**: `sp` (stack), `bp` (base), `si` (source), `di` (destination)
* **Segment Registers**: `cs`, `ds`, `ss`, `es`
* **Control**: `ip` (instruction pointer), `flags` (`cf` carry, `zf` zero, `sf` sign, `of` overflow)

---

## 2. Key Decoder Fixes

During filesystem development, two critical instruction decoder bugs were resolved to match authentic 16-bit x86 execution.

### ModR/M Displacement Decoding Fix
The ModR/M byte specifies addressing modes. When accessing structures via displacement (e.g. `mov ax, [bp + 2]`), the decoder evaluated base registers and added displacement.

* **The Bug**: For `rm == 6` (BP base) and `mod != 0`, the emulator erroneously added the displacement value twice: once during base evaluation and once during generic displacement accumulation. This corrupted stack offset lookups (e.g. looking up variables on stack read from index `bp+4` instead of `bp+2`).
* **The Fix**: Corrected the base registers decoder to initialize the base register strictly as `bp` without applying displacement prematurely.

### ALU Immediate Group Opcodes Fix
The ALU immediate groups (opcodes `0x80`, `0x81`, `0x83`) execute arithmetic operations on registers using immediate operands.

* **The Bug**: The original emulator decoders only implemented three group subfunctions: `ADD`, `SUB`, and `CMP`. Vital logical operations (`AND`, `OR`, `XOR`) were unimplemented, causing bitwise operations (like `and ax, 7` during Sector Allocation Table mapping) to execute as no-ops.
* **The Fix**: Implemented the complete 8-operation ALU subfunction table:
  1. `0` = `ADD`
  2. `1` = `OR`
  3. `2` = `ADC`
  4. `3` = `SBB`
  5. `4` = `AND`
  6. `5` = `SUB`
  7. `6` = `XOR`
  8. `7` = `CMP`

---

## 3. Keyboard Queue & Scan Code Mapping

Keyboard inputs are queued as **16-bit scan+ASCII BIOS words**: `(scanCode << 8) | ascii`.
* Arrow keys generate scan codes `0x48` (Up), `0x50` (Down), `0x4B` (Left), and `0x4D` (Right), with ASCII character code `0xE0`.
* Backspace generates scan code `0x0E` and ASCII `0x08`.
* Arrow keys are pushed to the queue to be read by programs (like Snake or Pong) or the shell directly.

### Browser Keyboard Event Route:
In the Javascript emulator, browser keyboard events are captured, mapped, and pushed to the queue:
```javascript
// keydown listener in web_emu.js
let scanCode = scanCodes[e.code] || 0;
let ascii = e.key.charCodeAt(0) || 0;
...
if (scanCode > 0 || ascii > 0) {
    const keyWord = (scanCode << 8) | ascii;
    emulator.pushKey(keyWord);
}
```
If the CPU is halted at an `INT 16h` instruction, pushing a key clears the `waitingForKey` flag and resumes step loop execution immediately.

---

## 4. Persisted Sector Writes

When the guest OS requests sector writes (`INT 13h, AH=03h`):
1. **RAM-to-Disk Transfer**: The emulator copies `sectorsCount * 512` bytes from segment `ES:BX` inside virtual RAM directly to the virtual disk data block array at `lba * 512`.
2. **File Flush (Python Emulator)**: In [emu.py](https://github.com/rally19/TERCOMP/blob/main/emu.py), the emulator writes the updated sector buffer directly back to the physical `tercomp.img` file on the host machine:
   ```python
   with open(self.image_path, "r+b") as f:
       f.seek(disk_offset)
       f.write(data)
   ```
   This ensures file updates, text saves, and directory modifications persist permanently on the computer across system boots and emulator reloads.
