# TerFS Partitioned Filesystem

**TerFS** is a custom, partitioned hierarchical filesystem designed for TERCOMP. It provides disk allocation via a Sector Allocation Table (SAT), support for nested directories, and direct file read/write operations.

---

## 1. Partition Structure

Each drive partition is structured into four distinct logical zones:

```mermaid
gantt
    title TerFS Partition Layout
    dateFormat  X
    axisFormat %s
    section Zones
    Superblock (1 Sector)    :0, 1
    SAT (1 Sector)          :1, 2
    Root Directory (1 Sector) :2, 3
    Data Space (Remaining Sectors) :3, 1400
```

### Relative LBA Layout within a Partition:
* **Relative Sector 0 (Superblock)**: Contains filesystem metadata.
* **Relative Sector 1 (Sector Allocation Table - SAT)**: 512-byte bitmap tracking data sector usage.
* **Relative Sector 2 (Root Directory)**: First directory sector containing file/directory metadata.
* **Relative Sector 3+ (Data Space)**: Space where file data and subdirectory tables are stored.

---

## 2. Superblock Structure (Sector 0)

The first sector of each partition contains basic configuration variables:

| Offset | Size | Description |
| :--- | :--- | :--- |
| `0` | 8 Bytes | Signature string (e.g. `TERFS_V2`) |
| `8` | 2 Bytes | Total partition sector count |
| `10` | 2 Bytes | SAT start relative LBA (typically `1`) |
| `12` | 2 Bytes | SAT sector size (typically `1`) |
| `14` | 2 Bytes | Root Directory start relative LBA (typically `2`) |
| `16` | 496 Bytes| Unused/Reserved (padded to 512 bytes) |

---

## 3. Sector Allocation Table (SAT)

The SAT is a 512-byte bitmap tracking the allocation state of every sector in the partition:
- **Bit = `1`**: Sector is allocated.
- **Bit = `0`**: Sector is free.

### Index Mapping:
A sector index `S` (relative to the partition start LBA) maps to the SAT using the following formulas:
$$\text{Byte Index} = \lfloor S / 8 \rfloor$$
$$\text{Bit Mask} = 1 \ll (S \pmod 8)$$

### Allocation & Freeing Routines:
* **`allocate_sectors`**: Scans the SAT byte-by-byte, looking for sequential zero bits. When found, it marks them as `1`, flushes the SAT back to disk, and returns the starting sector.
* **`free_sectors`**: Takes a starting sector index and count, clears the corresponding bits in the SAT to `0`, and saves the updated SAT sector back to disk.

---

## 4. Directory Table Layout

A directory table (including the Root Directory) occupies 1 sector (512 bytes) and can store up to **16 directory entries**, each exactly **32 bytes** long:

| Offset | Size | Name | Description |
| :--- | :--- | :--- | :--- |
| `0` | 8 Bytes | `Name` | Uppercase, space-padded filename. |
| `8` | 3 Bytes | `Extension` | Uppercase, space-padded extension. |
| `11` | 1 Byte | `Attribute` | `0x00` = Normal File, `0x10` = Directory. |
| `12` | 2 Bytes | `Start Sector`| Starting sector relative to the partition. |
| `14` | 2 Bytes | `Sectors Count`| Number of sectors allocated in the SAT. |
| `16` | 2 Bytes | `Size in Bytes`| Actual file size in bytes. |
| `18` | 2 Bytes | `Parent Sector`| Relative sector LBA of the parent directory. |
| `20` | 12 Bytes | `Reserved` | Padded with zero bytes. |

### Deleted Entries:
If a file or subdirectory is deleted, the first byte of its name is overwritten with `0xE5`. The directory scanning engine skips entries starting with `0xE5`. Empty slots are represented by name bytes of `0x00`.

---

## 5. Hierarchical Directories (Subdirectories)

Subdirectories are special files (marked with attribute `0x10`) containing their own 512-byte directory tables.

On creation (`mkdir`), the kernel:
1. Allocates 1 sector for the new subdirectory.
2. Initializes the first entry (offset 0) as `.` (self reference) pointing to the allocated sector.
3. Initializes the second entry (offset 32) as `..` (parent reference) pointing to the parent directory sector.
4. Registers the new directory entry inside the parent's directory table.
5. Flushes all updated sectors back to the disk.
