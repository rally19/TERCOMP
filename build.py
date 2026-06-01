import os
import subprocess
import sys

def find_nasm():
    # Check if nasm is on the system PATH
    try:
        subprocess.run(["nasm", "-v"], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        return "nasm"
    except FileNotFoundError:
        pass
    
    # Check common installation directories
    local_appdata = os.environ.get("LOCALAPPDATA", "")
    paths = [
        os.path.join(local_appdata, "bin", "nasm.exe"),
        os.path.join(local_appdata, "bin", "NASM", "nasm.exe"),
        r"C:\Program Files\NASM\nasm.exe",
        r"C:\Program Files (x86)\NASM\nasm.exe"
    ]
    for p in paths:
        if os.path.exists(p):
            return p
    return None

def compile_asm(nasm_path, src, dest):
    print(f"Compiling {src} -> {dest}...")
    cmd = [nasm_path, "-f", "bin", src, "-o", dest]
    res = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if res.returncode != 0:
        print(f"Compilation error in {src}:")
        print(res.stderr.decode("utf-8", errors="ignore"))
        sys.exit(1)
    print(f"Successfully compiled {src}")

def main():
    nasm = find_nasm()
    if not nasm:
        print("ERROR: NASM (Netwide Assembler) could not be found.")
        print("Please ensure NASM is installed and added to PATH, or installed via winget.")
        sys.exit(1)
    
    print(f"Using NASM path: {nasm}")
    
    # 1. Compile bootloader and kernel
    compile_asm(nasm, "boot.asm", "boot.bin")
    compile_asm(nasm, "kernel.asm", "kernel.bin")
    
    # Ensure programs directory exists
    if not os.path.exists("programs"):
        os.makedirs("programs")
        
    # Ensure fs directory exists
    if not os.path.exists("fs"):
        os.makedirs("fs")
        
    # Compile external programs
    if os.path.exists("programs/hello.asm"):
        compile_asm(nasm, "programs/hello.asm", "fs/hello.bin")
    if os.path.exists("programs/pong.asm"):
        compile_asm(nasm, "programs/pong.asm", "fs/pong.bin")
    if os.path.exists("programs/snake.asm"):
        compile_asm(nasm, "programs/snake.asm", "fs/snake.bin")
    
    # Ensure we have readme.txt in fs/
    if not os.path.exists("fs/readme.txt"):
        with open("fs/readme.txt", "w", newline='\r\n') as f:
            f.write("WELCOME TO TERCOMP OS!\n======================\nUse 'dir' to list files.\nUse 'type <file>' to view files.\n")
            
def format_terfs_partition(start_lba, num_sectors, files_to_add=[]):
    """
    Returns a bytearray of size (num_sectors * 512) representing the formatted TerFS partition.
    """
    partition_bytes = bytearray(num_sectors * 512)
    
    # 1. Write Superblock at Sector 0
    partition_bytes[0:2] = b'TR'
    partition_bytes[2:6] = start_lba.to_bytes(4, byteorder='little')
    partition_bytes[6:10] = num_sectors.to_bytes(4, byteorder='little')
    partition_bytes[10:12] = (1).to_bytes(2, byteorder='little') # SAT start
    partition_bytes[12:14] = (1).to_bytes(2, byteorder='little') # SAT size
    partition_bytes[14:16] = (2).to_bytes(2, byteorder='little') # Root Dir start
    
    # 2. Setup SAT (Sector Allocation Table) at Sector 1
    # sectors 0, 1, 2 are allocated for Superblock, SAT, and Root Dir
    sat = bytearray(512)
    sat[0] = 0x07
    
    # Root directory at Sector 2 (16 entries of 32 bytes)
    root_dir = bytearray(512)
    
    # 3. Add initial files
    current_relative_sector = 3
    
    for idx, (filename, filepath) in enumerate(files_to_add[:16]):
        if not os.path.isfile(filepath):
            continue
        file_size = os.path.getsize(filepath)
        sectors_count = (file_size + 511) // 512
        if sectors_count == 0:
            sectors_count = 1
            
        # Check if there is enough space
        if current_relative_sector + sectors_count > num_sectors:
            print(f"WARNING: File {filename} does not fit in partition.")
            break
            
        # Allocate sectors in SAT
        for sec in range(current_relative_sector, current_relative_sector + sectors_count):
            byte_idx = sec // 8
            bit_idx = sec % 8
            sat[byte_idx] |= (1 << bit_idx)
            
        # Read file data
        with open(filepath, 'rb') as f:
            file_data = f.read()
        file_data = file_data + b'\x00' * (sectors_count * 512 - len(file_data))
        
        # Write to partition data space
        data_offset = current_relative_sector * 512
        partition_bytes[data_offset : data_offset + len(file_data)] = file_data
        
        # Create directory entry
        name, ext = os.path.splitext(filename)
        ext = ext.replace('.', '').upper()[:3]
        name = name.upper()[:8]
        formatted_name = f"{name:<8}{ext:<3}".encode('ascii', errors='ignore')
        
        entry = bytearray(32)
        entry[0:11] = formatted_name
        entry[11] = 0x00 # Attribute: File
        entry[12:14] = current_relative_sector.to_bytes(2, byteorder='little')
        entry[14:16] = sectors_count.to_bytes(2, byteorder='little')
        entry[16:18] = file_size.to_bytes(2, byteorder='little')
        entry[18:20] = (2).to_bytes(2, byteorder='little') # Parent is root (sector 2)
        
        entry_offset = idx * 32
        root_dir[entry_offset : entry_offset + 32] = entry
        
        current_relative_sector += sectors_count
        print(f"  Added {filename} to Partition Root -> start relative sector {current_relative_sector - sectors_count}, size {file_size} bytes")
        
    partition_bytes[1 * 512 : 2 * 512] = sat
    partition_bytes[2 * 512 : 3 * 512] = root_dir
    
    return partition_bytes

def main():
    nasm = find_nasm()
    if not nasm:
        print("ERROR: NASM (Netwide Assembler) could not be found.")
        print("Please ensure NASM is installed and added to PATH, or installed via winget.")
        sys.exit(1)
    
    print(f"Using NASM path: {nasm}")
    
    # 1. Compile bootloader and kernel
    compile_asm(nasm, "boot.asm", "boot.bin")
    compile_asm(nasm, "kernel.asm", "kernel.bin")
    
    # Ensure directories exist
    if not os.path.exists("programs"):
        os.makedirs("programs")
    if not os.path.exists("fs"):
        os.makedirs("fs")
        
    # Compile external programs
    if os.path.exists("programs/hello.asm"):
        compile_asm(nasm, "programs/hello.asm", "fs/hello.bin")
    if os.path.exists("programs/pong.asm"):
        compile_asm(nasm, "programs/pong.asm", "fs/pong.bin")
    if os.path.exists("programs/snake.asm"):
        compile_asm(nasm, "programs/snake.asm", "fs/snake.bin")
    
    if not os.path.exists("fs/readme.txt"):
        with open("fs/readme.txt", "w", newline='\r\n') as f:
            f.write("WELCOME TO TERCOMP OS v2!\r\n=========================\r\nUse 'dir' to list files.\r\nUse 'type <file>' to view files.\r\nUse 'cd' to change directory.\r\nUse 'mkdir' to make folder.\r\nUse 'edit' to write files.\r\n")
            
    # List files to add to C:
    fs_files = sorted(os.listdir("fs"))
    files_to_add = []
    for f in fs_files:
        filepath = os.path.join("fs", f)
        if os.path.isfile(filepath):
            files_to_add.append((f, filepath))
            
    # 2. Format C: Partition (starts at LBA 17, 1399 sectors)
    print("Formatting Partition 1 (Drive C:)...")
    part1_bytes = format_terfs_partition(17, 1399, files_to_add)
    
    # 3. Format D: Partition (starts at LBA 1416, 1440 sectors)
    print("Formatting Partition 2 (Drive D:)...")
    part2_bytes = format_terfs_partition(1416, 1440, [])
    
    # 4. Assemble tercomp.img
    print("Assembling tercomp.img...")
    with open("tercomp.img", "wb") as out:
        # Sector 1: Boot sector (512 bytes)
        with open("boot.bin", "rb") as f:
            boot_data = f.read()
        boot_data = boot_data + b"\x00" * (512 - len(boot_data))
        out.write(boot_data)
        
        # Sectors 2-17: Kernel (16 sectors * 512 = 8192 bytes)
        with open("kernel.bin", "rb") as f:
            kernel_data = f.read()
        if len(kernel_data) > 8192:
            print(f"ERROR: Kernel is too large! Size: {len(kernel_data)} bytes. Max size: 8192 bytes.")
            sys.exit(1)
        kernel_data = kernel_data + b"\x00" * (8192 - len(kernel_data))
        out.write(kernel_data)
        
        # Sectors 17-1416: Partition 1 (Drive C:, 1400 sectors)
        out.write(part1_bytes)
        
        # Sectors 1417-2856: Partition 2 (Drive D:, 1440 sectors)
        out.write(part2_bytes)
        
        # Pad entire image to standard 1.44MB Floppy (2880 sectors * 512 = 1,474,560 bytes)
        current_len = out.tell()
        target_size = 1474560
        if current_len < target_size:
            out.write(b"\x00" * (target_size - current_len))
            
    print("tercomp.img assembled successfully! Size: 1.44 MB")

if __name__ == "__main__":
    main()
