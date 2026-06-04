@echo off
if not exist tercomp.img (
    echo tercomp.img not found. Compiling first...
    python build.py
)
echo Starting TERCOMP Web Server...
python run_web.py
