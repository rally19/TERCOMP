// =====================================================================
// TERCOMP Web Emulator Engine - web_emu.js
// =====================================================================

class WebX86Emulator {
    constructor() {
        this.ram = new Uint8Array(1024 * 1024); // 1 MB RAM
        this.regs = {
            ax: 0, bx: 0, cx: 0, dx: 0,
            si: 0, di: 0, sp: 0x7C00, bp: 0,
            ip: 0x7C00, cs: 0, ds: 0, es: 0, ss: 0,
            zf: 0, cf: 0, sf: 0
        };
        
        this.halted = false;
        this.bootDrive = 0x00;
        this.diskData = null; // Uint8Array of disk image
        
        // Emulator state
        this.running = false;
        this.waitingForKey = false;
        this.keyQueue = [];
        this.cmdHistory = [];
        this.historyIndex = -1;
        this.currentInput = "";
        this.localCursorOffset = 0;
        
        // System logs
        this.logs = [];
        
        // VGA Text mode cursor tracking
        this.cursorRow = 0;
        this.cursorCol = 0;

        // VGA Colors
        this.vgaColors = [
            '#000000', // 0: Black
            '#0000aa', // 1: Blue
            '#00aa00', // 2: Green
            '#00aaaa', // 3: Cyan
            '#aa0000', // 4: Red
            '#aa00aa', // 5: Magenta
            '#aa5500', // 6: Brown/Yellow
            '#aaaaaa', // 7: Light Grey
            '#555555', // 8: Dark Grey
            '#5555ff', // 9: Light Blue
            '#55ff55', // 10: Light Green
            '#55ffff', // 11: Light Cyan
            '#ff5555', // 12: Light Red
            '#ff55ff', // 13: Light Magenta
            '#ffff55', // 14: Yellow
            '#ffffff'  // 15: White
        ];
    }

    log(message, type = 'system') {
        const timestamp = new Date().toISOString().slice(11, 19);
        this.logs.push({ text: `[${timestamp}] ${message}`, type });
        
        // Update HTML UI
        const logBody = document.getElementById('logBody');
        if (logBody) {
            const line = document.createElement('div');
            line.className = `log-line ${type}`;
            line.textContent = `[${timestamp}] ${message}`;
            logBody.appendChild(line);
            logBody.scrollTop = logBody.scrollHeight;
        }
    }

    loadDiskImage(arrayBuffer) {
        this.diskData = new Uint8Array(arrayBuffer);
        this.log(`Loaded disk image (${this.diskData.length} bytes)`, 'success');
        
        this.reboot();
        
        // Auto-start emulator execution
        setTimeout(() => {
            if (typeof startEmulatorRun === "function") {
                startEmulatorRun();
            }
        }, 100);
    }

    reboot() {
        // Wake up CRT screen if powered down
        const screen = document.getElementById('crtScreen');
        if (screen && screen.classList.contains('power-off')) {
            screen.classList.remove('power-off');
            screen.classList.add('power-on');
            setTimeout(() => {
                screen.classList.remove('power-on');
                screen.classList.add('crt-screen-flicker');
            }, 600);
        }

        this.regs = {
            ax: 0, bx: 0, cx: 0, dx: 0,
            si: 0, di: 0, sp: 0x7C00, bp: 0,
            ip: 0x7C00, cs: 0, ds: 0, es: 0, ss: 0,
            zf: 0, cf: 0, sf: 0
        };
        
        this.halted = false;
        this.waitingForKey = false;
        this.keyQueue = [];
        this.historyIndex = -1;
        this.currentInput = "";
        this.localCursorOffset = 0;
        this.cursorRow = 0;
        this.cursorCol = 0;
        
        // Clear RAM
        this.ram.fill(0);
        
        // Clear VGA VRAM (0xB8000 - 0xB8FA0) with space and standard light grey attribute (0x07)
        for (let i = 0xB8000; i < 0xB8FA0; i += 2) {
            this.ram[i] = 0x20; // Space
            this.ram[i+1] = 0x07; // Light grey on black
        }
        
        if (this.diskData) {
            // Load boot sector (first 512 bytes) to physical 0x7C00
            const bootLen = Math.min(512, this.diskData.length);
            for (let i = 0; i < bootLen; i++) {
                this.ram[0x7C00 + i] = this.diskData[i];
            }
            this.log("System rebooted. Boot sector loaded at 0x7C00", 'info');
        } else {
            this.log("Reboot: No disk image loaded.", 'error');
        }
        
        this.updateUI();
        this.renderScreen();
    }

    readMem8(addr) {
        return this.ram[addr & 0xFFFFF];
    }

    readMem16(addr) {
        addr = addr & 0xFFFFF;
        return this.ram[addr] | (this.ram[addr + 1] << 8);
    }

    writeMem8(addr, val) {
        this.ram[addr & 0xFFFFF] = val & 0xFF;
    }

    writeMem16(addr, val) {
        addr = addr & 0xFFFFF;
        this.ram[addr] = val & 0xFF;
        self.ram = this.ram; // debug helper
        this.ram[addr + 1] = (val >> 8) & 0xFF;
    }

    getPhysAddr(seg, offset) {
        return ((this.regs[seg] << 4) + offset) & 0xFFFFF;
    }

    getIpPhys() {
        return this.getPhysAddr('cs', this.regs['ip']);
    }

    push16(val) {
        this.regs['sp'] = (this.regs['sp'] - 2) & 0xFFFF;
        const addr = this.getPhysAddr('ss', this.regs['sp']);
        this.writeMem16(addr, val);
    }

    pop16() {
        const addr = this.getPhysAddr('ss', this.regs['sp']);
        const val = this.readMem16(addr);
        this.regs['sp'] = (this.regs['sp'] + 2) & 0xFFFF;
        return val;
    }

    getReg16(id) {
        const keys = ['ax', 'cx', 'dx', 'bx', 'sp', 'bp', 'si', 'di'];
        return this.regs[keys[id]];
    }

    setReg16(id, val) {
        const keys = ['ax', 'cx', 'dx', 'bx', 'sp', 'bp', 'si', 'di'];
        this.regs[keys[id]] = val & 0xFFFF;
    }

    getReg8(id) {
        const keys = ['ax', 'cx', 'dx', 'bx'];
        if (id < 4) {
            return this.regs[keys[id]] & 0xFF;
        } else {
            return (this.regs[keys[id - 4]] >> 8) & 0xFF;
        }
    }

    setReg8(id, val) {
        val = val & 0xFF;
        const keys = ['ax', 'cx', 'dx', 'bx'];
        if (id < 4) {
            const curr = this.regs[keys[id]];
            this.regs[keys[id]] = (curr & 0xFF00) | val;
        } else {
            const curr = this.regs[keys[id - 4]];
            this.regs[keys[id - 4]] = (curr & 0x00FF) | (val << 8);
        }
    }

    updateFlags(res, is16 = true) {
        const mask = is16 ? 0xFFFF : 0xFF;
        const sign = is16 ? 0x8000 : 0x80;
        
        res &= mask;
        this.regs['zf'] = res === 0 ? 1 : 0;
        this.regs['sf'] = (res & sign) ? 1 : 0;
    }

    decodeModrm(ipPhys) {
        const modrm = this.ram[ipPhys];
        const mod = (modrm >> 6) & 3;
        const reg = (modrm >> 3) & 7;
        const rm = modrm & 7;
        
        let bytesUsed = 1;
        
        if (mod === 3) {
            return { ea: null, isReg: true, reg, rm, bytesUsed };
        }
        
        let disp = 0;
        if (mod === 0 && rm === 6) {
            disp = this.ram[ipPhys + 1] | (this.ram[ipPhys + 2] << 8);
            bytesUsed += 2;
        } else if (mod === 1) {
            disp = this.ram[ipPhys + 1];
            if (disp & 0x80) disp -= 256;
            bytesUsed += 1;
        } else if (mod === 2) {
            disp = this.ram[ipPhys + 1] | (this.ram[ipPhys + 2] << 8);
            bytesUsed += 2;
        }
        
        let base = 0;
        if (rm === 0) base = this.regs['bx'] + this.regs['si'];
        else if (rm === 1) base = this.regs['bx'] + this.regs['di'];
        else if (rm === 2) base = this.regs['bp'] + this.regs['si'];
        else if (rm === 3) base = this.regs['bp'] + this.regs['di'];
        else if (rm === 4) base = this.regs['si'];
        else if (rm === 5) base = this.regs['di'];
        else if (rm === 6) {
            if (mod === 0) base = disp;
            else base = this.regs['bp'];
        }
        else if (rm === 7) base = this.regs['bx'];
        
        if (rm !== 6 || mod !== 0) {
            base = (base + disp) & 0xFFFF;
        }
        
        const seg = (rm === 2 || rm === 3 || (rm === 6 && mod !== 0)) ? 'ss' : 'ds';
        const physAddr = this.getPhysAddr(seg, base);
        
        return { ea: physAddr, isReg: false, reg, rm, bytesUsed };
    }

