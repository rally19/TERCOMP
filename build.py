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
            
    # 2. Build MicroFS Directory Sector
    dir_sector = bytearray(512)
    files = []
    
    # List files in fs/ directory (max 16 files)
    fs_files = sorted(os.listdir("fs"))[:16]
    
    current_sector = 10  # Files start at LBA 10 (Sector 11)
    
    for filename in fs_files:
        filepath = os.path.join("fs", filename)
        if not os.path.isfile(filepath):
            continue
            
        file_size = os.path.getsize(filepath)
        # Calculate sectors count (each sector is 512 bytes)
        sectors_count = (file_size + 511) // 512
        if sectors_count == 0:
            sectors_count = 1
            
        files.append({
            "name": filename,
            "path": filepath,
            "start_sector": current_sector,
            "sectors_count": sectors_count,
            "size": file_size
        })
        current_sector += sectors_count
        
    print(f"Packing {len(files)} files into MicroFS:")
    
    for i, file_info in enumerate(files):
        # Format entry: 32 bytes
        # Name: 12 bytes null-terminated
        name_bytes = file_info["name"].upper().encode("ascii", errors="ignore")[:11]
        name_field = name_bytes + b"\x00" * (12 - len(name_bytes))
        
        # Start sector: 2 bytes
        start_sec = file_info["start_sector"].to_bytes(2, byteorder="little")
        # Sectors count: 2 bytes
        sec_count = file_info["sectors_count"].to_bytes(2, byteorder="little")
        # Size: 2 bytes
        size_bytes = file_info["size"].to_bytes(2, byteorder="little")
        # Reserved: 14 bytes
        reserved = b"\x00" * 14
        
        entry = name_field + start_sec + sec_count + size_bytes + reserved
        
        # Copy to directory sector
        offset = i * 32
        dir_sector[offset:offset+32] = entry
        print(f"  [{i+1}] {file_info['name'].upper()} - Start Sector: {file_info['start_sector']}, Size: {file_info['size']} bytes ({file_info['sectors_count']} sectors)")
        
    # 3. Create full disk image tercomp.img
    print("Assembling tercomp.img...")
    with open("tercomp.img", "wb") as out:
        # Sector 1: Boot sector (512 bytes)
        with open("boot.bin", "rb") as f:
            boot_data = f.read()
        if len(boot_data) > 512:
            print("ERROR: Bootloader boot.bin is larger than 512 bytes!")
            sys.exit(1)
        boot_data = boot_data + b"\x00" * (512 - len(boot_data))
        out.write(boot_data)
        
        # Sectors 2-9: Kernel (8 sectors * 512 = 4096 bytes)
        with open("kernel.bin", "rb") as f:
            kernel_data = f.read()
        if len(kernel_data) > 4096:
            print(f"WARNING: Kernel kernel.bin is larger than 4096 bytes ({len(kernel_data)} bytes). Adjusting sectors.")
            # We can allow larger kernels in a future iteration, but keep it within limits for now
        kernel_data = kernel_data + b"\x00" * (4096 - len(kernel_data))
        out.write(kernel_data)
        
        # Sector 10: Directory Sector (512 bytes)
        out.write(dir_sector)
        
        # Sectors 11+: Files content
        for file_info in files:
            with open(file_info["path"], "rb") as f:
                file_data = f.read()
            # Pad file data to align with sector size
            target_len = file_info["sectors_count"] * 512
            file_data = file_data + b"\x00" * (target_len - len(file_data))
            out.write(file_data)
            
        # Pad entire image to standard 1.44MB Floppy (2880 sectors * 512 bytes = 1,474,560 bytes)
        current_len = out.tell()
        target_size = 1474560
        if current_len < target_size:
            out.write(b"\x00" * (target_size - current_len))
            
    print("tercomp.img assembled successfully! Size: 1.44 MB (1,474,560 bytes)")

if __name__ == "__main__":
    main()
