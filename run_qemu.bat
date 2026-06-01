@echo off
if not exist tercomp.img (
    echo tercomp.img not found. Compiling first...
    python build.py
)
echo Launching TERCOMP in QEMU...
"C:\Program Files\qemu\qemu-system-i386.exe" -drive file=tercomp.img,format=raw,index=0,if=floppy -boot a