    step() {
        if (this.halted || this.waitingForKey) return;
        
        const ipPhys = this.getIpPhys();
        const opcode = this.ram[ipPhys];
        
        this.regs['ip'] += 1;
        
        // CLI, STI, CLD (Nops in emulator)
        if (opcode === 0xFA || opcode === 0xFB || opcode === 0xFC) {
            return;
        }

        // CLC (0xF8)
        if (opcode === 0xF8) {
            this.regs['cf'] = 0;
            return;
        }

        // STC (0xF9)
        if (opcode === 0xF9) {
            this.regs['cf'] = 1;
            return;
        }

        // CMC (0xF5)
        if (opcode === 0xF5) {
            this.regs['cf'] = 1 - this.regs['cf'];
            return;
        }
        
        // HLT
        if (opcode === 0xF4) {
            this.halted = true;
            this.running = false;
            this.log("CPU Halted via HLT instruction", "error");
            this.updateUI();
            return;
        }
        
        // RET
        if (opcode === 0xC3) {
            this.regs['ip'] = this.pop16();
            return;
        }
        
        // RETF
        if (opcode === 0xCB) {
            this.regs['ip'] = this.pop16();
            this.regs['cs'] = this.pop16();
            return;
        }
        
        // LODSB
        if (opcode === 0xAC) {
            const addr = this.getPhysAddr('ds', this.regs['si']);
            this.regs['ax'] = (this.regs['ax'] & 0xFF00) | this.ram[addr];
            this.regs['si'] = (this.regs['si'] + 1) & 0xFFFF;
            return;
        }
        
        // STOSB
        if (opcode === 0xAA) {
            const addr = this.getPhysAddr('es', this.regs['di']);
            this.writeMem8(addr, this.regs['ax'] & 0xFF);
            this.regs['di'] = (this.regs['di'] + 1) & 0xFFFF;
            return;
        }
        
        // INT imm8
        if (opcode === 0xCD) {
            const vector = this.ram[this.getIpPhys()];
            this.regs['ip'] += 1;
            this.handleInterrupt(vector);
            return;
        }
        
        // JMP rel8
        if (opcode === 0xEB) {
            let offset = this.ram[this.getIpPhys()];
            if (offset & 0x80) offset -= 256;
            this.regs['ip'] += 1;
            this.regs['ip'] = (this.regs['ip'] + offset) & 0xFFFF;
            return;
        }
        
        // JMP rel16
        if (opcode === 0xE9) {
            let offset = this.readMem16(this.getIpPhys());
            if (offset & 0x8000) offset -= 65536;
            this.regs['ip'] += 2;
            this.regs['ip'] = (this.regs['ip'] + offset) & 0xFFFF;
            return;
        }
        
        // JMP far
        if (opcode === 0xEA) {
            const offset = this.readMem16(this.getIpPhys());
            const segment = this.readMem16(this.getIpPhys() + 2);
            this.regs['ip'] = offset;
            this.regs['cs'] = segment;
            return;
        }
        
        // CALL rel16
        if (opcode === 0xE8) {
            let offset = this.readMem16(this.getIpPhys());
            this.regs['ip'] += 2;
            this.push16(this.regs['ip']);
            if (offset & 0x8000) offset -= 65536;
            this.regs['ip'] = (this.regs['ip'] + offset) & 0xFFFF;
            return;
        }
        
        // MOV reg16, imm16
        if (opcode >= 0xB8 && opcode <= 0xBF) {
            const regId = opcode - 0xB8;
            const val = this.readMem16(this.getIpPhys());
            this.regs['ip'] += 2;
            this.setReg16(regId, val);
            return;
        }

        // Accumulator memory moves (0xA0 - 0xA3)
        if (opcode === 0xA0) { // MOV AL, [moffs8]
            const offset = this.readMem16(this.getIpPhys());
            this.regs['ip'] += 2;
            const addr = this.getPhysAddr('ds', offset);
            const val = this.readMem8(addr);
            this.regs['ax'] = (this.regs['ax'] & 0xFF00) | val;
            return;
        }
        if (opcode === 0xA1) { // MOV AX, [moffs16]
            const offset = this.readMem16(this.getIpPhys());
            this.regs['ip'] += 2;
            const addr = this.getPhysAddr('ds', offset);
            const val = this.readMem16(addr);
            this.regs['ax'] = val;
            return;
        }
        if (opcode === 0xA2) { // MOV [moffs8], AL
            const offset = this.readMem16(this.getIpPhys());
            this.regs['ip'] += 2;
            const addr = this.getPhysAddr('ds', offset);
            const val = this.regs['ax'] & 0xFF;
            this.writeMem8(addr, val);
            return;
        }
        if (opcode === 0xA3) { // MOV [moffs16], AX
            const offset = this.readMem16(this.getIpPhys());
            this.regs['ip'] += 2;
            const addr = this.getPhysAddr('ds', offset);
            const val = this.regs['ax'];
            this.writeMem16(addr, val);
            return;
        }
        
        // MOV reg8, imm8
        if (opcode >= 0xB0 && opcode <= 0xB7) {
            const regId = opcode - 0xB0;
            const val = this.ram[this.getIpPhys()];
            this.regs['ip'] += 1;
            this.setReg8(regId, val);
            return;
        }
        
        // Jcc rel8 (JE, JNE, JC, JNC, JZ, JNZ etc)
        if (opcode >= 0x70 && opcode <= 0x7F) {
            const cond = opcode & 0x0F;
            let offset = this.ram[this.getIpPhys()];
            if (offset & 0x80) offset -= 256;
            this.regs['ip'] += 1;
            
            let jump = false;
            if (cond === 0x0) jump = false; // JO (not supported, assume false)
            else if (cond === 0x1) jump = false; // JNO
            else if (cond === 0x2) jump = (this.regs['cf'] === 1); // JC/JB/JNAE
            else if (cond === 0x3) jump = (this.regs['cf'] === 0); // JNC/JAE/JNB
            else if (cond === 0x4) jump = (this.regs['zf'] === 1); // JE/JZ
            else if (cond === 0x5) jump = (this.regs['zf'] === 0); // JNE/JNZ
            else if (cond === 0x6) jump = (this.regs['cf'] === 1 || this.regs['zf'] === 1); // JBE/JNA
            else if (cond === 0x7) jump = (this.regs['cf'] === 0 && this.regs['zf'] === 0); // JA/JNBE
            else if (cond === 0x8) jump = (this.regs['sf'] === 1); // JS
            else if (cond === 0x9) jump = (this.regs['sf'] === 0); // JNS
            else if (cond === 0xC) jump = (this.regs['sf'] === 1); // JL/JNGE (assume OF=0)
            else if (cond === 0xD) jump = (this.regs['sf'] === 0); // JGE/JNL (assume OF=0)
            else if (cond === 0xE) jump = (this.regs['zf'] === 1 || this.regs['sf'] === 1); // JLE/JNG (assume OF=0)
            else if (cond === 0xF) jump = (this.regs['zf'] === 0 && this.regs['sf'] === 0); // JG/JNLE (assume OF=0)
            
            if (jump) {
                this.regs['ip'] = (this.regs['ip'] + offset) & 0xFFFF;
            }
            return;
        }
        
        // Two-byte opcode 0x0F (Jcc near 0x80-0x8F)
        if (opcode === 0x0F) {
            const subOpcode = this.ram[this.getIpPhys()];
            this.regs['ip'] += 1;
            if (subOpcode >= 0x80 && subOpcode <= 0x8F) {
                const cond = subOpcode & 0x0F;
                let offset = this.readMem16(this.getIpPhys());
                this.regs['ip'] += 2;
                if (offset & 0x8000) offset -= 65536;
                
                let jump = false;
                if (cond === 0x0) jump = false; // JO
                else if (cond === 0x1) jump = false; // JNO
                else if (cond === 0x2) jump = (this.regs['cf'] === 1); // JC/JB/JNAE
                else if (cond === 0x3) jump = (this.regs['cf'] === 0); // JNC/JAE/JNB
                else if (cond === 0x4) jump = (this.regs['zf'] === 1); // JE/JZ
                else if (cond === 0x5) jump = (this.regs['zf'] === 0); // JNE/JNZ
                else if (cond === 0x6) jump = (this.regs['cf'] === 1 || this.regs['zf'] === 1); // JBE/JNA
                else if (cond === 0x7) jump = (this.regs['cf'] === 0 && this.regs['zf'] === 0); // JA/JNBE
                else if (cond === 0x8) jump = (this.regs['sf'] === 1); // JS
                else if (cond === 0x9) jump = (this.regs['sf'] === 0); // JNS
                else if (cond === 0xC) jump = (this.regs['sf'] === 1); // JL/JNGE
                else if (cond === 0xD) jump = (this.regs['sf'] === 0); // JGE/JNL
                else if (cond === 0xE) jump = (this.regs['zf'] === 1 || this.regs['sf'] === 1); // JLE/JNG
                else if (cond === 0xF) jump = (this.regs['zf'] === 0 && this.regs['sf'] === 0); // JG/JNLE
                
                if (jump) {
                    this.regs['ip'] = (this.regs['ip'] + offset) & 0xFFFF;
                }
                return;
            } else {
                this.log(`Unimplemented two-byte opcode 0F ${subOpcode.toString(16).toUpperCase()} at CS:IP ${this.regs['cs'].toString(16).padStart(4,'0')}:${(this.regs['ip']-2).toString(16).padStart(4,'0')}`, "error");
                this.halted = true;
                this.running = false;
                this.updateUI();
                return;
            }
        }
        
        // CBW (0x98)
        if (opcode === 0x98) {
            const al = this.regs['ax'] & 0xFF;
            this.regs['ax'] = (al & 0x80) ? (0xFF00 | al) : al;
            return;
        }
        
        // CWD (0x99)
        if (opcode === 0x99) {
            this.regs['dx'] = (this.regs['ax'] & 0x8000) ? 0xFFFF : 0x0000;
            return;
        }
        
        // PUSH reg16
        if (opcode >= 0x50 && opcode <= 0x57) {
            const regId = opcode - 0x50;
            this.push16(this.getReg16(regId));
            return;
        }
        
        // POP reg16
        if (opcode >= 0x58 && opcode <= 0x5F) {
            const regId = opcode - 0x58;
            const val = this.pop16();
            this.setReg16(regId, val);
            return;
        }

        // Segment PUSH / POP
        if (opcode === 0x1E) { // PUSH DS
            this.push16(this.regs['ds']);
            return;
        }
        if (opcode === 0x06) { // PUSH ES
            this.push16(this.regs['es']);
            return;
        }
        if (opcode === 0x16) { // PUSH SS
            this.push16(this.regs['ss']);
            return;
        }
        if (opcode === 0x0E) { // PUSH CS
            this.push16(this.regs['cs']);
            return;
        }
        if (opcode === 0x1F) { // POP DS
            this.regs['ds'] = this.pop16();
            return;
        }
        if (opcode === 0x07) { // POP ES
            this.regs['es'] = this.pop16();
            return;
        }
        if (opcode === 0x17) { // POP SS
            this.regs['ss'] = this.pop16();
            return;
        }
        
        // INC/DEC reg16
        if (opcode >= 0x40 && opcode <= 0x47) {
            const regId = opcode - 0x40;
            const val = (this.getReg16(regId) + 1) & 0xFFFF;
            this.setReg16(regId, val);
            this.updateFlags(val, true);
            return;
        }
        if (opcode >= 0x48 && opcode <= 0x4F) {
            const regId = opcode - 0x48;
            const val = (this.getReg16(regId) - 1) & 0xFFFF;
            this.setReg16(regId, val);
            this.updateFlags(val, true);
            return;
        }
        
        // LOOP rel8
        if (opcode === 0xE2) {
            let offset = this.ram[this.getIpPhys()];
            if (offset & 0x80) offset -= 256;
            this.regs['ip'] += 1;
            
            const cxVal = (this.regs['cx'] - 1) & 0xFFFF;
            this.regs['cx'] = cxVal;
            if (cxVal !== 0) {
                this.regs['ip'] = (this.regs['ip'] + offset) & 0xFFFF;
            }
            return;
        }
        
        // JCXZ rel8
        if (opcode === 0xE3) {
            let offset = this.ram[this.getIpPhys()];
            if (offset & 0x80) offset -= 256;
            this.regs['ip'] += 1;
            
            if (this.regs['cx'] === 0) {
                this.regs['ip'] = (this.regs['ip'] + offset) & 0xFFFF;
            }
            return;
        }
        
        // ModR/M operations & others
        const modrmOpcodes = [
            0xFE, 0xFF, 0x04, 0x2C, 0x01, 0x03, 0x29, 0x2B, 0x08, 0x09, 0x30, 0x32, 0x31, 0x33, 0x0A, 0x0B, 0x8C, 0x8E, 0x89, 0x8B, 0x88, 0x8A, 0x38, 0x3A, 0x39, 0x3B, 0x80, 0x81, 0x83, 0xC6, 0xC7, 0x3C, 0x3D, 0x05, 0x2D, 0x9A, 0xF6, 0xF7, 0x0C, 0x0D, 0x00, 0x02, 0x20, 0x21, 0x22, 0x23, 0x28, 0x2A
        ];
        
        if (modrmOpcodes.includes(opcode)) {
            // Far Call (0x9A)
            if (opcode === 0x9A) {
                const offset = this.readMem16(this.getIpPhys());
                const segment = this.readMem16(this.getIpPhys() + 2);
                this.regs['ip'] += 4;
                this.push16(this.regs['cs']);
                this.push16(this.regs['ip']);
                this.regs['ip'] = offset;
                this.regs['cs'] = segment;
                return;
            }

            // OR AL, imm8
            if (opcode === 0x0C) {
                const val = this.ram[this.getIpPhys()];
                this.regs['ip'] += 1;
                const al = this.regs['ax'] & 0xFF;
                const res = al | val;
                this.regs['ax'] = (this.regs['ax'] & 0xFF00) | res;
                this.updateFlags(res, false);
                this.regs['cf'] = 0;
                return;
            }

            // OR AX, imm16
            if (opcode === 0x0D) {
                const val = this.readMem16(this.getIpPhys());
                this.regs['ip'] += 2;
                const res = this.regs['ax'] | val;
                this.regs['ax'] = res & 0xFFFF;
                this.updateFlags(res, true);
                this.regs['cf'] = 0;
                return;
            }

            // CMP AL, imm8
            if (opcode === 0x3C) {
                const val = this.ram[this.getIpPhys()];
                this.regs['ip'] += 1;
                const al = this.regs['ax'] & 0xFF;
                const diff = al - val;
                this.regs['cf'] = al < val ? 1 : 0;
                this.updateFlags(diff, false);
                return;
            }
            
            // CMP AX, imm16
            if (opcode === 0x3D) {
                const val = this.readMem16(this.getIpPhys());
                this.regs['ip'] += 2;
                const ax = this.regs['ax'];
                const diff = ax - val;
                this.regs['cf'] = ax < val ? 1 : 0;
                this.updateFlags(diff, true);
                return;
            }

            // ADD AL, imm8
            if (opcode === 0x04) {
                const val = this.ram[this.getIpPhys()];
                this.regs['ip'] += 1;
                const al = this.regs['ax'] & 0xFF;
                const res = al + val;
                this.regs['cf'] = res > 0xFF ? 1 : 0;
                this.regs['ax'] = (this.regs['ax'] & 0xFF00) | (res & 0xFF);
                this.updateFlags(res, false);
                return;
            }

            // SUB AL, imm8
            if (opcode === 0x2C) {
                const val = this.ram[this.getIpPhys()];
                this.regs['ip'] += 1;
                const al = this.regs['ax'] & 0xFF;
                const res = al - val;
                this.regs['cf'] = al < val ? 1 : 0;
                this.regs['ax'] = (this.regs['ax'] & 0xFF00) | (res & 0xFF);
                this.updateFlags(res, false);
                return;
            }

            // ADD AX, imm16
            if (opcode === 0x05) {
                const val = this.readMem16(this.getIpPhys());
                this.regs['ip'] += 2;
                const res = this.regs['ax'] + val;
                this.regs['cf'] = res > 0xFFFF ? 1 : 0;
                this.regs['ax'] = res & 0xFFFF;
                this.updateFlags(this.regs['ax'], true);
                return;
            }

            // SUB AX, imm16
            if (opcode === 0x2D) {
                const val = this.readMem16(this.getIpPhys());
                this.regs['ip'] += 2;
                const res = this.regs['ax'] - val;
                this.regs['cf'] = this.regs['ax'] < val ? 1 : 0;
                this.regs['ax'] = res & 0xFFFF;
                this.updateFlags(this.regs['ax'], true);
                return;
            }

            const { ea, isReg, reg, rm, bytesUsed } = this.decodeModrm(this.getIpPhys());
            this.regs['ip'] += bytesUsed;
            
            // ADD r/m8, reg8
            if (opcode === 0x00) {
                const val = this.getReg8(reg);
                if (isReg) {
                    const srcVal = this.getReg8(rm);
                    const res = srcVal + val;
                    this.setReg8(rm, res & 0xFF);
                    this.updateFlags(res & 0xFF, false);
                    this.regs['cf'] = res > 0xFF ? 1 : 0;
                } else {
                    const srcVal = this.readMem8(ea);
                    const res = srcVal + val;
                    this.writeMem8(ea, res & 0xFF);
                    this.updateFlags(res & 0xFF, false);
                    this.regs['cf'] = res > 0xFF ? 1 : 0;
                }
                return;
            }

            // ADD reg8, r/m8
            if (opcode === 0x02) {
                const val = isReg ? this.getReg8(rm) : this.readMem8(ea);
                const srcVal = this.getReg8(reg);
                const res = srcVal + val;
                this.setReg8(reg, res & 0xFF);
                this.updateFlags(res & 0xFF, false);
                this.regs['cf'] = res > 0xFF ? 1 : 0;
                return;
            }

            // AND r/m8, reg8
            if (opcode === 0x20) {
                const val = this.getReg8(reg);
                let res;
                if (isReg) {
                    res = this.getReg8(rm) & val;
                    this.setReg8(rm, res);
                } else {
                    res = this.readMem8(ea) & val;
                    this.writeMem8(ea, res);
                }
                this.updateFlags(res, false);
                this.regs['cf'] = 0;
                return;
            }

            // AND r/m16, reg16
            if (opcode === 0x21) {
                const val = this.getReg16(reg);
                let res;
                if (isReg) {
                    res = this.getReg16(rm) & val;
                    this.setReg16(rm, res);
                } else {
                    res = this.readMem16(ea) & val;
                    this.writeMem16(ea, res);
                }
                this.updateFlags(res, true);
                this.regs['cf'] = 0;
                return;
            }

            // AND reg8, r/m8
            if (opcode === 0x22) {
                const val = isReg ? this.getReg8(rm) : this.readMem8(ea);
                const res = this.getReg8(reg) & val;
                this.setReg8(reg, res);
                this.updateFlags(res, false);
                this.regs['cf'] = 0;
                return;
            }

            // AND reg16, r/m16
            if (opcode === 0x23) {
                const val = isReg ? this.getReg16(rm) : this.readMem16(ea);
                const res = this.getReg16(reg) & val;
                this.setReg16(reg, res);
                this.updateFlags(res, true);
                this.regs['cf'] = 0;
                return;
            }

            // SUB r/m8, reg8
            if (opcode === 0x28) {
                const val = this.getReg8(reg);
                if (isReg) {
                    const srcVal = this.getReg8(rm);
                    const res = srcVal - val;
                    this.setReg8(rm, res & 0xFF);
                    this.updateFlags(res & 0xFF, false);
                    this.regs['cf'] = srcVal < val ? 1 : 0;
                } else {
                    const srcVal = this.readMem8(ea);
                    const res = srcVal - val;
                    this.writeMem8(ea, res & 0xFF);
                    this.updateFlags(res & 0xFF, false);
                    this.regs['cf'] = srcVal < val ? 1 : 0;
                }
                return;
            }

            // SUB reg8, r/m8
            if (opcode === 0x2A) {
                const val = isReg ? this.getReg8(rm) : this.readMem8(ea);
                const srcVal = this.getReg8(reg);
                const res = srcVal - val;
                this.setReg8(reg, res & 0xFF);
                this.updateFlags(res & 0xFF, false);
                this.regs['cf'] = srcVal < val ? 1 : 0;
                return;
            }

            // MOV r/m16, Sreg
            if (opcode === 0x8C) {
                const sregs = ['es', 'cs', 'ss', 'ds'];
                const val = this.regs[sregs[reg]];
                if (isReg) this.setReg16(rm, val);
                else this.writeMem16(ea, val);
                return;
            }

            // MOV Sreg, r/m16
            if (opcode === 0x8E) {
                const val = isReg ? this.getReg16(rm) : this.readMem16(ea);
                const sregs = ['es', 'cs', 'ss', 'ds'];
                this.regs[sregs[reg]] = val;
                return;
            }
            
            // MOV r/m16, reg16
            if (opcode === 0x89) {
                const val = this.getReg16(reg);
                if (isReg) this.setReg16(rm, val);
                else this.writeMem16(ea, val);
                return;
            }
            
            // MOV reg16, r/m16
            if (opcode === 0x8B) {
                const val = isReg ? this.getReg16(rm) : this.readMem16(ea);
                this.setReg16(reg, val);
                return;
            }
            
            // MOV r/m8, reg8
            if (opcode === 0x88) {
                const val = this.getReg8(reg);
                if (isReg) this.setReg8(rm, val);
                else this.writeMem8(ea, val);
                return;
            }
            
            // MOV reg8, r/m8
            if (opcode === 0x8A) {
                const val = isReg ? this.getReg8(rm) : this.readMem8(ea);
                this.setReg8(reg, val);
                return;
            }
            
            // ADD r/m16, reg16
            if (opcode === 0x01) {
                const val = this.getReg16(reg);
                let res;
                if (isReg) {
                    const srcVal = this.getReg16(rm);
                    res = srcVal + val;
                    this.regs['cf'] = res > 0xFFFF ? 1 : 0;
                    this.setReg16(rm, res);
                } else {
                    const srcVal = this.readMem16(ea);
                    res = srcVal + val;
                    this.regs['cf'] = res > 0xFFFF ? 1 : 0;
                    this.writeMem16(ea, res);
                }
                this.updateFlags(res, true);
                return;
            }

            // ADD reg16, r/m16
            if (opcode === 0x03) {
                const val = isReg ? this.getReg16(rm) : this.readMem16(ea);
                const srcVal = this.getReg16(reg);
                const res = srcVal + val;
                this.regs['cf'] = res > 0xFFFF ? 1 : 0;
                this.setReg16(reg, res);
                this.updateFlags(res, true);
                return;
            }

            // SUB r/m16, reg16
            if (opcode === 0x29) {
                const val = this.getReg16(reg);
                let res;
                if (isReg) {
                    const srcVal = this.getReg16(rm);
                    res = srcVal - val;
                    this.regs['cf'] = srcVal < val ? 1 : 0;
                    this.setReg16(rm, res);
                } else {
                    const srcVal = this.readMem16(ea);
                    res = srcVal - val;
                    this.regs['cf'] = srcVal < val ? 1 : 0;
                    this.writeMem16(ea, res);
                }
                this.updateFlags(res, true);
                return;
            }

            // SUB reg16, r/m16
            if (opcode === 0x2B) {
                const val = isReg ? this.getReg16(rm) : this.readMem16(ea);
                const srcVal = this.getReg16(reg);
                const res = srcVal - val;
                this.regs['cf'] = srcVal < val ? 1 : 0;
                this.setReg16(reg, res);
                this.updateFlags(res, true);
                return;
            }

            // OR r/m8, reg8
            if (opcode === 0x08) {
                const val = this.getReg8(reg);
                let res;
                if (isReg) {
                    res = this.getReg8(rm) | val;
                    this.setReg8(rm, res);
                } else {
                    res = this.readMem8(ea) | val;
                    this.writeMem8(ea, res);
                }
                this.updateFlags(res, false);
                this.regs['cf'] = 0;
                return;
            }

            // OR r/m16, reg16
            if (opcode === 0x09) {
                const val = this.getReg16(reg);
                let res;
                if (isReg) {
                    res = this.getReg16(rm) | val;
                    this.setReg16(rm, res);
                } else {
                    res = this.readMem16(ea) | val;
                    this.writeMem16(ea, res);
                }
                this.updateFlags(res, true);
                this.regs['cf'] = 0;
                return;
            }

            // XOR r/m8, reg8
            if (opcode === 0x30) {
                const val = this.getReg8(reg);
                let res;
                if (isReg) {
                    res = this.getReg8(rm) ^ val;
                    this.setReg8(rm, res);
                } else {
                    res = this.readMem8(ea) ^ val;
                    this.writeMem8(ea, res);
                }
                this.updateFlags(res, false);
                this.regs['cf'] = 0;
                return;
            }

            // XOR reg8, r/m8
            if (opcode === 0x32) {
                const val = isReg ? this.getReg8(rm) : this.readMem8(ea);
                const res = this.getReg8(reg) ^ val;
                this.setReg8(reg, res);
                this.updateFlags(res, false);
                this.regs['cf'] = 0;
                return;
            }

            // XOR r/m16, reg16
            if (opcode === 0x31) {
                const val = this.getReg16(reg);
                let res;
                if (isReg) {
                    res = this.getReg16(rm) ^ val;
                    this.setReg16(rm, res);
                } else {
                    res = this.readMem16(ea) ^ val;
                    this.writeMem16(ea, res);
                }
                this.updateFlags(res, true);
                this.regs['cf'] = 0;
                return;
            }
            
            // XOR reg16, r/m16
            if (opcode === 0x33) {
                const val = isReg ? this.getReg16(rm) : this.readMem16(ea);
                const res = this.getReg16(reg) ^ val;
                this.setReg16(reg, res);
                this.updateFlags(res, true);
                this.regs['cf'] = 0;
                return;
            }

            // OR reg8, r/m8
            if (opcode === 0x0A) {
                const val = isReg ? this.getReg8(rm) : this.readMem8(ea);
                const res = this.getReg8(reg) | val;
                this.setReg8(reg, res);
                this.updateFlags(res, false);
                this.regs['cf'] = 0;
                return;
            }

            // OR reg16, r/m16
            if (opcode === 0x0B) {
                const val = isReg ? this.getReg16(rm) : this.readMem16(ea);
                const res = this.getReg16(reg) | val;
                this.setReg16(reg, res);
                this.updateFlags(res, true);
                this.regs['cf'] = 0;
                return;
            }
            
            // CMP r/m8, reg8
            if (opcode === 0x38) {
                const val1 = isReg ? this.getReg8(rm) : this.readMem8(ea);
                const val2 = this.getReg8(reg);
                const diff = val1 - val2;
                this.regs['cf'] = val1 < val2 ? 1 : 0;
                this.updateFlags(diff, false);
                return;
            }

            // CMP reg8, r/m8
            if (opcode === 0x3A) {
                const val1 = this.getReg8(reg);
                const val2 = isReg ? this.getReg8(rm) : this.readMem8(ea);
                const diff = val1 - val2;
                this.regs['cf'] = val1 < val2 ? 1 : 0;
                this.updateFlags(diff, false);
                return;
            }

            // CMP r/m16, reg16
            if (opcode === 0x39) {
                const val1 = isReg ? this.getReg16(rm) : this.readMem16(ea);
                const val2 = this.getReg16(reg);
                const diff = val1 - val2;
                this.regs['cf'] = val1 < val2 ? 1 : 0;
                this.updateFlags(diff, true);
                return;
            }
            
            // CMP reg16, r/m16
            if (opcode === 0x3B) {
                const val1 = this.getReg16(reg);
                const val2 = isReg ? this.getReg16(rm) : this.readMem16(ea);
                const diff = val1 - val2;
                this.regs['cf'] = val1 < val2 ? 1 : 0;
                this.updateFlags(diff, true);
                return;
            }
            
            // Group 4 (INC/DEC r/m8)
            if (opcode === 0xFE) {
                const val = isReg ? this.getReg8(rm) : this.readMem8(ea);
                let res;
                if (reg === 0) { // INC
                    res = (val + 1) & 0xFF;
                } else if (reg === 1) { // DEC
                    res = (val - 1) & 0xFF;
                } else {
                    this.log("Unimplemented Group 4 reg " + reg, "error");
                    this.halted = true;
                    return;
                }
                if (isReg) this.setReg8(rm, res);
                else this.writeMem8(ea, res);
                this.updateFlags(res, false);
                return;
            }

            // Group 5 (INC/DEC r/m16, PUSH, CALL, JMP)
            if (opcode === 0xFF) {
                if (reg === 0) { // INC r/m16
                    const val = isReg ? this.getReg16(rm) : this.readMem16(ea);
                    const res = (val + 1) & 0xFFFF;
                    if (isReg) this.setReg16(rm, res);
                    else this.writeMem16(ea, res);
                    this.updateFlags(res, true);
                } else if (reg === 1) { // DEC r/m16
                    const val = isReg ? this.getReg16(rm) : this.readMem16(ea);
                    const res = (val - 1) & 0xFFFF;
                    if (isReg) this.setReg16(rm, res);
                    else this.writeMem16(ea, res);
                    this.updateFlags(res, true);
                } else if (reg === 6) { // PUSH r/m16
                    const val = isReg ? this.getReg16(rm) : this.readMem16(ea);
                    this.push16(val);
                } else {
                    this.log("Unimplemented Group 5 reg " + reg, "error");
                    this.halted = true;
                }
                return;
            }

            // ALU r/m8, imm8
            if (opcode === 0x80) {
                const imm = this.ram[this.getIpPhys()];
                this.regs['ip'] += 1;
                const val = isReg ? this.getReg8(rm) : this.readMem8(ea);
                
                if (reg === 7) { // CMP
                    const diff = val - imm;
                    this.regs['cf'] = val < imm ? 1 : 0;
                    this.updateFlags(diff, false);
                } else if (reg === 0) { // ADD
                    const res = val + imm;
                    this.regs['cf'] = res > 0xFF ? 1 : 0;
                    if (isReg) this.setReg8(rm, res);
                    else this.writeMem8(ea, res);
                    this.updateFlags(res, false);
                } else if (reg === 5) { // SUB
                    const res = val - imm;
                    this.regs['cf'] = val < imm ? 1 : 0;
                    if (isReg) this.setReg8(rm, res);
                    else this.writeMem8(ea, res);
                    this.updateFlags(res, false);
                }
                return;
            }
            
            // ALU r/m16, imm16
            if (opcode === 0x81) {
                const imm = this.readMem16(this.getIpPhys());
                this.regs['ip'] += 2;
                const val = isReg ? this.getReg16(rm) : this.readMem16(ea);
                
                if (reg === 7) { // CMP
                    const diff = val - imm;
                    this.regs['cf'] = val < imm ? 1 : 0;
                    this.updateFlags(diff, true);
                } else if (reg === 0) { // ADD
                    const res = val + imm;
                    this.regs['cf'] = res > 0xFFFF ? 1 : 0;
                    if (isReg) this.setReg16(rm, res);
                    else this.writeMem16(ea, res);
                    this.updateFlags(res, true);
                } else if (reg === 5) { // SUB
                    const res = val - imm;
                    this.regs['cf'] = val < imm ? 1 : 0;
                    if (isReg) this.setReg16(rm, res);
                    else this.writeMem16(ea, res);
                    this.updateFlags(res, true);
                }
                return;
            }
            
            // ALU r/m16, imm8 (sign-extended)
            if (opcode === 0x83) {
                let imm = this.ram[this.getIpPhys()];
                if (imm & 0x80) imm -= 256;
                this.regs['ip'] += 1;
                const val = isReg ? this.getReg16(rm) : this.readMem16(ea);
                
                if (reg === 7) { // CMP
                    const diff = (val - imm) & 0xFFFF;
                    const uimm = imm & 0xFFFF;
                    this.regs['cf'] = val < uimm ? 1 : 0;
                    this.updateFlags(diff, true);
                } else if (reg === 0) { // ADD
                    const res = (val + imm) & 0xFFFF;
                    this.regs['cf'] = (val + imm) > 0xFFFF || (val + imm) < 0 ? 1 : 0;
                    if (isReg) this.setReg16(rm, res);
                    else this.writeMem16(ea, res);
                    this.updateFlags(res, true);
                } else if (reg === 5) { // SUB
                    const res = (val - imm) & 0xFFFF;
                    this.regs['cf'] = val < (imm & 0xFFFF) ? 1 : 0;
                    if (isReg) this.setReg16(rm, res);
                    else this.writeMem16(ea, res);
                    this.updateFlags(res, true);
                }
                return;
            }
            
            // MOV r/m8, imm8
            if (opcode === 0xC6) {
                const imm = this.ram[this.getIpPhys()];
                this.regs['ip'] += 1;
                if (isReg) this.setReg8(rm, imm);
                else this.writeMem8(ea, imm);
                return;
            }
            
            // MOV r/m16, imm16
            if (opcode === 0xC7) {
                const imm = this.readMem16(this.getIpPhys());
                this.regs['ip'] += 2;
                if (isReg) this.setReg16(rm, imm);
                else this.writeMem16(ea, imm);
                return;
            }

            // F6 / F7 (MUL, DIV, IDIV, NEG, NOT, TEST)
            if (opcode === 0xF6 || opcode === 0xF7) {
                const is16 = (opcode === 0xF7);
                const val = isReg ? (is16 ? this.getReg16(rm) : this.getReg8(rm)) : (is16 ? this.readMem16(ea) : this.readMem8(ea));
                
                if (reg === 0 || reg === 1) { // TEST
                    if (is16) {
                        const imm = this.readMem16(this.getIpPhys());
                        this.regs['ip'] += 2;
                        const res = val & imm;
                        this.updateFlags(res, true);
                    } else {
                        const imm = this.ram[this.getIpPhys()];
                        this.regs['ip'] += 1;
                        const res = val & imm;
                        this.updateFlags(res, false);
                    }
                    this.regs['cf'] = 0;
                    return;
                }
                if (reg === 2) { // NOT
                    const res = ~val;
                    if (is16) {
                        if (isReg) this.setReg16(rm, res & 0xFFFF);
                        else this.writeMem16(ea, res & 0xFFFF);
                    } else {
                        if (isReg) this.setReg8(rm, res & 0xFF);
                        else this.writeMem8(ea, res & 0xFF);
                    }
                    return;
                }
                if (reg === 3) { // NEG
                    const res = -val;
                    if (is16) {
                        const resVal = res & 0xFFFF;
                        if (isReg) this.setReg16(rm, resVal);
                        else this.writeMem16(ea, resVal);
                        this.updateFlags(resVal, true);
                        this.regs['cf'] = (val & 0xFFFF) === 0 ? 0 : 1;
                    } else {
                        const resVal = res & 0xFF;
                        if (isReg) this.setReg8(rm, resVal);
                        else this.writeMem8(ea, resVal);
                        this.updateFlags(resVal, false);
                        this.regs['cf'] = (val & 0xFF) === 0 ? 0 : 1;
                    }
                    return;
                }
                if (reg === 5) { // IMUL
                    if (is16) {
                        let ax = this.regs['ax'];
                        if (ax & 0x8000) ax -= 65536;
                        let sval = val;
                        if (sval & 0x8000) sval -= 65536;
                        const res = ax * sval;
                        this.regs['ax'] = res & 0xFFFF;
                        this.regs['dx'] = (res >> 16) & 0xFFFF;
                    } else {
                        let al = this.regs['ax'] & 0xFF;
                        if (al & 0x80) al -= 256;
                        let sval = val;
                        if (sval & 0x80) sval -= 256;
                        const res = al * sval;
                        this.regs['ax'] = res & 0xFFFF;
                    }
                    return;
                }
                if (reg === 6) { // IDIV
                    if (is16) {
                        let num = (this.regs['dx'] << 16) | this.regs['ax'];
                        if (num & 0x80000000) num -= 0x100000000;
                        let sval = val;
                        if (sval & 0x8000) sval -= 65536;
                        if (sval === 0) {
                            this.log("Emulator IDIV divided by zero", "error");
                            this.halted = true;
                            return;
                        }
                        const quot = Math.trunc(num / sval);
                        const rem = num % sval;
                        this.regs['ax'] = quot & 0xFFFF;
                        this.regs['dx'] = rem & 0xFFFF;
                    } else {
                        let num = this.regs['ax'];
                        if (num & 0x8000) num -= 65536;
                        let sval = val;
                        if (sval & 0x80) sval -= 256;
                        if (sval === 0) {
                            this.log("Emulator IDIV divided by zero", "error");
                            this.halted = true;
                            return;
                        }
                        const quot = Math.trunc(num / sval);
                        const rem = num % sval;
                        this.regs['ax'] = ((rem & 0xFF) << 8) | (quot & 0xFF);
                    }
                    return;
                }
            }
        }
        
        this.log(`Unimplemented opcode ${opcode.toString(16).toUpperCase()} at CS:IP ${this.regs['cs'].toString(16).padStart(4,'0')}:${(this.regs['ip']-1).toString(16).padStart(4,'0')}`, "error");
        this.halted = true;
        this.running = false;
        this.updateUI();
    }

