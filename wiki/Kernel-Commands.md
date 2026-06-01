# Kernel Commands & Shell Engine

The TERCOMP Shell provides an interactive Command Line Interface (CLI) to execute system utilities and manage the partitioned filesystem.

---

## 1. Directory Navigation & Drive Switching

### Drive Switch (`[drive]:`)
* **Syntax**: `C:` or `D:`
* **Description**: Switches the active drive to Partition 1 (`C:`) or Partition 2 (`D:`). Updates the partition offset (`part_start_lba`), partition sector count, and resets the current working directory to the partition's root (`sector 2`).

### Change Directory (`cd [path]`)
* **Syntax**: `cd <path>` or `cd \` or `cd ..`
* **Description**: Modifies `current_dir_sector` to navigate directories.
  * Paths starting with `\` or `/` are resolved as absolute paths starting from Root (`sector 2`).
  * Normal paths are resolved relative to the current directory.
  * Navigating to `..` switches to the parent directory retrieved from the directory entry.
  * Typing `cd` without arguments prints the current path.

---

## 2. Directory & File Management

### List Directory (`dir [path]`)
* **Syntax**: `dir` or `dir <path>`
* **Description**: Lists files and directories in the target path (defaults to current directory). Displays the filename, extension, file size in bytes, or `<DIR>` for directories. Highlights indices (e.g. `1. HELLO.BIN`).

### Make Directory (`mkdir [name]`)
* **Syntax**: `mkdir <name>`
* **Description**: Allocates a sector in the SAT, writes `.` and `..` metadata entries to it, and appends the subdirectory entry (attribute `0x10`) to the current directory table.

### Remove Directory (`rmdir [name]`)
* **Syntax**: `rmdir <name>`
* **Description**: Deletes a directory. The kernel verifies that the target subdirectory is empty (contains no entries other than `.` and `..`), frees its sector in the SAT, and marks the directory's parent entry as deleted (`0xE5`).

### Create File (`create [name] [content]`)
* **Syntax**: `create <filename> [content string]`
* **Description**: Allocates 1 sector, writes the content string to it, and adds a file entry (attribute `0x00`) with the calculated size to the current directory.

### Interactive Text Editor (`edit [name]`)
* **Syntax**: `edit <filename>`
* **Description**: Opens a fullscreen retro text editor.
  * If the file exists, it loads the contents into `file_buffer` and displays them on screen.
  * If the file is new, it initializes an empty canvas.
  * Allows interactive typing and displays screen headers.
  * Pressing **`ESC`** saves the file contents, allocates/updates sectors in the SAT, updates the directory entry size, and exits back to the shell.

### Delete File (`del [name]`)
* **Syntax**: `del <filename>`
* **Description**: Deletes a file. Reclaims all allocated sectors of the file in the SAT and marks its directory entry as deleted (`0xE5`).

### Rename (`ren [old] [new]`)
* **Syntax**: `ren <old_name> <new_name>`
* **Description**: Renames a file or directory. The kernel verifies that the new name does not already exist, locates the old entry in the parent directory, and overwrites the 11-byte name and extension blocks.

### Move (`mv [src] [dest]`)
* **Syntax**: `mv <source_path> <destination_path>`
* **Description**: Moves a file or subdirectory. Resolves the source entry, copies its metadata, changes its `Parent Sector` to match the resolved destination directory LBA, deletes the old entry from the source directory, and appends the copied entry to the destination directory.

### Type (`type [name]`)
* **Syntax**: `type <filename>`
* **Description**: Prints the ASCII contents of a text file to the terminal screen. Handles DOS (`0x0D 0x0A`) and Unix (`0x0A`) line endings seamlessly without breaking text alignment.

---

## 3. Program Execution & System Commands

### Run Program (`run [program]`)
* **Syntax**: `run <executable.bin>`
* **Description**: Loads an executable binary file from the disk into memory at segment `0x1000`, sets segment registers, and executes it via a far call.

### Help (`help`)
* **Syntax**: `help`
* **Description**: Displays the CLI command reference guide.

### Version (`ver`)
* **Syntax**: `ver`
* **Description**: Prints the TERCOMP OS version and compilation metadata.

### Clear Screen (`clear`)
* **Syntax**: `clear`
* **Description**: Clears screen contents and repositions the cursor to the top-left (0,0).

### Calculator (`calc [exp]`)
* **Syntax**: `calc <val1> <op> <val2>` (e.g. `calc 12 + 5`)
* **Description**: Evaluates simple 16-bit integer mathematical expressions (+, -, \*, /).

### Reboot (`reboot`)
* **Syntax**: `reboot`
* **Description**: Restarts the system by triggering a BIOS warm reboot sequence.

### Shutdown (`shutdown`)
* **Syntax**: `shutdown`
* **Description**: Powers down the computer by sending an APM power-off command to the emulator.
