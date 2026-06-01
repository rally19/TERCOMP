# BIOS Interrupt Reference Table

TERCOMP relies on standard IBM PC BIOS interrupt routines to interface with hardware components (screen, keyboard, disk, APM, clock).

---

## 1. INT 10h - Video Services

Provides text display and cursor manipulation functions.

### AH=02h: Set Cursor Position
* **Input**: `AH = 02h`, `DH = Row (0-24)`, `DL = Column (0-79)`, `BH = Page (0)`
* **Description**: Moves the blinking text cursor to the specified coordinates.

### AH=03h: Get Cursor Position
* **Input**: `AH = 03h`, `BH = Page (0)`
* **Output**: `DH = Row`, `DL = Column`, `CH/CL = Cursor shape`
* **Description**: Queries the current cursor position on the screen.

### AH=0Eh: Teletype Output
* **Input**: `AH = 0Eh`, `AL = Character ASCII code`, `BH = Page (0)`, `BL = Color (in graphic modes)`
* **Description**: Prints a character to the screen at the current cursor position and automatically advances the cursor (wrapping lines and scrolling the screen if necessary).

---

## 2. INT 13h - Disk Services

Provides raw sector read/write access to the floppy/hard drive.

### AH=02h: Read Sectors
* **Input**: `AH = 02h`, `AL = Number of sectors to read`, `CH = Cylinder`, `CL = Sector number (1-based)`, `DH = Head`, `DL = Drive index`, `ES:BX = Destination buffer RAM pointer`
* **Output**: `CF = 0` (success) or `CF = 1` (error), `AH = status code`
* **Description**: Loads raw data sectors from disk into RAM.

### AH=03h: Write Sectors
* **Input**: `AH = 03h`, `AL = Number of sectors to write`, `CH = Cylinder`, `CL = Sector number (1-based)`, `DH = Head`, `DL = Drive index`, `ES:BX = Source buffer RAM pointer`
* **Output**: `CF = 0` (success) or `CF = 1` (error), `AH = status code`
* **Description**: Flushes raw data from RAM to disk sectors. Used by TerFS to save file edits and write directory tables.

### AH=08h: Get Drive Parameters
* **Input**: `AH = 08h`, `DL = Drive index`
* **Output**: `CF = 0` (success), `CH = Max cylinder (low 8 bits)`, `CL = Max sector/Cylinder high bits`, `DH = Max head index`, `DL = Number of drives`, `ES:DI = Drive Parameter Table (DPT)`
* **Description**: Queries disk geometry. Used by the kernel on boot to dynamically compute Cylinder-Head-Sector (CHS) offsets for LBA conversions on different hardware (floppy vs. hard drive).

---

## 3. INT 15h - System Services (APM)

Used to manage system power states.

### AX=5301h: APM Connect
* **Input**: `AX = 5301h`, `BX = Device ID (0000h for System BIOS)`
* **Output**: `CF = 0` (success) or `CF = 1` (failure)
* **Description**: Connects to the Advanced Power Management (APM) interface.

### AX=5307h: APM Set Power State
* **Input**: `AX = 5307h`, `CX = Device ID (0001h for All Devices)`, `DX = State (0003h for Off)`
* **Output**: `CF = 0` (success) or `CF = 1` (failure)
* **Description**: Sets devices to the specified power state. Triggered by `shutdown` to turn off the computer.

---

## 4. INT 16h - Keyboard Services

Queries and reads keystrokes from the BIOS keyboard buffer queue.

### AH=00h: Read Keystroke (Blocking)
* **Input**: `AH = 00h`
* **Output**: `AH = Key Scan Code`, `AL = Character ASCII code`
* **Description**: Halts CPU execution until a key is available in the queue, then removes and returns it.

### AH=01h: Check Keystroke (Non-Blocking)
* **Input**: `AH = 01h`
* **Output**: `ZF = 0` (key waiting) or `ZF = 1` (queue empty), `AX = Keystroke word` (without removing from queue)
* **Description**: Peeks at the keyboard buffer without blocking. Used by real-time games (Snake, Pong) to check for steering inputs while running physics loops.

---

## 5. INT 1Ah - System Clock Services

Reads the system timer tick counter.

### AH=00h: Get System Time Ticks
* **Input**: `AH = 00h`
* **Output**: `CX:DX = Clock ticks count (since midnight)`, `AL = Midnight flag`
* **Description**: Returns the number of clock ticks (approx. 18.2 ticks per second) since midnight. Used to seed pseudo-random number generators (LCGs) and control game speed loops.