    handleInterrupt(vector) {
        // VGA Bios Video Services
        if (vector === 0x10) {
            const ah = (this.regs['ax'] >> 8) & 0xFF;
            
            // Teletype character print
            if (ah === 0x0E) {
                const charCode = this.regs['ax'] & 0xFF;
                this.vgaPrintChar(charCode);
                this.renderScreen();
            }
            // Clear screen / Scroll window up
            else if (ah === 0x06) {
                // Clear VRAM (0xB8000 to 0xB8FA0)
                for (let i = 0xB8000; i < 0xB8FA0; i += 2) {
                    this.ram[i] = 0x20;
                    this.ram[i+1] = 0x07;
                }
                this.cursorRow = 0;
                this.cursorCol = 0;
                this.renderScreen();
            }
            // Set cursor position
            else if (ah === 0x02) {
                this.cursorRow = (this.regs['dx'] >> 8) & 0xFF;
                this.cursorCol = this.regs['dx'] & 0xFF;
            }
            // Get cursor position
            else if (ah === 0x03) {
                this.regs['dx'] = (this.cursorRow << 8) | this.cursorCol;
                this.regs['cx'] = 0x0007; // shape
            }
            return;
        }
        
        // Keyboard BIOS Services
        if (vector === 0x16) {
            const ah = (this.regs['ax'] >> 8) & 0xFF;
            
            // Read keystroke (blocking)
            if (ah === 0x00) {
                if (this.keyQueue.length > 0) {
                    const keyWord = this.keyQueue.shift();
                    this.regs['ax'] = keyWord;
                    this.waitingForKey = false;
                } else {
                    // Halt execution and wait for key input
                    this.waitingForKey = true;
                    this.regs['ip'] = (this.regs['ip'] - 2) & 0xFFFF; // Rewind to re-execute INT 16h
                }
            }
            // Check key available (non-blocking)
            else if (ah === 0x01) {
                if (this.keyQueue.length > 0) {
                    this.regs['zf'] = 0; // Key waiting
                    this.regs['ax'] = this.keyQueue[0]; // Peek key and put in AX (like real BIOS!)
                } else {
                    this.regs['zf'] = 1; // No key
                }
            }
            return;
        }
        
        // Disk BIOS Services
        if (vector === 0x13) {
            const ah = (this.regs['ax'] >> 8) & 0xFF;
            
            // Read sectors from disk image
            if (ah === 0x02) {
                const sectorsCount = this.regs['ax'] & 0xFF;
                const cylinder = (this.regs['cx'] >> 8) & 0xFF;
                const sector = this.regs['cx'] & 0x3F;
                const head = (this.regs['dx'] >> 8) & 0xFF;
                
                const lba = (cylinder * 2 + head) * 18 + (sector - 1);
                const diskOffset = lba * 512;
                
                const ramDest = this.getPhysAddr('es', this.regs['bx']);
                const size = sectorsCount * 512;
                
                if (this.diskData) {
                    const chunk = this.diskData.slice(diskOffset, diskOffset + size);
                    for (let i = 0; i < chunk.length; i++) {
                        this.ram[ramDest + i] = chunk[i];
                    }
                    this.regs['cf'] = 0; // success
                    this.regs['ax'] = sectorsCount; // sectors read
                } else {
                    this.log("Disk INT 13h read failed: No disk loaded.", "error");
                    this.regs['cf'] = 1; // failure
                }
            } else if (ah === 0x03) {
                const sectorsCount = this.regs['ax'] & 0xFF;
                const cylinder = (this.regs['cx'] >> 8) & 0xFF;
                const sector = this.regs['cx'] & 0x3F;
                const head = (this.regs['dx'] >> 8) & 0xFF;
                
                const lba = (cylinder * 2 + head) * 18 + (sector - 1);
                const diskOffset = lba * 512;
                
                const ramSrc = this.getPhysAddr('es', this.regs['bx']);
                const size = sectorsCount * 512;
                
                if (this.diskData) {
                    for (let i = 0; i < size; i++) {
                        this.diskData[diskOffset + i] = this.ram[ramSrc + i];
                    }
                    this.regs['cf'] = 0; // success
                    this.regs['ax'] = sectorsCount; // sectors written
                } else {
                    this.log("Disk INT 13h write failed: No disk loaded.", "error");
                    this.regs['cf'] = 1; // failure
                }
            } else if (ah === 0x08) {
                // Get drive parameters
                this.regs['cf'] = 0;
                this.regs['ax'] = 0;
                this.regs['cx'] = (0x4F << 8) | 0x12; // Cyl 79, Sec 18
                this.regs['dx'] = (0x01 << 8) | 0x01; // Head 1, 1 drive
                this.regs['bx'] = 0x0004; // Drive type 4 (1.44MB Floppy)
                this.regs['di'] = 0;
                this.regs['es'] = 0;
            }
            return;
        }
        
        // System APM Services
        if (vector === 0x15) {
            const ax = this.regs['ax'];
            if (ax === 0x5300) { // Check APM
                this.regs['bx'] = 0x504D; // PM
                this.regs['ax'] = 0x0102; // APM 1.2
                this.regs['cf'] = 0;
            } else if (ax === 0x5301) { // Connect APM
                this.regs['cf'] = 0;
            } else if (ax === 0x5308) { // Enable APM
                this.regs['cf'] = 0;
            } else if (ax === 0x5307) { // Set Power State
                const cx = this.regs['cx'];
                if (cx === 0x0003) { // Off
                    this.log("APM Power down request received. System shutdown.", "success");
                    this.running = false;
                    this.halted = true;
                    this.updateUI();
                    
                    // Collapse screen on APM power off
                    const screen = document.getElementById('crtScreen');
                    if (screen) {
                        screen.classList.remove('power-on', 'crt-screen-flicker');
                        screen.classList.add('power-off');
                    }
                }
            }
            return;
        }
        
        // Reboot Services
        if (vector === 0x19) {
            this.log("Interrupt 19h Reboot command received.", "info");
            this.reboot();
            return;
        }

        // System Time Services
        if (vector === 0x1A) {
            const ah = (this.regs['ax'] >> 8) & 0xFF;
            if (ah === 0x00) {
                const ticks = Math.floor(Date.now() * 18.206 / 1000) & 0xFFFFFFFF;
                this.regs['cx'] = (ticks >> 16) & 0xFFFF;
                this.regs['dx'] = ticks & 0xFFFF;
                this.regs['ax'] = 0; // AL = 0
            }
            return;
        }
        
        this.log(`Unimplemented Interrupt Vector ${vector.toString(16).toUpperCase()} at CS:IP ${this.regs['cs'].toString(16).padStart(4,'0')}:${this.regs['ip'].toString(16).padStart(4,'0')}`, "error");
        this.halted = true;
        this.running = false;
        this.updateUI();
    }

    // VGA Screen operations
    vgaPrintChar(charCode) {
        // Carriage return
        if (charCode === 0x0D) {
            this.cursorCol = 0;
            return;
        }
        
        // Newline
        if (charCode === 0x0A) {
            this.cursorRow++;
            if (this.cursorRow >= 25) {
                this.vgaScrollUp();
                this.cursorRow = 24;
            }
            return;
        }
        
        // Backspace
        if (charCode === 0x08) {
            if (this.cursorCol > 0) {
                this.cursorCol--;
            }
            return;
        }
        
        // Standard printable character
        const offset = (this.cursorRow * 80 + this.cursorCol) * 2;
        const vramAddr = 0xB8000 + offset;
        
        this.ram[vramAddr] = charCode;
        this.ram[vramAddr + 1] = 0x07; // standard color (grey on black)
        
        this.cursorCol++;
        if (this.cursorCol >= 80) {
            this.cursorCol = 0;
            this.cursorRow++;
            if (this.cursorRow >= 25) {
                this.vgaScrollUp();
                this.cursorRow = 24;
            }
        }
    }

    vgaScrollUp() {
        const rowSize = 80 * 2;
        // Copy rows 1-24 to 0-23
        for (let row = 1; row < 25; row++) {
            const src = 0xB8000 + row * rowSize;
            const dest = 0xB8000 + (row - 1) * rowSize;
            for (let i = 0; i < rowSize; i++) {
                this.ram[dest + i] = this.ram[src + i];
            }
        }
        // Fill last row with spaces
        const lastRowStart = 0xB8000 + 24 * rowSize;
        for (let i = 0; i < rowSize; i += 2) {
            this.ram[lastRowStart + i] = 0x20;
            this.ram[lastRowStart + i + 1] = 0x07;
        }
    }

    renderScreen() {
        const grid = document.getElementById('terminalGrid');
        if (!grid) return;
        
        // We will build HTML with spans representing characters and colors
        let html = '';
        
        for (let row = 0; row < 25; row++) {
            let rowHtml = '';
            for (let col = 0; col < 80; col++) {
                const offset = (row * 80 + col) * 2;
                const charCode = this.ram[0xB8000 + offset];
                const attr = this.ram[0xB8000 + offset + 1];
                
                let char = String.fromCharCode(charCode);
                if (charCode === 0 || charCode === 0x20) {
                    char = ' '; // replace null or space
                }
                
                // Decode colors
                const fgIndex = attr & 0x0F;
                const bgIndex = (attr >> 4) & 0x0F;
                
                const fg = this.vgaColors[fgIndex];
                
                // Standard escaping for HTML safety
                let escapedChar = char;
                if (char === '<') escapedChar = '&lt;';
                else if (char === '>') escapedChar = '&gt;';
                else if (char === '&') escapedChar = '&amp;';
                
                // CSS Styling for fg/bg
                // If it's standard 0x07 (grey), we just print without extra color style to keep DOM light and match CRT theme color overrides
                const isCursor = (row === this.cursorRow && col === this.cursorCol);
                if (isCursor) {
                    rowHtml += `<span class="blinking-cursor">${escapedChar}</span>`;
                } else if (fgIndex === 7 && bgIndex === 0) {
                    rowHtml += escapedChar;
                } else {
                    rowHtml += `<span style="color: ${fg}">${escapedChar}</span>`;
                }
            }
            html += rowHtml + '\n';
        }
        
        grid.innerHTML = html;
    }

    updateUI() {
        // Registers
        const regs = ['ax', 'bx', 'cx', 'dx', 'si', 'di', 'sp', 'bp', 'cs', 'ds', 'es', 'ss', 'ip'];
        regs.forEach(r => {
            const el = document.getElementById(`reg-${r}`);
            if (el) {
                el.textContent = this.regs[r].toString(16).toUpperCase().padStart(4, '0');
            }
        });
        
        // Flags
        const zf = document.getElementById('flag-zf');
        const cf = document.getElementById('flag-cf');
        const sf = document.getElementById('flag-sf');
        
        if (zf) zf.className = `flag-indicator ${this.regs['zf'] ? 'active' : ''}`;
        if (cf) cf.className = `flag-indicator ${this.regs['cf'] ? 'active' : ''}`;
        if (sf) sf.className = `flag-indicator ${this.regs['sf'] ? 'active' : ''}`;
        
        // Led State
        const led = document.getElementById('statusLed');
        const label = document.getElementById('statusLabel');
        
        if (this.halted) {
            led.className = 'status-led halted';
            label.textContent = "CPU HALTED";
        } else if (this.waitingForKey) {
            led.className = 'status-led paused';
            label.textContent = "WAITING FOR INPUT";
        } else if (this.running) {
            led.className = 'status-led running';
            label.textContent = "SYSTEM RUNNING";
        } else {
            led.className = 'status-led paused';
            label.textContent = "SYSTEM PAUSED";
        }
        
        // Render current disassembly instruction list
        this.renderDisassembly();
    }

    renderDisassembly() {
        const disasmList = document.getElementById('disasmList');
        if (!disasmList) return;
        
        let html = '';
        const ipPhys = this.getIpPhys();
        
        // Render 5 instructions around PC
        // In real mode, it's hard to look backward because x86 has variable instruction lengths.
        // We will just disassemble starting from the current PC and showing the next 4 instructions.
        let tempIp = this.regs['ip'];
        let tempIpPhys = ipPhys;
        
        for (let i = 0; i < 5; i++) {
            if (tempIpPhys >= 0xFFFFF) break;
            
            const currentOp = this.ram[tempIpPhys];
            let instStr = "UNKNOWN / DATA";
            let bytesCount = 1;
            
            // Simple disassembly matching for UI
            if (currentOp === 0xFA) instStr = "cli";
            else if (currentOp === 0xFB) instStr = "sti";
            else if (currentOp === 0xFC) instStr = "cld";
            else if (currentOp === 0xF8) instStr = "clc";
            else if (currentOp === 0xF9) instStr = "stc";
            else if (currentOp === 0xF5) instStr = "cmc";
            else if (currentOp === 0xF4) instStr = "hlt";
            else if (currentOp === 0xAC) instStr = "lodsb";
            else if (currentOp === 0xAA) instStr = "stosb";
            else if (currentOp === 0xC3) instStr = "ret";
            else if (currentOp === 0xCB) instStr = "retf";
            else if (currentOp === 0x98) instStr = "cbw";
            else if (currentOp === 0x99) instStr = "cwd";
            else if (currentOp === 0xCD) {
                const vector = this.ram[tempIpPhys + 1];
                instStr = `int 0x${vector.toString(16).toUpperCase()}`;
                bytesCount = 2;
            } else if (currentOp === 0xEB) {
                let off = this.ram[tempIpPhys + 1];
                if (off & 0x80) off -= 256;
                const dest = (tempIp + 2 + off) & 0xFFFF;
                instStr = `jmp short 0x${dest.toString(16).toUpperCase()}`;
                bytesCount = 2;
            } else if (currentOp === 0xE9) {
                let off = this.ram[tempIpPhys + 1] | (this.ram[tempIpPhys + 2] << 8);
                if (off & 0x8000) off -= 65536;
                const dest = (tempIp + 3 + off) & 0xFFFF;
                instStr = `jmp 0x${dest.toString(16).toUpperCase()}`;
                bytesCount = 3;
            } else if (currentOp === 0xEA) {
                const off = this.ram[tempIpPhys + 1] | (this.ram[tempIpPhys + 2] << 8);
                const seg = this.ram[tempIpPhys + 3] | (this.ram[tempIpPhys + 4] << 8);
                instStr = `jmp far 0x${seg.toString(16).toUpperCase()}:0x${off.toString(16).toUpperCase()}`;
                bytesCount = 5;
            } else if (currentOp === 0xE8) {
                let off = this.ram[tempIpPhys + 1] | (this.ram[tempIpPhys + 2] << 8);
                if (off & 0x8000) off -= 65536;
                const dest = (tempIp + 3 + off) & 0xFFFF;
                instStr = `call 0x${dest.toString(16).toUpperCase()}`;
                bytesCount = 3;
            } else if (currentOp >= 0xB8 && currentOp <= 0xBF) {
                const reg = ['ax', 'cx', 'dx', 'bx', 'sp', 'bp', 'si', 'di'][currentOp - 0xB8];
                const imm = this.ram[tempIpPhys + 1] | (this.ram[tempIpPhys + 2] << 8);
                instStr = `mov ${reg}, 0x${imm.toString(16).toUpperCase()}`;
                bytesCount = 3;
            } else if (currentOp >= 0xB0 && currentOp <= 0xB7) {
                const reg = ['al', 'cl', 'dl', 'bl', 'ah', 'ch', 'dh', 'bh'][currentOp - 0xB0];
                const imm = this.ram[tempIpPhys + 1];
                instStr = `mov ${reg}, 0x${imm.toString(16).toUpperCase()}`;
                bytesCount = 2;
            } else if (currentOp === 0xA0) {
                const off = this.ram[tempIpPhys + 1] | (this.ram[tempIpPhys + 2] << 8);
                instStr = `mov al, [0x${off.toString(16).toUpperCase()}]`;
                bytesCount = 3;
            } else if (currentOp === 0xA1) {
                const off = this.ram[tempIpPhys + 1] | (this.ram[tempIpPhys + 2] << 8);
                instStr = `mov ax, [0x${off.toString(16).toUpperCase()}]`;
                bytesCount = 3;
            } else if (currentOp === 0xA2) {
                const off = this.ram[tempIpPhys + 1] | (this.ram[tempIpPhys + 2] << 8);
                instStr = `mov [0x${off.toString(16).toUpperCase()}], al`;
                bytesCount = 3;
            } else if (currentOp === 0xA3) {
                const off = this.ram[tempIpPhys + 1] | (this.ram[tempIpPhys + 2] << 8);
                instStr = `mov [0x${off.toString(16).toUpperCase()}], ax`;
                bytesCount = 3;
            } else if (currentOp >= 0x70 && currentOp <= 0x7F) {
                const cond = ['jo', 'jno', 'jb', 'jae', 'je', 'jne', 'jbe', 'ja', 'js', 'jns', 'jp', 'jnp', 'jl', 'jge', 'jle', 'jg'][currentOp - 0x70];
                let off = this.ram[tempIpPhys + 1];
                if (off & 0x80) off -= 256;
                const dest = (tempIp + 2 + off) & 0xFFFF;
                instStr = `${cond} 0x${dest.toString(16).toUpperCase()}`;
                bytesCount = 2;
            } else if (currentOp === 0x0F) {
                const nextOp = this.ram[tempIpPhys + 1];
                if (nextOp >= 0x80 && nextOp <= 0x8F) {
                    const cond = ['jo', 'jno', 'jb', 'jae', 'je', 'jne', 'jbe', 'ja', 'js', 'jns', 'jp', 'jnp', 'jl', 'jge', 'jle', 'jg'][nextOp - 0x80];
                    let off = this.ram[tempIpPhys + 2] | (this.ram[tempIpPhys + 3] << 8);
                    if (off & 0x8000) off -= 65536;
                    const dest = (tempIp + 4 + off) & 0xFFFF;
                    instStr = `${cond} near 0x${dest.toString(16).toUpperCase()}`;
                    bytesCount = 4;
                } else {
                    instStr = `db 0x0F, 0x${nextOp.toString(16).toUpperCase()}`;
                    bytesCount = 2;
                }
            } else if (currentOp >= 0x50 && currentOp <= 0x57) {
                const reg = ['ax', 'cx', 'dx', 'bx', 'sp', 'bp', 'si', 'di'][currentOp - 0x50];
                instStr = `push ${reg}`;
                bytesCount = 1;
            } else if (currentOp >= 0x58 && currentOp <= 0x5F) {
                const reg = ['ax', 'cx', 'dx', 'bx', 'sp', 'bp', 'si', 'di'][currentOp - 0x58];
                instStr = `pop ${reg}`;
                bytesCount = 1;
            } else if (currentOp === 0x1E) {
                instStr = "push ds";
                bytesCount = 1;
            } else if (currentOp === 0x06) {
                instStr = "push es";
                bytesCount = 1;
            } else if (currentOp === 0x16) {
                instStr = "push ss";
                bytesCount = 1;
            } else if (currentOp === 0x0E) {
                instStr = "push cs";
                bytesCount = 1;
            } else if (currentOp === 0x1F) {
                instStr = "pop ds";
                bytesCount = 1;
            } else if (currentOp === 0x07) {
                instStr = "pop es";
                bytesCount = 1;
            } else if (currentOp === 0x17) {
                instStr = "pop ss";
                bytesCount = 1;
            } else if (currentOp === 0xE2) {
                let off = this.ram[tempIpPhys + 1];
                if (off & 0x80) off -= 256;
                const dest = (tempIp + 2 + off) & 0xFFFF;
                instStr = `loop 0x${dest.toString(16).toUpperCase()}`;
                bytesCount = 2;
            } else if (currentOp === 0xE3) {
                let off = this.ram[tempIpPhys + 1];
                if (off & 0x80) off -= 256;
                const dest = (tempIp + 2 + off) & 0xFFFF;
                instStr = `jcxz 0x${dest.toString(16).toUpperCase()}`;
                bytesCount = 2;
            } else if (currentOp === 0x3C) {
                const imm = this.ram[tempIpPhys + 1];
                instStr = `cmp al, 0x${imm.toString(16).toUpperCase()}`;
                bytesCount = 2;
            } else if (currentOp === 0x3D) {
                const imm = this.ram[tempIpPhys + 1] | (this.ram[tempIpPhys + 2] << 8);
                instStr = `cmp ax, 0x${imm.toString(16).toUpperCase()}`;
                bytesCount = 3;
            } else if (currentOp === 0x0C) {
                const imm = this.ram[tempIpPhys + 1];
                instStr = `or al, 0x${imm.toString(16).toUpperCase()}`;
                bytesCount = 2;
            } else if (currentOp === 0x0D) {
                const imm = this.ram[tempIpPhys + 1] | (this.ram[tempIpPhys + 2] << 8);
                instStr = `or ax, 0x${imm.toString(16).toUpperCase()}`;
                bytesCount = 3;
            } else if (currentOp === 0x04) {
                const imm = this.ram[tempIpPhys + 1];
                instStr = `add al, 0x${imm.toString(16).toUpperCase()}`;
                bytesCount = 2;
            } else if (currentOp === 0x2C) {
                const imm = this.ram[tempIpPhys + 1];
                instStr = `sub al, 0x${imm.toString(16).toUpperCase()}`;
                bytesCount = 2;
            } else if (currentOp === 0xFE) {
                const next = this.ram[tempIpPhys + 1];
                const op = ((next >> 3) & 7) === 0 ? "inc" : "dec";
                instStr = `${op} modrm8 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0xFF) {
                const next = this.ram[tempIpPhys + 1];
                const op = ((next >> 3) & 7) === 0 ? "inc" : "dec";
                instStr = `${op} modrm16 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0x38) {
                const next = this.ram[tempIpPhys + 1];
                if (next === 0xE0) instStr = "cmp al, ah";
                else instStr = `cmp modrm8 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0x3A) {
                const next = this.ram[tempIpPhys + 1];
                instStr = `cmp reg8, modrm8 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0x30) {
                const next = this.ram[tempIpPhys + 1];
                if (next === 0xC0) instStr = "xor al, al";
                else instStr = `xor modrm8 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0x32) {
                const next = this.ram[tempIpPhys + 1];
                instStr = `xor reg8, modrm8 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0x31) {
                const next = this.ram[tempIpPhys + 1];
                if (next === 0xC0) instStr = "xor ax, ax";
                else instStr = `xor modrm 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0x0A) {
                const next = this.ram[tempIpPhys + 1];
                if (next === 0xC0) instStr = "or al, al";
                else instStr = `or modrm 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0x09) {
                const next = this.ram[tempIpPhys + 1];
                if (next === 0xC0) instStr = "or ax, ax";
                else instStr = `or modrm16 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0x0B) {
                const next = this.ram[tempIpPhys + 1];
                instStr = `or reg16, modrm16 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0x00) {
                const next = this.ram[tempIpPhys + 1];
                instStr = `add modrm8, reg8 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0x02) {
                const next = this.ram[tempIpPhys + 1];
                instStr = `add reg8, modrm8 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0x20) {
                const next = this.ram[tempIpPhys + 1];
                instStr = `and modrm8, reg8 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0x21) {
                const next = this.ram[tempIpPhys + 1];
                instStr = `and modrm16, reg16 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0x22) {
                const next = this.ram[tempIpPhys + 1];
                instStr = `and reg8, modrm8 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0x23) {
                const next = this.ram[tempIpPhys + 1];
                instStr = `and reg16, modrm16 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0x28) {
                const next = this.ram[tempIpPhys + 1];
                instStr = `sub modrm8, reg8 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0x2A) {
                const next = this.ram[tempIpPhys + 1];
                instStr = `sub reg8, modrm8 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0x01) {
                const next = this.ram[tempIpPhys + 1];
                instStr = `add modrm16, reg16 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0x03) {
                const next = this.ram[tempIpPhys + 1];
                instStr = `add reg16, modrm16 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0x29) {
                const next = this.ram[tempIpPhys + 1];
                if (next === 0xC2) instStr = "sub dx, ax";
                else instStr = `sub modrm16, reg16 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0x2B) {
                const next = this.ram[tempIpPhys + 1];
                instStr = `sub reg16, modrm16 0x${next.toString(16)}`;
                bytesCount = 2;
            } else if (currentOp === 0xF6) {
                const next = this.ram[tempIpPhys + 1];
                const r = (next >> 3) & 7;
                if (r === 0 || r === 1) {
                    const imm = this.ram[tempIpPhys + 2];
                    instStr = `test modrm8 0x${next.toString(16)}, 0x${imm.toString(16).toUpperCase()}`;
                    bytesCount = 3;
                } else {
                    const op = ["test", "test", "not", "neg", "mul", "imul", "div", "idiv"][r];
                    instStr = `${op} modrm8 0x${next.toString(16)}`;
                    bytesCount = 2;
                }
            } else if (currentOp === 0xF7) {
                const next = this.ram[tempIpPhys + 1];
                const r = (next >> 3) & 7;
                if (r === 0 || r === 1) {
                    const imm = this.ram[tempIpPhys + 2] | (this.ram[tempIpPhys + 3] << 8);
                    instStr = `test modrm16 0x${next.toString(16)}, 0x${imm.toString(16).toUpperCase()}`;
                    bytesCount = 4;
                } else {
                    const op = ["test", "test", "not", "neg", "mul", "imul", "div", "idiv"][r];
                    instStr = `${op} modrm16 0x${next.toString(16)}`;
                    bytesCount = 2;
                }
            } else if (currentOp === 0x8E) {
                const next = this.ram[tempIpPhys + 1];
                const sreg = ['es', 'cs', 'ss', 'ds'][(next >> 3) & 3];
                const rmReg = ['ax', 'cx', 'dx', 'bx', 'sp', 'bp', 'si', 'di'][next & 7];
                instStr = `mov ${sreg}, ${rmReg}`;
                bytesCount = 2;
            }
            
            // Format bytes
            let bytesStr = '';
            for (let j = 0; j < bytesCount; j++) {
                bytesStr += this.ram[tempIpPhys + j].toString(16).toUpperCase().padStart(2, '0') + ' ';
            }
            
            const isCurrent = i === 0;
            html += `
                <div class="disasm-line ${isCurrent ? 'current' : ''}">
                    <span class="disasm-addr">${this.regs['cs'].toString(16).toUpperCase().padStart(4,'0')}:${tempIp.toString(16).toUpperCase().padStart(4,'0')}</span>
                    <span class="disasm-bytes">${bytesStr.trim()}</span>
                    <span class="disasm-inst">${instStr}</span>
                </div>
            `;
            
            tempIp += bytesCount;
            tempIpPhys += bytesCount;
        }
        
        disasmList.innerHTML = html;
    }

    pushKey(keyWord) {
        // Track the current typed string for history
        const ascii = keyWord & 0xFF;
        if (ascii === 0x0D) {
            if (this.currentInput.trim().length > 0) {
                this.cmdHistory.push(this.currentInput);
                if (this.cmdHistory.length > 50) {
                    this.cmdHistory.shift();
                }
            }
            this.currentInput = "";
            this.historyIndex = this.cmdHistory.length;
            this.localCursorOffset = 0;
        } else if (ascii === 0x08) {
            if (this.currentInput.length > 0) {
                this.currentInput = this.currentInput.slice(0, -1);
                this.localCursorOffset = this.currentInput.length;
            }
        } else if (ascii >= 32 && ascii <= 126) {
            this.currentInput += String.fromCharCode(ascii);
            this.localCursorOffset = this.currentInput.length;
        }

        this.keyQueue.push(keyWord);
        if (this.waitingForKey) {
            this.waitingForKey = false;
            this.step();
            this.updateUI();
            
            // If running state, resume run loop
            if (this.running) {
                runLoop();
            }
        }
    }

    handleHistoryUp() {
        if (this.cmdHistory.length === 0) return;
        
        if (this.historyIndex === -1) {
            this.historyIndex = this.cmdHistory.length;
        }
        
        if (this.historyIndex > 0) {
            this.historyIndex--;
            this.replaceCurrentInput(this.cmdHistory[this.historyIndex]);
        }
    }

    handleHistoryDown() {
        if (this.cmdHistory.length === 0) return;
        
        if (this.historyIndex < this.cmdHistory.length) {
            this.historyIndex++;
            if (this.historyIndex === this.cmdHistory.length) {
                this.replaceCurrentInput("");
            } else {
                this.replaceCurrentInput(this.cmdHistory[this.historyIndex]);
            }
        }
    }

    replaceCurrentInput(newInput) {
        // Clear RAM and VRAM using previous length
        const currentLength = this.regs['cx'] || 0;
        const originalDi = this.regs['di'] || 0;
        const baseOffset = (originalDi - currentLength) & 0xFFFF;
        const baseAddr = this.getPhysAddr('es', baseOffset);
        
        this.currentInput = newInput;
        this.localCursorOffset = newInput.length;
        
        // Write to RAM
        for (let i = 0; i < newInput.length; i++) {
            this.writeMem8(baseAddr + i, newInput.charCodeAt(i));
        }
        this.writeMem8(baseAddr + newInput.length, 0);
        
        // Update registers
        this.regs['cx'] = newInput.length;
        this.regs['di'] = (baseOffset + newInput.length) & 0xFFFF;
        
        // Update VRAM
        this.syncBufferToVRAM();
        
        // Update cursor
        this.cursorCol = 9 + this.localCursorOffset;
        
        this.updateUI();
        this.renderScreen();
    }

    handleCursorLeft() {
        if (this.localCursorOffset > 0) {
            this.localCursorOffset--;
            this.cursorCol--;
            this.renderScreen();
        }
    }

    handleCursorRight() {
        if (this.localCursorOffset < this.currentInput.length) {
            this.localCursorOffset++;
            this.cursorCol++;
            this.renderScreen();
        }
    }

    handlePrintableInline(ascii) {
        if (this.localCursorOffset === this.currentInput.length) {
            this.pushKey(ascii);
        } else {
            // Insert character at cursor offset
            this.currentInput = this.currentInput.slice(0, this.localCursorOffset) + String.fromCharCode(ascii) + this.currentInput.slice(this.localCursorOffset);
            this.localCursorOffset++;
            this.syncBufferToRAM();
            this.syncBufferToVRAM();
            this.cursorCol = 9 + this.localCursorOffset;
            this.renderScreen();
        }
    }

    handleBackspaceInline() {
        if (this.localCursorOffset > 0) {
            this.currentInput = this.currentInput.slice(0, this.localCursorOffset - 1) + this.currentInput.slice(this.localCursorOffset);
            this.localCursorOffset--;
            this.syncBufferToRAM();
            this.syncBufferToVRAM();
            this.cursorCol = 9 + this.localCursorOffset;
            this.renderScreen();
        }
    }

    handleDeleteInline() {
        if (this.localCursorOffset < this.currentInput.length) {
            this.currentInput = this.currentInput.slice(0, this.localCursorOffset) + this.currentInput.slice(this.localCursorOffset + 1);
            this.syncBufferToRAM();
            this.syncBufferToVRAM();
            this.cursorCol = 9 + this.localCursorOffset;
            this.renderScreen();
        }
    }

    syncBufferToRAM() {
        const originalCx = this.regs['cx'] || 0;
        const originalDi = this.regs['di'] || 0;
        const baseOffset = (originalDi - originalCx) & 0xFFFF;
        const baseAddr = this.getPhysAddr('es', baseOffset);
        
        for (let i = 0; i < this.currentInput.length; i++) {
            this.writeMem8(baseAddr + i, this.currentInput.charCodeAt(i));
        }
        this.writeMem8(baseAddr + this.currentInput.length, 0); // null terminate
        
        this.regs['cx'] = this.currentInput.length;
        this.regs['di'] = (baseOffset + this.currentInput.length) & 0xFFFF;
        this.updateUI();
    }

    syncBufferToVRAM() {
        const rowStartOffset = (this.cursorRow * 80) * 2;
        // Clear command line (from column 9 to 80)
        for (let col = 9; col < 80; col++) {
            this.ram[0xB8000 + rowStartOffset + col * 2] = 0x20; // space
            this.ram[0xB8000 + rowStartOffset + col * 2 + 1] = 0x07;
        }
        // Write new string
        for (let i = 0; i < this.currentInput.length; i++) {
            this.ram[0xB8000 + rowStartOffset + (9 + i) * 2] = this.currentInput.charCodeAt(i);
        }
    }
}

// =====================================================================
// CRT Monitor Static Noise Overlay Effect
// =====================================================================
class CRTStaticEffect {
    constructor(canvasId) {
        this.canvas = document.getElementById(canvasId);
        if (!this.canvas) return;
        this.ctx = this.canvas.getContext('2d');
        
        // Offscreen canvas for pixelated retro noise grid
        this.offscreenCanvas = document.createElement('canvas');
        this.offscreenCanvas.width = 256;
        this.offscreenCanvas.height = 160;
        this.offscreenCtx = this.offscreenCanvas.getContext('2d');
        
        // Second offscreen canvas for applying wave distortions
        this.distortedCanvas = document.createElement('canvas');
        this.distortedCanvas.width = 256;
        this.distortedCanvas.height = 160;
        this.distortedCtx = this.distortedCanvas.getContext('2d');
        
        this.opacity = 0.08; // slightly higher base opacity for a more pronounced analog feel
        this.themeColor = '#33ff33'; // default green
        
        // Dual rolling hum bar variables (simulates AC line interference and scan hum)
        this.humBarY = 0;
        this.humBarSpeed = 0.25;
        this.humBarHeight = 35;
        
        this.humBar2Y = 40;
        this.humBar2Speed = 0.7; // faster, thinner secondary bar
        this.humBar2Height = 15;
        
        this.isPowerCycle = false;
        
        this.resize();
        window.addEventListener('resize', () => this.resize());
        
        // Start animation loop
        this.start();
    }
    
    resize() {
        if (!this.canvas) return;
        const rect = this.canvas.parentElement.getBoundingClientRect();
        this.canvas.width = rect.width || 320;
        this.canvas.height = rect.height || 240;
    }
    
    setThemeColor(color) {
        this.themeColor = color;
    }
    
    setOpacity(opacity) {
        this.opacity = opacity;
    }
    
    generateNoise() {
        const width = this.offscreenCanvas.width;
        const height = this.offscreenCanvas.height;
        const imgData = this.offscreenCtx.createImageData(width, height);
        const data = imgData.data;
        
        // Parse hex color to rgb
        let rVal = 51, gVal = 255, bVal = 51;
        if (this.themeColor.startsWith('#')) {
            const hex = this.themeColor.slice(1);
            if (hex.length === 6) {
                rVal = parseInt(hex.slice(0, 2), 16);
                gVal = parseInt(hex.slice(2, 4), 16);
                bVal = parseInt(hex.slice(4, 6), 16);
            }
        }
        
        // Move hum bars down
        this.humBarY += this.humBarSpeed;
        if (this.humBarY > height) this.humBarY = -this.humBarHeight;
        
        this.humBar2Y += this.humBar2Speed;
        if (this.humBar2Y > height) this.humBar2Y = -this.humBar2Height;
        
        // Occasional random horizontal radio frequency interference (RFI) streaks
        let rfiY = -1;
        let rfiHeight = 0;
        let rfiIntensity = 0;
        if (Math.random() < 0.25) {
            rfiY = Math.floor(Math.random() * height);
            rfiHeight = Math.floor(Math.random() * 3) + 1; // 1-3 pixels thick
            rfiIntensity = Math.random() * 0.8 + 0.2;
        }
        
        for (let y = 0; y < height; y++) {
            // Hum bar 1 modulation (Slow, thick AC Hum)
            let humIntensity1 = 0;
            const distToHum1 = Math.abs(y - this.humBarY);
            if (distToHum1 < this.humBarHeight) {
                const factor = Math.cos((distToHum1 / this.humBarHeight) * Math.PI * 0.5);
                humIntensity1 = factor * 0.5;
            }
            
            // Hum bar 2 modulation (Fast, thin scan ripple)
            let humIntensity2 = 0;
            const distToHum2 = Math.abs(y - this.humBar2Y);
            if (distToHum2 < this.humBar2Height) {
                const factor = Math.cos((distToHum2 / this.humBar2Height) * Math.PI * 0.5);
                humIntensity2 = factor * 0.45;
            }
            
            // Combined hum intensity
            const combinedHum = 1.0 + humIntensity1 + humIntensity2;
            
            // RFI line modulation
            let rfiMod = 1.0;
            if (rfiY !== -1 && y >= rfiY && y < rfiY + rfiHeight) {
                rfiMod = 1.0 + rfiIntensity * (Math.random() * 2.0);
            }
            
            for (let x = 0; x < width; x++) {
                const idx = (y * width + x) * 4;
                
                // Base noise grain
                const rand = Math.random();
                let grain = rand * 255 * combinedHum * rfiMod;
                
                // Sony Trinitron style Aperture Grille simulation (phosphor vertical columns)
                if (x % 3 === 0) {
                    grain *= 0.72; // slight shadow mask effect
                }
                
                // Colorized grain mapping
                data[idx] = Math.min(255, rVal * (grain / 255));
                data[idx + 1] = Math.min(255, gVal * (grain / 255));
                data[idx + 2] = Math.min(255, bVal * (grain / 255));
                
                // High density alpha mask with random pixel dropouts
                data[idx + 3] = rand > 0.42 ? 255 : 0; 
            }
        }
        this.offscreenCtx.putImageData(imgData, 0, 0);
    }
    
    render() {
        if (!this.canvas || !this.ctx || this.isPowerCycle) return;
        
        // 1. Generate new frame of phosphor noise static
        this.generateNoise();
        
        // 2. Perform line-by-line sync distortion (H-Sync weave wave and random tear lines)
        this.distortedCtx.clearRect(0, 0, 256, 160);
        
        const time = Date.now() * 0.007;
        
        for (let y = 0; y < 160; y++) {
            // Sinusoidal electromagnetic wave warping (horizontal hold deflection)
            // We increase wave amplitude near the top of the monitor area to simulate sync lag
            const topFactor = 1.5 - (y / 160) * 0.9;
            const wave = Math.sin(y * 0.06 + time) * Math.cos(y * 0.02 - time * 0.35) * topFactor * 1.5;
            
            // Random horizontal scanline tears (micro h-sync losses)
            let jitter = 0;
            const rand = Math.random();
            if (rand < 0.012) {
                // Small micro-tear
                jitter = (Math.random() - 0.5) * 3.5;
            } else if (rand < 0.001) {
                // Large sync rip
                jitter = (Math.random() - 0.5) * 14.0;
            }
            
            const dx = wave + jitter;
            
            this.distortedCtx.drawImage(
                this.offscreenCanvas,
                0, y, 256, 1,
                dx, y, 256, 1
            );
        }
        
        // 3. Render distorted offscreen buffer stretched to main canvas size
        this.ctx.clearRect(0, 0, this.canvas.width, this.canvas.height);
        this.ctx.imageSmoothingEnabled = false;
        this.ctx.drawImage(this.distortedCanvas, 0, 0, this.canvas.width, this.canvas.height);
        
        // 4. Programmatic high-frequency tube refresh flicker
        const currentOpacity = this.opacity * (0.75 + Math.random() * 0.5);
        this.canvas.style.opacity = currentOpacity;
    }
    
    start() {
        const tick = () => {
            this.render();
            requestAnimationFrame(tick);
        };
        requestAnimationFrame(tick);
    }
    
    triggerPowerCycle(callback) {
        const screen = document.getElementById('crtScreen');
        if (!screen) {
            if (callback) callback();
            return;
        }
        
        this.isPowerCycle = true;
        screen.classList.remove('power-on', 'crt-screen-flicker');
        screen.classList.add('power-off');
        
        // During power-off collapse, render full-amplitude white-noise glitch
        let glitchFrames = 0;
        const glitchInterval = setInterval(() => {
            if (!this.canvas || !this.ctx) return;
            const w = this.canvas.width;
            const h = this.canvas.height;
            const imgData = this.ctx.createImageData(w, h);
            for (let i = 0; i < imgData.data.length; i += 4) {
                const val = Math.random() * 255;
                imgData.data[i] = val;
                imgData.data[i+1] = val;
                imgData.data[i+2] = val;
                imgData.data[i+3] = 255;
            }
            this.ctx.putImageData(imgData, 0, 0);
            
            glitchFrames++;
        }, 30);
        
        setTimeout(() => {
            clearInterval(glitchInterval);
            this.isPowerCycle = false;
            
            if (callback) callback();
            
            // Re-power on screen sequence
            setTimeout(() => {
                screen.classList.remove('power-off');
                screen.classList.add('power-on');
                
                setTimeout(() => {
                    screen.classList.remove('power-on');
                    screen.classList.add('crt-screen-flicker');
                }, 600);
            }, 250);
            
        }, 500);
    }
}

// Initialise App
const emulator = new WebX86Emulator();
window.crtStaticEffect = new CRTStaticEffect('crtStatic');
let runInterval = null;
let cpuSpeed = 1000; // default Hz

// Set clock time
function updateClock() {
    const clock = document.getElementById('clockDisplay');
    if (clock) {
        const now = new Date();
        clock.textContent = now.toISOString().replace('T', ' ').slice(0, 19);
    }
}
setInterval(updateClock, 1000);
updateClock();

// Theme change handler
const themeSelect = document.getElementById('colorTheme');
if (themeSelect) {
    themeSelect.addEventListener('change', (e) => {
        const screen = document.getElementById('crtScreen');
        screen.className = `crt-screen ${e.target.value}`;
        
        // Update styling properties
        const root = document.documentElement;
        if (e.target.value === 'phosphor-green') {
            root.style.setProperty('--theme-color', 'var(--neon-green)');
            root.style.setProperty('--theme-glow', 'var(--neon-green-glow)');
            if (window.crtStaticEffect) window.crtStaticEffect.setThemeColor('#33ff33');
        } else if (e.target.value === 'classic-amber') {
            root.style.setProperty('--theme-color', 'var(--neon-amber)');
            root.style.setProperty('--theme-glow', 'var(--neon-amber-glow)');
            if (window.crtStaticEffect) window.crtStaticEffect.setThemeColor('#ffb000');
        } else if (e.target.value === 'cyber-cyan') {
            root.style.setProperty('--theme-color', 'var(--neon-cyan)');
            root.style.setProperty('--theme-glow', 'var(--neon-cyan-glow)');
            if (window.crtStaticEffect) window.crtStaticEffect.setThemeColor('#00f0ff');
        }
    });
}

// Keyboard input capture
const captureZone = document.getElementById('keyboardCaptureZone');
const crtScreen = document.getElementById('crtScreen');
let keyboardCaptured = false;

function toggleCapture(forceState = null) {
    keyboardCaptured = forceState !== null ? forceState : !keyboardCaptured;
    const captureStatusElement = document.getElementById('captureStatus');
    if (keyboardCaptured) {
        if (captureZone) captureZone.classList.add('active');
        if (captureStatusElement) {
            captureStatusElement.textContent = 'CAPTURING INPUT';
            captureStatusElement.style.background = '#22c55e';
        }
        const grid = document.getElementById('terminalGrid');
        if (grid) grid.focus();
    } else {
        if (captureZone) captureZone.classList.remove('active');
        if (captureStatusElement) {
            captureStatusElement.textContent = 'NOT CAPTURING';
            captureStatusElement.style.background = '#ef4444';
        }
    }
}

if (captureZone) {
    captureZone.addEventListener('click', (e) => {
        e.stopPropagation();
        toggleCapture();
    });
}
if (crtScreen) {
    crtScreen.addEventListener('click', (e) => {
        e.stopPropagation();
        toggleCapture(true); // Clicking the screen always captures input
    });
}

document.addEventListener('keydown', (e) => {
    if (!keyboardCaptured) return;
    
    // Disable standard browser short-cuts inside terminal
    if (e.key === 'Backspace' || e.key === 'Tab' || e.key === 'Enter' || e.key === 'Delete' || e.key.startsWith('Arrow') || e.key === ' ') {
        e.preventDefault();
    }
    

    
    // Fallback normal key handling for programs/bootloader
    const scanCodes = {
        'Escape': 0x01,
        'Digit1': 0x02, 'Digit2': 0x03, 'Digit3': 0x04, 'Digit4': 0x05, 'Digit5': 0x06,
        'Digit6': 0x07, 'Digit7': 0x08, 'Digit8': 0x09, 'Digit9': 0x0A, 'Digit0': 0x0B,
        'Minus': 0x0C, 'Equal': 0x0D, 'Backspace': 0x0E,
        'Tab': 0x0F, 'KeyQ': 0x10, 'KeyW': 0x11, 'KeyE': 0x12, 'KeyR': 0x13, 'KeyT': 0x14,
        'KeyY': 0x15, 'KeyU': 0x16, 'KeyI': 0x17, 'KeyO': 0x18, 'KeyP': 0x19,
        'BracketLeft': 0x1A, 'BracketRight': 0x1B, 'Enter': 0x1C,
        'ControlLeft': 0x1D, 'KeyA': 0x1E, 'KeyS': 0x1F, 'KeyD': 0x20, 'KeyF': 0x21,
        'KeyG': 0x22, 'KeyH': 0x23, 'KeyJ': 0x24, 'KeyK': 0x25, 'KeyL': 0x26,
        'Semicolon': 0x27, 'Quote': 0x28, 'Backquote': 0x29, 'ShiftLeft': 0x2A,
        'Backslash': 0x2B, 'KeyZ': 0x2C, 'KeyX': 0x2D, 'KeyC': 0x2E, 'KeyV': 0x2F,
        'KeyB': 0x30, 'KeyN': 0x31, 'KeyM': 0x32, 'Comma': 0x33, 'Period': 0x34,
        'Slash': 0x35, 'ShiftRight': 0x36, 'NumpadMultiply': 0x37, 'AltLeft': 0x38,
        'Space': 0x39, 'CapsLock': 0x3A,
        'F1': 0x3B, 'F2': 0x3C, 'F3': 0x3D, 'F4': 0x3E, 'F5': 0x3F,
        'F6': 0x40, 'F7': 0x41, 'F8': 0x42, 'F9': 0x43, 'F10': 0x44,
        'NumLock': 0x45, 'ScrollLock': 0x46,
        'Numpad7': 0x47, 'Numpad8': 0x48, 'Numpad9': 0x49, 'NumpadSubtract': 0x4A,
        'Numpad4': 0x4B, 'Numpad5': 0x4C, 'Numpad6': 0x4D, 'NumpadAdd': 0x4E,
        'Numpad1': 0x4F, 'Numpad2': 0x50, 'Numpad3': 0x51, 'Numpad0': 0x52, 'NumpadDecimal': 0x53,
        'F11': 0x57, 'F12': 0x58,
        'ArrowUp': 0x48, 'ArrowDown': 0x50, 'ArrowLeft': 0x4B, 'ArrowRight': 0x4D
    };

    let scanCode = scanCodes[e.code] || 0;
    let ascii = 0;
    
    if (e.key === 'Enter') {
        ascii = 0x0D;
    } else if (e.key === 'Backspace' || e.key === 'Delete') {
        ascii = 0x08;
    } else if (e.key === 'Escape') {
        ascii = 0x1B;
    } else if (e.key === 'Tab') {
        ascii = 0x09;
    } else if (e.key === 'ArrowUp' || e.key === 'ArrowDown' || e.key === 'ArrowLeft' || e.key === 'ArrowRight') {
        ascii = 0xE0;
        if (e.key === 'ArrowUp') scanCode = 0x48;
        else if (e.key === 'ArrowDown') scanCode = 0x50;
        else if (e.key === 'ArrowLeft') scanCode = 0x4B;
        else if (e.key === 'ArrowRight') scanCode = 0x4D;
    } else if (e.key.length === 1) {
        ascii = e.key.charCodeAt(0);
    }
    
    if (scanCode > 0 || ascii > 0) {
        const keyWord = (scanCode << 8) | ascii;
        emulator.pushKey(keyWord);
    }
});

// CPU controls
const btnRun = document.getElementById('btnRun');
const btnPause = document.getElementById('btnPause');
const btnStep = document.getElementById('btnStep');
const btnReboot = document.getElementById('btnReboot');
const speedSlider = document.getElementById('speedSlider');
const speedVal = document.getElementById('speedVal');

function startEmulatorRun() {
    if (emulator.halted || emulator.running) return;
    
    // Power on CRT if it was powered off
    const screen = document.getElementById('crtScreen');
    if (screen && screen.classList.contains('power-off')) {
        screen.classList.remove('power-off');
        screen.classList.add('power-on');
        setTimeout(() => {
            screen.classList.remove('power-on');
            screen.classList.add('crt-screen-flicker');
        }, 600);
    }
    
    emulator.running = true;
    btnRun.disabled = true;
    btnPause.disabled = false;
    btnStep.disabled = true;
    emulator.log("CPU started.", "info");
    emulator.updateUI();
    
    runLoop();
}

function pauseEmulator() {
    if (!emulator.running) return;
    emulator.running = false;
    btnRun.disabled = false;
    btnPause.disabled = true;
    btnStep.disabled = false;
    emulator.log("CPU paused.", "info");
    emulator.updateUI();
}

function runLoop() {
    if (!emulator.running || emulator.halted || emulator.waitingForKey) return;
    
    // We execute batches of instructions per animation frame based on execution speed
    const instructionsPerFrame = Math.max(1, Math.round(cpuSpeed / 60));
    
    for (let i = 0; i < instructionsPerFrame; i++) {
        if (emulator.halted || emulator.waitingForKey) break;
        emulator.step();
    }
    
    emulator.updateUI();
    
    if (emulator.running && !emulator.halted && !emulator.waitingForKey) {
        requestAnimationFrame(runLoop);
    }
}

if (btnRun) btnRun.addEventListener('click', startEmulatorRun);
if (btnPause) btnPause.addEventListener('click', pauseEmulator);
if (btnStep) btnStep.addEventListener('click', () => {
    emulator.step();
    emulator.updateUI();
});
if (btnReboot) btnReboot.addEventListener('click', () => {
    pauseEmulator();
    if (window.crtStaticEffect) {
        window.crtStaticEffect.triggerPowerCycle(() => {
            emulator.reboot();
        });
    } else {
        emulator.reboot();
    }
});

if (speedSlider && speedVal) {
    speedSlider.addEventListener('input', (e) => {
        cpuSpeed = parseInt(e.target.value);
        speedVal.textContent = `${cpuSpeed} Hz`;
    });
}

// Upload custom disk image
const diskUpload = document.getElementById('diskUpload');
if (diskUpload) {
    diskUpload.addEventListener('change', (e) => {
        const file = e.target.files[0];
        if (!file) return;
        
        const reader = new FileReader();
        reader.onload = function(evt) {
            pauseEmulator();
            emulator.loadDiskImage(evt.target.result);
        };
        reader.readAsArrayBuffer(file);
    });
}

// Clear logs button
const btnClearLogs = document.getElementById('btnClearLogs');
if (btnClearLogs) {
    btnClearLogs.addEventListener('click', () => {
        const logBody = document.getElementById('logBody');
        if (logBody) logBody.innerHTML = '';
        emulator.logs = [];
    });
}

// Download image button
const btnDownloadImg = document.getElementById('btnDownloadImg');
if (btnDownloadImg) {
    btnDownloadImg.addEventListener('click', () => {
        if (!emulator.diskData) {
            alert("No disk image loaded to download!");
            return;
        }
        const blob = new Blob([emulator.diskData], { type: 'application/octet-stream' });
        const url = URL.createObjectURL(blob);
        const a = document.createElement('a');
        a.href = url;
        a.download = 'tercomp.img';
        document.body.appendChild(a);
        a.click();
        document.body.removeChild(a);
        URL.revokeObjectURL(url);
    });
}

// Fullscreen mode toggling
const btnFullscreen = document.getElementById('btnFullscreen');
const btnFullscreenExit = document.getElementById('btnFullscreenExit');
const crtScreenEl = document.getElementById('crtScreen');

function toggleFullscreen() {
    const container = document.querySelector('.crt-container');
    if (!container) return;
    
    if (!document.fullscreenElement) {
        container.requestFullscreen().catch(err => {
            console.error(`Error attempting to enable fullscreen: ${err.message}`);
        });
    } else {
        document.exitFullscreen();
    }
}

if (btnFullscreen) {
    btnFullscreen.addEventListener('click', (e) => {
        e.stopPropagation();
        toggleFullscreen();
    });
}

if (btnFullscreenExit) {
    btnFullscreenExit.addEventListener('click', (e) => {
        e.stopPropagation();
        if (document.fullscreenElement) {
            document.exitFullscreen();
        }
    });
}

if (crtScreenEl) {
    crtScreenEl.addEventListener('dblclick', (e) => {
        e.stopPropagation();
        toggleFullscreen();
    });
}

// Fetch compiled image on startup from server if available
fetch('tercomp.img')
    .then(response => {
        if (!response.ok) throw new Error("Image fetch failed");
        return response.arrayBuffer();
    })
    .then(arrayBuffer => {
        emulator.loadDiskImage(arrayBuffer);
    })
    .catch(err => {
        emulator.log("Could not auto-fetch tercomp.img. Please run 'python build.py' first and upload it manually.", "error");
    });
