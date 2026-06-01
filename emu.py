import sys
import os
import msvcrt

# 16-bit x86 Real Mode CPU & BIOS Emulator for TERCOMP
# Emulates 1MB RAM and registers: AX, BX, CX, DX, SI, DI, SP, BP, IP, CS, DS, ES, SS, Flags

class X86Emulator:
    def __init__(self, img_path):
        self.img_path = img_path
        self.ram = bytearray(1024 * 1024)  # 1 MB RAM
        self.regs = {
            'ax': 0, 'bx': 0, 'cx': 0, 'dx': 0,
            'si': 0, 'di': 0, 'sp': 0x7C00, 'bp': 0,
            'ip': 0x7C00, 'cs': 0, 'ds': 0, 'es': 0, 'ss': 0,
            'zf': 0, 'cf': 0, 'sf': 0
        }
        self.halted = False
        self.boot_drive = 0x00 # Floppy A:
        
        # Load disk image
        if not os.path.exists(img_path):
            print(f"Error: Disk image '{img_path}' not found.")
            sys.exit(1)
            
        with open(img_path, 'rb') as f:
            img_data = f.read()
            
        self.disk_data = bytearray(img_data)
        # Load boot sector (first 512 bytes) to physical address 0x7C00
        boot_sector = self.disk_data[:512]
        self.ram[0x7C00:0x7C00+len(boot_sector)] = boot_sector
        print(f"Loaded {len(boot_sector)} bytes bootloader at 0x7C00")

    def read_mem8(self, addr):
        return self.ram[addr & 0xFFFFF]

    def read_mem16(self, addr):
        addr = addr & 0xFFFFF
        return self.ram[addr] | (self.ram[addr + 1] << 8)

    def write_mem8(self, addr, val):
        self.ram[addr & 0xFFFFF] = val & 0xFF

    def write_mem16(self, addr, val):
        addr = addr & 0xFFFFF
        self.ram[addr] = val & 0xFF
        self.ram[addr + 1] = (val >> 8) & 0xFF

    # Translate CS:IP or DS:offset to physical 20-bit address
    def get_phys_addr(self, seg_name, offset):
        return (self.regs[seg_name] << 4) + offset

    def get_ip_phys(self):
        return self.get_phys_addr('cs', self.regs['ip'])

    def push16(self, val):
        self.regs['sp'] = (self.regs['sp'] - 2) & 0xFFFF
        addr = self.get_phys_addr('ss', self.regs['sp'])
        self.write_mem16(addr, val)

    def pop16(self):
        addr = self.get_phys_addr('ss', self.regs['sp'])
        val = self.read_mem16(addr)
        self.regs['sp'] = (self.regs['sp'] + 2) & 0xFFFF
        return val

    # Helper to print registers
    def print_regs(self):
        print(f"AX: {self.regs['ax']:04X}  BX: {self.regs['bx']:04X}  CX: {self.regs['cx']:04X}  DX: {self.regs['dx']:04X}")
        print(f"SI: {self.regs['si']:04X}  DI: {self.regs['di']:04X}  SP: {self.regs['sp']:04X}  BP: {self.regs['bp']:04X}")
        print(f"CS: {self.regs['cs']:04X}  DS: {self.regs['ds']:04X}  ES: {self.regs['es']:04X}  SS: {self.regs['ss']:04X}")
        print(f"IP: {self.regs['ip']:04X}  FLAGS: ZF={self.regs['zf']} CF={self.regs['cf']} SF={self.regs['sf']}")

    # Get values from register ID (for 8/16-bit instructions)
    # Reg IDs: 0=AX, 1=CX, 2=DX, 3=BX, 4=SP, 5=BP, 6=SI, 7=DI
    # Reg8 IDs: 0=AL, 1=CL, 2=DL, 3=BL, 4=AH, 5=CH, 6=DH, 7=BH
    def get_reg16(self, reg_id):
        keys = ['ax', 'cx', 'dx', 'bx', 'sp', 'bp', 'si', 'di']
        return self.regs[keys[reg_id]]

    def set_reg16(self, reg_id, val):
        keys = ['ax', 'cx', 'dx', 'bx', 'sp', 'bp', 'si', 'di']
        self.regs[keys[reg_id]] = val & 0xFFFF

    def get_reg8(self, reg_id):
        if reg_id < 4:
            keys = ['ax', 'cx', 'dx', 'bx']
            return self.regs[keys[reg_id]] & 0xFF
        else:
            keys = ['ax', 'cx', 'dx', 'bx']
            return (self.regs[keys[reg_id - 4]] >> 8) & 0xFF

    def set_reg8(self, reg_id, val):
        val = val & 0xFF
        if reg_id < 4:
            keys = ['ax', 'cx', 'dx', 'bx']
            curr = self.regs[keys[reg_id]]
            self.regs[keys[reg_id]] = (curr & 0xFF00) | val
        else:
            keys = ['ax', 'cx', 'dx', 'bx']
            curr = self.regs[keys[reg_id - 4]]
            self.regs[keys[reg_id - 4]] = (curr & 0x00FF) | (val << 8)

    # Set flags based on result (16-bit or 8-bit)
    def update_flags(self, result, is_16bit=True):
        mask = 0xFFFF if is_16bit else 0xFF
        sign_bit = 0x8000 if is_16bit else 0x80
        
        result &= mask
        self.regs['zf'] = 1 if result == 0 else 0
        self.regs['sf'] = 1 if (result & sign_bit) else 0

    # Decodes ModR/M and returns (ea, is_reg, reg_or_ea_id)
    # ea is the physical address, or None if it's a register.
    def decode_modrm(self, ip_phys):
        modrm = self.ram[ip_phys]
        mod = (modrm >> 6) & 3
        reg = (modrm >> 3) & 7
        rm = modrm & 7
        
        bytes_consumed = 1
        
        if mod == 3: # Register addressing
            return (None, True, reg, rm, bytes_consumed)
            
        # Memory addressing
        disp = 0
        if mod == 0 and rm == 6:
            # 16-bit absolute displacement
            disp = self.ram[ip_phys + 1] | (self.ram[ip_phys + 2] << 8)
            bytes_consumed += 2
        elif mod == 1:
            # 8-bit sign-extended displacement
            disp = self.ram[ip_phys + 1]
            if disp & 0x80:
                disp -= 256
            bytes_consumed += 1
        elif mod == 2:
            # 16-bit displacement
            disp = self.ram[ip_phys + 1] | (self.ram[ip_phys + 2] << 8)
            bytes_consumed += 2
            
        # Calculate Effective Address
        base = 0
        if rm == 0: base = self.regs['bx'] + self.regs['si']
        elif rm == 1: base = self.regs['bx'] + self.regs['di']
        elif rm == 2: base = self.regs['bp'] + self.regs['si']
        elif rm == 3: base = self.regs['bp'] + self.regs['di']
        elif rm == 4: base = self.regs['si']
        elif rm == 5: base = self.regs['di']
        elif rm == 6:
            if mod == 0:
                base = disp
            else:
                base = self.regs['bp']
        elif rm == 7: base = self.regs['bx']
        
        if rm != 6 or mod != 0:
            base = (base + disp) & 0xFFFF
            
        # Convert base (offset in DS) to physical address
        # Note: BP uses SS segment by default!
        seg = 'ss' if (rm in [2, 3, 6] and mod != 0) else 'ds'
        phys_addr = self.get_phys_addr(seg, base)
        
        return (phys_addr, False, reg, rm, bytes_consumed)

    # Main decode & step function
    def step(self):
        if self.halted:
            return
            
        ip_phys = self.get_ip_phys()
        opcode = self.ram[ip_phys]
        
        # Log disassembly for debugging if needed
        # print(f"PC: {self.regs['cs']:04X}:{self.regs['ip']:04X} Op: {opcode:02X}")
        
        self.regs['ip'] += 1
        
        # 1. CLI (0xFA), STI (0xFB), CLD (0xFC)
        if opcode == 0xFA:
            # Clear Interrupt Flag (nop in emulator)
            return
        elif opcode == 0xFB:
            # Set Interrupt Flag (nop in emulator)
            return
        elif opcode == 0xFC:
            # Clear Direction Flag (DF = 0)
            return
        elif opcode == 0xF8:
            # Clear Carry Flag (clc)
            self.regs['cf'] = 0
            return
        elif opcode == 0xF9:
            # Set Carry Flag (stc)
            self.regs['cf'] = 1
            return
        elif opcode == 0xF5:
            # Complement Carry Flag (cmc)
            self.regs['cf'] = 1 - self.regs['cf']
            return
            
        # 2. HLT (0xF4)
        elif opcode == 0xF4:
            self.halted = True
            print("\nCPU HALTED.")
            return

        # 3. RET (0xC3)
        elif opcode == 0xC3:
            self.regs['ip'] = self.pop16()
            return
            
        # 4. RETF (0xCB)
        elif opcode == 0xCB:
            self.regs['ip'] = self.pop16()
            self.regs['cs'] = self.pop16()
            return

        # 5. LODSB (0xAC)
        elif opcode == 0xAC:
            addr = self.get_phys_addr('ds', self.regs['si'])
            self.regs['ax'] = (self.regs['ax'] & 0xFF00) | self.ram[addr]
            self.regs['si'] = (self.regs['si'] + 1) & 0xFFFF
            return

        # 5b. STOSB (0xAA)
        elif opcode == 0xAA:
            addr = self.get_phys_addr('es', self.regs['di'])
            self.write_mem8(addr, self.regs['ax'] & 0xFF)
            self.regs['di'] = (self.regs['di'] + 1) & 0xFFFF
            return

        # 5c. CBW (0x98)
        elif opcode == 0x98:
            al = self.regs['ax'] & 0xFF
            self.regs['ax'] = (0xFF00 | al) if (al & 0x80) else al
            return

        # 5d. CWD (0x99)
        elif opcode == 0x99:
            self.regs['dx'] = 0xFFFF if (self.regs['ax'] & 0x8000) else 0x0000
            return

        # 6. INT imm8 (0xCD)
        elif opcode == 0xCD:
            vector = self.ram[self.get_ip_phys()]
            self.regs['ip'] += 1
            self.handle_interrupt(vector)
            return

        # 7. JMP rel8 (0xEB)
        elif opcode == 0xEB:
            offset = self.ram[self.get_ip_phys()]
            if offset & 0x80:
                offset -= 256
            self.regs['ip'] += 1
            self.regs['ip'] = (self.regs['ip'] + offset) & 0xFFFF
            return

        # 8. JMP rel16 (0xE9)
        elif opcode == 0xE9:
            offset = self.read_mem16(self.get_ip_phys())
            if offset & 0x8000:
                offset -= 65536
            self.regs['ip'] += 2
            self.regs['ip'] = (self.regs['ip'] + offset) & 0xFFFF
            return

        # 9. JMP far (0xEA)
        elif opcode == 0xEA:
            offset = self.read_mem16(self.get_ip_phys())
            segment = self.read_mem16(self.get_ip_phys() + 2)
            self.regs['ip'] = offset
            self.regs['cs'] = segment
            return

        # 10. CALL rel16 (0xE8)
        elif opcode == 0xE8:
            offset = self.read_mem16(self.get_ip_phys())
            self.regs['ip'] += 2
            self.push16(self.regs['ip'])
            if offset & 0x8000:
                offset -= 65536
            self.regs['ip'] = (self.regs['ip'] + offset) & 0xFFFF
            return

        # 11. MOV reg16, imm16 (0xB8 - 0xBF)
        elif 0xB8 <= opcode <= 0xBF:
            reg_id = opcode - 0xB8
            val = self.read_mem16(self.get_ip_phys())
            self.regs['ip'] += 2
            self.set_reg16(reg_id, val)
            return

        # Accumulator memory moves (0xA0 - 0xA3)
        elif opcode == 0xA0: # MOV AL, [moffs8]
            offset = self.read_mem16(self.get_ip_phys())
            self.regs['ip'] += 2
            addr = self.get_phys_addr('ds', offset)
            val = self.read_mem8(addr)
            self.regs['ax'] = (self.regs['ax'] & 0xFF00) | val
            return
        elif opcode == 0xA1: # MOV AX, [moffs16]
            offset = self.read_mem16(self.get_ip_phys())
            self.regs['ip'] += 2
            addr = self.get_phys_addr('ds', offset)
            val = self.read_mem16(addr)
            self.regs['ax'] = val
            return
        elif opcode == 0xA2: # MOV [moffs8], AL
            offset = self.read_mem16(self.get_ip_phys())
            self.regs['ip'] += 2
            addr = self.get_phys_addr('ds', offset)
            val = self.regs['ax'] & 0xFF
            self.write_mem8(addr, val)
            return
        elif opcode == 0xA3: # MOV [moffs16], AX
            offset = self.read_mem16(self.get_ip_phys())
            self.regs['ip'] += 2
            addr = self.get_phys_addr('ds', offset)
            val = self.regs['ax']
            self.write_mem16(addr, val)
            return

        # 12. MOV reg8, imm8 (0xB0 - 0xB7)
        elif 0xB0 <= opcode <= 0xB7:
            reg_id = opcode - 0xB0
            val = self.ram[self.get_ip_phys()]
            self.regs['ip'] += 1
            self.set_reg8(reg_id, val)
            return

        # 13. Jcc rel8 (0x70 - 0x7F)
        # 0x74: JE/JZ, 0x75: JNE/JNZ, 0x72: JC/JB, 0x73: JNC/JAE
        elif 0x70 <= opcode <= 0x7F:
            cond = opcode & 0x0F
            offset = self.ram[self.get_ip_phys()]
            if offset & 0x80:
                offset -= 256
            self.regs['ip'] += 1
            
            jump = False
            if cond == 0x0: jump = False  # JO (assume false)
            elif cond == 0x1: jump = False  # JNO
            elif cond == 0x2: jump = (self.regs['cf'] == 1) # JC / JB / JNAE
            elif cond == 0x3: jump = (self.regs['cf'] == 0) # JNC / JAE / JNB
            elif cond == 0x4: jump = (self.regs['zf'] == 1) # JE / JZ
            elif cond == 0x5: jump = (self.regs['zf'] == 0) # JNE / JNZ
            elif cond == 0x6: jump = (self.regs['cf'] == 1 or self.regs['zf'] == 1) # JBE / JNA
            elif cond == 0x7: jump = (self.regs['cf'] == 0 and self.regs['zf'] == 0) # JA / JNBE
            elif cond == 0x8: jump = (self.regs['sf'] == 1) # JS
            elif cond == 0x9: jump = (self.regs['sf'] == 0) # JNS
            elif cond == 0xC: jump = (self.regs['sf'] == 1) # JL / JNGE (assume OF=0)
            elif cond == 0xD: jump = (self.regs['sf'] == 0) # JGE / JNL (assume OF=0)
            elif cond == 0xE: jump = (self.regs['zf'] == 1 or self.regs['sf'] == 1) # JLE / JNG (assume OF=0)
            elif cond == 0xF: jump = (self.regs['zf'] == 0 and self.regs['sf'] == 0) # JG / JNLE (assume OF=0)
            
            if jump:
                self.regs['ip'] = (self.regs['ip'] + offset) & 0xFFFF
            return

        # 14. PUSH reg16 (0x50 - 0x57)
        elif 0x50 <= opcode <= 0x57:
            reg_id = opcode - 0x50
            self.push16(self.get_reg16(reg_id))
            return

        # 15. POP reg16 (0x58 - 0x5F)
        elif 0x58 <= opcode <= 0x5F:
            reg_id = opcode - 0x58
            val = self.pop16()
            self.set_reg16(reg_id, val)
            return

        # Segment pushes/pops
        elif opcode == 0x1E: # PUSH DS
            self.push16(self.regs['ds'])
            return
        elif opcode == 0x06: # PUSH ES
            self.push16(self.regs['es'])
            return
        elif opcode == 0x16: # PUSH SS
            self.push16(self.regs['ss'])
            return
        elif opcode == 0x0E: # PUSH CS
            self.push16(self.regs['cs'])
            return
        elif opcode == 0x1F: # POP DS
            self.regs['ds'] = self.pop16()
            return
        elif opcode == 0x07: # POP ES
            self.regs['es'] = self.pop16()
            return
        elif opcode == 0x17: # POP SS
            self.regs['ss'] = self.pop16()
            return

        # 16. INC/DEC reg16 (0x40 - 0x4F)
        elif 0x40 <= opcode <= 0x47:
            reg_id = opcode - 0x40
            val = (self.get_reg16(reg_id) + 1) & 0xFFFF
            self.set_reg16(reg_id, val)
            self.update_flags(val, True)
            return
        elif 0x48 <= opcode <= 0x4F:
            reg_id = opcode - 0x48
            val = (self.get_reg16(reg_id) - 1) & 0xFFFF
            self.set_reg16(reg_id, val)
            self.update_flags(val, True)
            return

        # 17. LOOP rel8 (0xE2)
        elif opcode == 0xE2:
            offset = self.ram[self.get_ip_phys()]
            if offset & 0x80:
                offset -= 256
            self.regs['ip'] += 1
            
            cx_val = (self.regs['cx'] - 1) & 0xFFFF
            self.regs['cx'] = cx_val
            if cx_val != 0:
                self.regs['ip'] = (self.regs['ip'] + offset) & 0xFFFF
            return
            
        # 17b. JCXZ rel8 (0xE3)
        elif opcode == 0xE3:
            offset = self.ram[self.get_ip_phys()]
            if offset & 0x80:
                offset -= 256
            self.regs['ip'] += 1
            
            if self.regs['cx'] == 0:
                self.regs['ip'] = (self.regs['ip'] + offset) & 0xFFFF
            return

        # 18. XOR AX, AX / OR AL, AL (using standard ALU Group decoder or custom)
        # 0x31: XOR r/m16, reg16
        # 0x0A: OR reg8, r/m8
        # Let's decode them generally via ModR/M
        elif opcode in [0xFE, 0xFF, 0x04, 0x2C, 0x01, 0x03, 0x29, 0x2B, 0x08, 0x09, 0x30, 0x32, 0x31, 0x33, 0x0A, 0x0B, 0x8C, 0x8E, 0x89, 0x8B, 0x88, 0x8A, 0x38, 0x3A, 0x39, 0x3B, 0x80, 0x81, 0x83, 0xC6, 0xC7, 0x3C, 0x3D, 0x05, 0x2D, 0x9A, 0xF6, 0xF7, 0x0C, 0x0D, 0x00, 0x02, 0x20, 0x21, 0x22, 0x23, 0x28, 0x2A]:
            # 0x9A: CALL far (e.g. CALL 0x1000:0000)
            if opcode == 0x9A:
                offset = self.read_mem16(self.get_ip_phys())
                segment = self.read_mem16(self.get_ip_phys() + 2)
                self.regs['ip'] += 4
                self.push16(self.regs['cs'])
                self.push16(self.regs['ip'])
                self.regs['ip'] = offset
                self.regs['cs'] = segment
                return

            # 0x0C: OR AL, imm8
            if opcode == 0x0C:
                val = self.ram[self.get_ip_phys()]
                self.regs['ip'] += 1
                al = self.regs['ax'] & 0xFF
                res = al | val
                self.regs['ax'] = (self.regs['ax'] & 0xFF00) | res
                self.update_flags(res, False)
                self.regs['cf'] = 0
                return

            # 0x0D: OR AX, imm16
            if opcode == 0x0D:
                val = self.read_mem16(self.get_ip_phys())
                self.regs['ip'] += 2
                res = self.regs['ax'] | val
                self.regs['ax'] = res & 0xFFFF
                self.update_flags(res, True)
                self.regs['cf'] = 0
                return

            # 0x3C: CMP AL, imm8
            if opcode == 0x3C:
                val = self.ram[self.get_ip_phys()]
                self.regs['ip'] += 1
                diff = (self.regs['ax'] & 0xFF) - val
                self.regs['cf'] = 1 if (self.regs['ax'] & 0xFF) < val else 0
                self.update_flags(diff, False)
                return
                
            # 0x3D: CMP AX, imm16
            if opcode == 0x3D:
                val = self.read_mem16(self.get_ip_phys())
                self.regs['ip'] += 2
                diff = self.regs['ax'] - val
                self.regs['cf'] = 1 if self.regs['ax'] < val else 0
                self.update_flags(diff, True)
                return

            # 0x04: ADD AL, imm8
            if opcode == 0x04:
                val = self.ram[self.get_ip_phys()]
                self.regs['ip'] += 1
                al = self.regs['ax'] & 0xFF
                res = al + val
                self.regs['cf'] = 1 if res > 0xFF else 0
                self.regs['ax'] = (self.regs['ax'] & 0xFF00) | (res & 0xFF)
                self.update_flags(res, False)
                return

            # 0x2C: SUB AL, imm8
            if opcode == 0x2C:
                val = self.ram[self.get_ip_phys()]
                self.regs['ip'] += 1
                al = self.regs['ax'] & 0xFF
                res = al - val
                self.regs['cf'] = 1 if al < val else 0
                self.regs['ax'] = (self.regs['ax'] & 0xFF00) | (res & 0xFF)
                self.update_flags(res, False)
                return

            # 0x05: ADD AX, imm16
            if opcode == 0x05:
                val = self.read_mem16(self.get_ip_phys())
                self.regs['ip'] += 2
                res = self.regs['ax'] + val
                self.regs['cf'] = 1 if res > 0xFFFF else 0
                self.regs['ax'] = res & 0xFFFF
                self.update_flags(self.regs['ax'], True)
                return

            # 0x2D: SUB AX, imm16
            if opcode == 0x2D:
                val = self.read_mem16(self.get_ip_phys())
                self.regs['ip'] += 2
                res = self.regs['ax'] - val
                self.regs['cf'] = 1 if self.regs['ax'] < val else 0
                self.regs['ax'] = res & 0xFFFF
                self.update_flags(self.regs['ax'], True)
                return

            # ModR/M based instructions
            phys = self.get_ip_phys()
            ea, is_reg, reg, rm, bytes_used = self.decode_modrm(phys)
            self.regs['ip'] += bytes_used

            # 0x00: ADD r/m8, reg8
            if opcode == 0x00:
                val = self.get_reg8(reg)
                if is_reg:
                    src_val = self.get_reg8(rm)
                    res = src_val + val
                    self.set_reg8(rm, res & 0xFF)
                else:
                    src_val = self.read_mem8(ea)
                    res = src_val + val
                    self.write_mem8(ea, res & 0xFF)
                self.update_flags(res & 0xFF, False)
                self.regs['cf'] = 1 if res > 0xFF else 0
                return

            # 0x02: ADD reg8, r/m8
            elif opcode == 0x02:
                val = self.get_reg8(rm) if is_reg else self.read_mem8(ea)
                src_val = self.get_reg8(reg)
                res = src_val + val
                self.set_reg8(reg, res & 0xFF)
                self.update_flags(res & 0xFF, False)
                self.regs['cf'] = 1 if res > 0xFF else 0
                return

            # 0x20: AND r/m8, reg8
            elif opcode == 0x20:
                val = self.get_reg8(reg)
                if is_reg:
                    res = self.get_reg8(rm) & val
                    self.set_reg8(rm, res)
                else:
                    res = self.read_mem8(ea) & val
                    self.write_mem8(ea, res)
                self.update_flags(res, False)
                self.regs['cf'] = 0
                return

            # 0x21: AND r/m16, reg16
            elif opcode == 0x21:
                val = self.get_reg16(reg)
                if is_reg:
                    res = self.get_reg16(rm) & val
                    self.set_reg16(rm, res)
                else:
                    res = self.read_mem16(ea) & val
                    self.write_mem16(ea, res)
                self.update_flags(res, True)
                self.regs['cf'] = 0
                return

            # 0x22: AND reg8, r/m8
            elif opcode == 0x22:
                val = self.get_reg8(rm) if is_reg else self.read_mem8(ea)
                res = self.get_reg8(reg) & val
                self.set_reg8(reg, res)
                self.update_flags(res, False)
                self.regs['cf'] = 0
                return

            # 0x23: AND reg16, r/m16
            elif opcode == 0x23:
                val = self.get_reg16(rm) if is_reg else self.read_mem16(ea)
                res = self.get_reg16(reg) & val
                self.set_reg16(reg, res)
                self.update_flags(res, True)
                self.regs['cf'] = 0
                return

            # 0x28: SUB r/m8, reg8
            elif opcode == 0x28:
                val = self.get_reg8(reg)
                if is_reg:
                    src_val = self.get_reg8(rm)
                    res = src_val - val
                    self.set_reg8(rm, res & 0xFF)
                else:
                    src_val = self.read_mem8(ea)
                    res = src_val - val
                    self.write_mem8(ea, res & 0xFF)
                self.update_flags(res & 0xFF, False)
                self.regs['cf'] = 1 if src_val < val else 0
                return

            # 0x2A: SUB reg8, r/m8
            elif opcode == 0x2A:
                val = self.get_reg8(rm) if is_reg else self.read_mem8(ea)
                src_val = self.get_reg8(reg)
                res = src_val - val
                self.set_reg8(reg, res & 0xFF)
                self.update_flags(res & 0xFF, False)
                self.regs['cf'] = 1 if src_val < val else 0
                return

            # 0x8C: MOV r/m16, Sreg
            if opcode == 0x8C:
                sregs = ['es', 'cs', 'ss', 'ds']
                val = self.regs[sregs[reg]]
                if is_reg:
                    self.set_reg16(rm, val)
                else:
                    self.write_mem16(ea, val)
                return

            # 0x8E: MOV Sreg, r/m16
            elif opcode == 0x8E:
                val = self.get_reg16(rm) if is_reg else self.read_mem16(ea)
                sregs = ['es', 'cs', 'ss', 'ds']
                self.regs[sregs[reg]] = val
                return

            # 0x89: MOV r/m16, reg16
            elif opcode == 0x89:
                val = self.get_reg16(reg)
                if is_reg:
                    self.set_reg16(rm, val)
                else:
                    self.write_mem16(ea, val)
                return

            # 0x8B: MOV reg16, r/m16
            elif opcode == 0x8B:
                val = self.get_reg16(rm) if is_reg else self.read_mem16(ea)
                self.set_reg16(reg, val)
                return

            # 0x88: MOV r/m8, reg8
            elif opcode == 0x88:
                val = self.get_reg8(reg)
                if is_reg:
                    self.set_reg8(rm, val)
                else:
                    self.write_mem8(ea, val)
                return

            # 0x8A: MOV reg8, r/m8
            elif opcode == 0x8A:
                val = self.get_reg8(rm) if is_reg else self.read_mem8(ea)
                self.set_reg8(reg, val)
                return

            # 0x01: ADD r/m16, reg16
            elif opcode == 0x01:
                val = self.get_reg16(reg)
                if is_reg:
                    res = self.get_reg16(rm) + val
                    self.regs['cf'] = 1 if res > 0xFFFF else 0
                    self.set_reg16(rm, res)
                else:
                    res = self.read_mem16(ea) + val
                    self.regs['cf'] = 1 if res > 0xFFFF else 0
                    self.write_mem16(ea, res)
                self.update_flags(res, True)
                return

            # 0x03: ADD reg16, r/m16
            elif opcode == 0x03:
                val = self.get_reg16(rm) if is_reg else self.read_mem16(ea)
                res = self.get_reg16(reg) + val
                self.regs['cf'] = 1 if res > 0xFFFF else 0
                self.set_reg16(reg, res)
                self.update_flags(res, True)
                return

            # 0x29: SUB r/m16, reg16
            elif opcode == 0x29:
                val = self.get_reg16(reg)
                if is_reg:
                    src_val = self.get_reg16(rm)
                    res = src_val - val
                    self.regs['cf'] = 1 if src_val < val else 0
                    self.set_reg16(rm, res)
                else:
                    src_val = self.read_mem16(ea)
                    res = src_val - val
                    self.regs['cf'] = 1 if src_val < val else 0
                    self.write_mem16(ea, res)
                self.update_flags(res, True)
                return

            # 0x2B: SUB reg16, r/m16
            elif opcode == 0x2B:
                val = self.get_reg16(rm) if is_reg else self.read_mem16(ea)
                src_val = self.get_reg16(reg)
                res = src_val - val
                self.regs['cf'] = 1 if src_val < val else 0
                self.set_reg16(reg, res)
                self.update_flags(res, True)
                return

            # 0x08: OR r/m8, reg8
            elif opcode == 0x08:
                val = self.get_reg8(reg)
                if is_reg:
                    res = self.get_reg8(rm) | val
                    self.set_reg8(rm, res)
                else:
                    old_val = self.read_mem8(ea)
                    res = old_val | val
                    self.write_mem8(ea, res)
                    print(f"[DEBUG] OR Mem8: EA={ea:05X} (offset {ea & 0xFFFF:04X}), Old={old_val:02X}, Val={val:02X}, Res={res:02X}, DX={self.regs['dx']:04X}")
                self.update_flags(res, False)
                self.regs['cf'] = 0
                return

            # 0x09: OR r/m16, reg16
            elif opcode == 0x09:
                val = self.get_reg16(reg)
                if is_reg:
                    res = self.get_reg16(rm) | val
                    self.set_reg16(rm, res)
                else:
                    res = self.read_mem16(ea) | val
                    self.write_mem16(ea, res)
                self.update_flags(res, True)
                self.regs['cf'] = 0
                return

            # 0x30: XOR r/m8, reg8
            elif opcode == 0x30:
                val = self.get_reg8(reg)
                if is_reg:
                    res = self.get_reg8(rm) ^ val
                    self.set_reg8(rm, res)
                else:
                    res = self.read_mem8(ea) ^ val
                    self.write_mem8(ea, res)
                self.update_flags(res, False)
                self.regs['cf'] = 0
                return

            # 0x32: XOR reg8, r/m8
            elif opcode == 0x32:
                val = self.get_reg8(rm) if is_reg else self.read_mem8(ea)
                res = self.get_reg8(reg) ^ val
                self.set_reg8(reg, res)
                self.update_flags(res, False)
                self.regs['cf'] = 0
                return

            # 0x31: XOR r/m16, reg16
            elif opcode == 0x31:
                val = self.get_reg16(reg)
                if is_reg:
                    res = self.get_reg16(rm) ^ val
                    self.set_reg16(rm, res)
                else:
                    res = self.read_mem16(ea) ^ val
                    self.write_mem16(ea, res)
                self.update_flags(res, True)
                self.regs['cf'] = 0
                return

            # 0x33: XOR reg16, r/m16
            elif opcode == 0x33:
                val = self.get_reg16(rm) if is_reg else self.read_mem16(ea)
                res = self.get_reg16(reg) ^ val
                self.set_reg16(reg, res)
                self.update_flags(res, True)
                self.regs['cf'] = 0
                return

            # 0x0A: OR reg8, r/m8
            elif opcode == 0x0A:
                val = self.get_reg8(rm) if is_reg else self.read_mem8(ea)
                res = self.get_reg8(reg) | val
                self.set_reg8(reg, res)
                self.update_flags(res, False)
                self.regs['cf'] = 0
                return

            # 0x0B: OR reg16, r/m16
            elif opcode == 0x0B:
                val = self.get_reg16(rm) if is_reg else self.read_mem16(ea)
                res = self.get_reg16(reg) | val
                self.set_reg16(reg, res)
                self.update_flags(res, True)
                self.regs['cf'] = 0
                return

            # 0x38: CMP r/m8, reg8
            elif opcode == 0x38:
                val1 = self.get_reg8(rm) if is_reg else self.read_mem8(ea)
                val2 = self.get_reg8(reg)
                diff = val1 - val2
                self.regs['cf'] = 1 if val1 < val2 else 0
                self.update_flags(diff, False)
                return

            # 0x3A: CMP reg8, r/m8
            elif opcode == 0x3A:
                val1 = self.get_reg8(reg)
                val2 = self.get_reg8(rm) if is_reg else self.read_mem8(ea)
                diff = val1 - val2
                self.regs['cf'] = 1 if val1 < val2 else 0
                self.update_flags(diff, False)
                return

            # 0x39: CMP r/m16, reg16
            elif opcode == 0x39:
                val1 = self.get_reg16(rm) if is_reg else self.read_mem16(ea)
                val2 = self.get_reg16(reg)
                if not is_reg and ea is not None and (0x9E00 <= (ea & 0xFFFF) <= 0xA000):
                    print(f"[DEBUG] CMP mem16 [0x{ea & 0xFFFF:04X}] (val={val1}) with reg16 (val={val2})")
                diff = val1 - val2
                self.regs['cf'] = 1 if val1 < val2 else 0
                self.update_flags(diff, True)
                return

            # 0x3B: CMP reg16, r/m16
            elif opcode == 0x3B:
                val1 = self.get_reg16(reg)
                val2 = self.get_reg16(rm) if is_reg else self.read_mem16(ea)
                diff = val1 - val2
                self.regs['cf'] = 1 if val1 < val2 else 0
                self.update_flags(diff, True)
                return

            # 0xFE: Group 4 (INC/DEC r/m8)
            elif opcode == 0xFE:
                val = self.get_reg8(rm) if is_reg else self.read_mem8(ea)
                if reg == 0: # INC
                    res = (val + 1) & 0xFF
                elif reg == 1: # DEC
                    res = (val - 1) & 0xFF
                else:
                    print(f"Emulator Error: Unimplemented Group 4 reg {reg}")
                    self.halted = True
                    return
                
                if is_reg: self.set_reg8(rm, res)
                else: self.write_mem8(ea, res)
                self.update_flags(res, False)
                return

            # 0xFF: Group 5 (INC/DEC r/m16, PUSH, CALL, JMP)
            elif opcode == 0xFF:
                if reg == 0: # INC r/m16
                    val = self.get_reg16(rm) if is_reg else self.read_mem16(ea)
                    res = (val + 1) & 0xFFFF
                    if is_reg: self.set_reg16(rm, res)
                    else: self.write_mem16(ea, res)
                    self.update_flags(res, True)
                elif reg == 1: # DEC r/m16
                    val = self.get_reg16(rm) if is_reg else self.read_mem16(ea)
                    res = (val - 1) & 0xFFFF
                    if is_reg: self.set_reg16(rm, res)
                    else: self.write_mem16(ea, res)
                    self.update_flags(res, True)
                elif reg == 6: # PUSH r/m16
                    val = self.get_reg16(rm) if is_reg else self.read_mem16(ea)
                    self.push16(val)
                else:
                    print(f"Emulator Error: Unimplemented Group 5 reg {reg}")
                    self.halted = True
                return

            # 0x80: ALU r/m8, imm8
            elif opcode == 0x80:
                imm = self.ram[self.get_ip_phys()]
                self.regs['ip'] += 1
                val = self.get_reg8(rm) if is_reg else self.read_mem8(ea)
                
                res = None
                cf = None
                if reg == 0: # ADD
                    res = val + imm
                    cf = 1 if res > 0xFF else 0
                elif reg == 1: # OR
                    res = val | imm
                    cf = 0
                elif reg == 2: # ADC
                    res = val + imm + self.regs['cf']
                    cf = 1 if res > 0xFF else 0
                elif reg == 3: # SBB
                    res = val - imm - self.regs['cf']
                    cf = 1 if val < (imm + self.regs['cf']) else 0
                elif reg == 4: # AND
                    res = val & imm
                    cf = 0
                elif reg == 5: # SUB
                    res = val - imm
                    cf = 1 if val < imm else 0
                elif reg == 6: # XOR
                    res = val ^ imm
                    cf = 0
                elif reg == 7: # CMP
                    res = val - imm
                    cf = 1 if val < imm else 0
                
                if res is not None:
                    res &= 0xFF
                    if reg != 7:
                        if is_reg: self.set_reg8(rm, res)
                        else: self.write_mem8(ea, res)
                    self.update_flags(res, False)
                    if cf is not None:
                        self.regs['cf'] = cf
                return

            # 0x81: ALU r/m16, imm16
            elif opcode == 0x81:
                imm = self.read_mem16(self.get_ip_phys())
                self.regs['ip'] += 2
                val = self.get_reg16(rm) if is_reg else self.read_mem16(ea)
                
                res = None
                cf = None
                if reg == 0: # ADD
                    res = val + imm
                    cf = 1 if res > 0xFFFF else 0
                elif reg == 1: # OR
                    res = val | imm
                    cf = 0
                elif reg == 2: # ADC
                    res = val + imm + self.regs['cf']
                    cf = 1 if res > 0xFFFF else 0
                elif reg == 3: # SBB
                    res = val - imm - self.regs['cf']
                    cf = 1 if val < (imm + self.regs['cf']) else 0
                elif reg == 4: # AND
                    res = val & imm
                    cf = 0
                elif reg == 5: # SUB
                    res = val - imm
                    cf = 1 if val < imm else 0
                elif reg == 6: # XOR
                    res = val ^ imm
                    cf = 0
                elif reg == 7: # CMP
                    res = val - imm
                    cf = 1 if val < imm else 0
                
                if res is not None:
                    res &= 0xFFFF
                    if reg != 7:
                        if is_reg: self.set_reg16(rm, res)
                        else: self.write_mem16(ea, res)
                    self.update_flags(res, True)
                    if cf is not None:
                        self.regs['cf'] = cf
                return

            # 0x83: ALU r/m16, imm8 (sign-extended)
            elif opcode == 0x83:
                imm = self.ram[self.get_ip_phys()]
                if imm & 0x80: imm -= 256
                self.regs['ip'] += 1
                val = self.get_reg16(rm) if is_reg else self.read_mem16(ea)
                
                imm_u = imm & 0xFFFF
                res = None
                cf = None
                if reg == 0: # ADD
                    res = val + imm_u
                    cf = 1 if res > 0xFFFF else 0
                elif reg == 1: # OR
                    res = val | imm_u
                    cf = 0
                elif reg == 2: # ADC
                    res = val + imm_u + self.regs['cf']
                    cf = 1 if res > 0xFFFF else 0
                elif reg == 3: # SBB
                    res = val - imm_u - self.regs['cf']
                    cf = 1 if val < (imm_u + self.regs['cf']) else 0
                elif reg == 4: # AND
                    res = val & imm_u
                    cf = 0
                elif reg == 5: # SUB
                    res = val - imm_u
                    cf = 1 if val < imm_u else 0
                elif reg == 6: # XOR
                    res = val ^ imm_u
                    cf = 0
                elif reg == 7: # CMP
                    res = val - imm_u
                    cf = 1 if val < imm_u else 0
                
                if res is not None:
                    res &= 0xFFFF
                    if reg != 7:
                        if is_reg: self.set_reg16(rm, res)
                        else: self.write_mem16(ea, res)
                    self.update_flags(res, True)
                    if cf is not None:
                        self.regs['cf'] = cf
                return

            # 0xC6: MOV r/m8, imm8
            elif opcode == 0xC6:
                imm = self.ram[self.get_ip_phys()]
                self.regs['ip'] += 1
                if is_reg:
                    self.set_reg8(rm, imm)
                else:
                    self.write_mem8(ea, imm)
                return

            # 0xC7: MOV r/m16, imm16
            elif opcode == 0xC7:
                imm = self.read_mem16(self.get_ip_phys())
                self.regs['ip'] += 2
                if is_reg:
                    self.set_reg16(rm, imm)
                else:
                    self.write_mem16(ea, imm)
                return

            # 0xF6 / 0xF7: DIV / MUL / NEG / NOT / TEST Group
            elif opcode in [0xF6, 0xF7]:
                is_16 = (opcode == 0xF7)
                val = (self.get_reg16(rm) if is_16 else self.get_reg8(rm)) if is_reg else (self.read_mem16(ea) if is_16 else self.read_mem8(ea))
                
                if reg == 0 or reg == 1: # TEST r/m, imm
                    if is_16:
                        imm = self.read_mem16(self.get_ip_phys())
                        self.regs['ip'] += 2
                        res = val & imm
                        self.update_flags(res, True)
                    else:
                        imm = self.ram[self.get_ip_phys()]
                        self.regs['ip'] += 1
                        res = val & imm
                        self.update_flags(res, False)
                    self.regs['cf'] = 0
                    return
                elif reg == 2: # NOT
                    res = ~val
                    if is_16:
                        if is_reg: self.set_reg16(rm, res & 0xFFFF)
                        else: self.write_mem16(ea, res & 0xFFFF)
                    else:
                        if is_reg: self.set_reg8(rm, res & 0xFF)
                        else: self.write_mem8(ea, res & 0xFF)
                    return
                elif reg == 3: # NEG
                    res = -val
                    if is_16:
                        res_val = res & 0xFFFF
                        if is_reg: self.set_reg16(rm, res_val)
                        else: self.write_mem16(ea, res_val)
                        self.update_flags(res_val, True)
                        self.regs['cf'] = 0 if (val & 0xFFFF) == 0 else 1
                    else:
                        res_val = res & 0xFF
                        if is_reg: self.set_reg8(rm, res_val)
                        else: self.write_mem8(ea, res_val)
                        self.update_flags(res_val, False)
                        self.regs['cf'] = 0 if (val & 0xFF) == 0 else 1
                    return
                elif reg == 5: # IMUL (signed multiply)
                    if is_16:
                        # AX * val -> DX:AX
                        res = self.regs['ax']
                        if res & 0x8000: res -= 65536
                        signed_val = val
                        if signed_val & 0x8000: signed_val -= 65536
                        res = res * signed_val
                        self.regs['ax'] = res & 0xFFFF
                        self.regs['dx'] = (res >> 16) & 0xFFFF
                    else:
                        # AL * val -> AX
                        res = self.regs['ax'] & 0xFF
                        if res & 0x80: res -= 256
                        signed_val = val
                        if signed_val & 0x80: signed_val -= 256
                        res = res * signed_val
                        self.regs['ax'] = res & 0xFFFF
                    return
                elif reg == 6: # IDIV (signed divide)
                    if is_16:
                        # DX:AX / val -> AX (quotient), DX (remainder)
                        num = (self.regs['dx'] << 16) | self.regs['ax']
                        if num & 0x80000000: num -= 0x100000000
                        signed_val = val
                        if signed_val & 0x8000: signed_val -= 65536
                        if signed_val == 0:
                            print("Emulator Error: IDIV by zero")
                            self.halted = True
                            return
                        quot = int(num / signed_val)
                        rem = num % signed_val
                        self.regs['ax'] = quot & 0xFFFF
                        self.regs['dx'] = rem & 0xFFFF
                    else:
                        # AX / val -> AL (quotient), AH (remainder)
                        num = self.regs['ax']
                        if num & 0x8000: num -= 65536
                        signed_val = val
                        if signed_val & 0x80: signed_val -= 256
                        if signed_val == 0:
                            print("Emulator Error: IDIV by zero")
                            self.halted = True
                            return
                        quot = int(num / signed_val)
                        rem = num % signed_val
                        self.regs['ax'] = ((rem & 0xFF) << 8) | (quot & 0xFF)
                    return

        # 0x0F: Two-byte opcode (specifically near Jcc rel16)
        elif opcode == 0x0F:
            sub_opcode = self.ram[self.get_ip_phys()]
            self.regs['ip'] += 1
            if 0x80 <= sub_opcode <= 0x8F:
                cond = sub_opcode & 0x0F
                offset = self.read_mem16(self.get_ip_phys())
                self.regs['ip'] += 2
                if offset & 0x8000:
                    offset -= 65536
                
                jump = False
                if cond == 0x0: jump = False  # JO (assume false)
                elif cond == 0x1: jump = False  # JNO
                elif cond == 0x2: jump = (self.regs['cf'] == 1) # JC / JB / JNAE
                elif cond == 0x3: jump = (self.regs['cf'] == 0) # JNC / JAE / JNB
                elif cond == 0x4: jump = (self.regs['zf'] == 1) # JE / JZ
                elif cond == 0x5: jump = (self.regs['zf'] == 0) # JNE / JNZ
                elif cond == 0x6: jump = (self.regs['cf'] == 1 or self.regs['zf'] == 1) # JBE / JNA
                elif cond == 0x7: jump = (self.regs['cf'] == 0 and self.regs['zf'] == 0) # JA / JNBE
                elif cond == 0x8: jump = (self.regs['sf'] == 1) # JS
                elif cond == 0x9: jump = (self.regs['sf'] == 0) # JNS
                elif cond == 0xC: jump = (self.regs['sf'] == 1) # JL / JNGE (assume OF=0)
                elif cond == 0xD: jump = (self.regs['sf'] == 0) # JGE / JNL (assume OF=0)
                elif cond == 0xE: jump = (self.regs['zf'] == 1 or self.regs['sf'] == 1) # JLE / JNG (assume OF=0)
                elif cond == 0xF: jump = (self.regs['zf'] == 0 and self.regs['sf'] == 0) # JG / JNLE (assume OF=0)
                
                if jump:
                    self.regs['ip'] = (self.regs['ip'] + offset) & 0xFFFF
                return
            else:
                print(f"\nUnimplemented two-byte opcode 0F {sub_opcode:02X} at address {self.regs['cs']:04X}:{self.regs['ip']-2:04X}")
                self.halted = True
                return

        # Unimplemented instruction
        print(f"\nUnimplemented opcode {opcode:02X} at address {self.regs['cs']:04X}:{self.regs['ip']-1:04X}")
        self.halted = True

    # Handle interrupts (VGA screen character print, read key, disk, etc.)
    def handle_interrupt(self, vector):
        # 1. INT 10h (VGA BIOS)
        if vector == 0x10:
            ah = (self.regs['ax'] >> 8) & 0xFF
            if ah == 0x0E: # Teletype character print
                char = self.regs['ax'] & 0xFF
                # Standard console output
                sys.stdout.write(chr(char))
                sys.stdout.flush()
            elif ah == 0x06: # Clear/Scroll screen
                # Just print newlines to clear console
                # Or ansi clear sequence:
                sys.stdout.write("\033[2J\033[H")
                sys.stdout.flush()
            elif ah == 0x02: # Set cursor position
                # Nop in CLI, but we could handle it via ANSI escapes if we wanted:
                # row = DH, col = DL
                row = (self.regs['dx'] >> 8) & 0xFF
                col = self.regs['dx'] & 0xFF
                sys.stdout.write(f"\033[{row+1};{col+1}H")
                sys.stdout.flush()
            elif ah == 0x03: # Get cursor position
                # Return dummy cursor at row 0, col 0
                self.regs['dx'] = 0x0000
                self.regs['cx'] = 0x0007 # Shape
            return

        # 2. INT 16h (Keyboard BIOS)
        elif vector == 0x16:
            ah = (self.regs['ax'] >> 8) & 0xFF
            if ah == 0x00: # Read keystroke (blocking)
                # Read char via standard console library msvcrt (Windows) or read 1 byte
                ch = msvcrt.getch()
                # On Windows, getch returns bytes. Convert to integer.
                if ch == b'\r':
                    ascii_code = 0x0D
                elif ch == b'\x08':
                    ascii_code = 0x08
                else:
                    try:
                        ascii_code = ord(ch.decode('ascii'))
                    except:
                        ascii_code = ord(ch)
                self.regs['ax'] = (self.regs['ax'] & 0xFF00) | ascii_code
            elif ah == 0x01: # Check key pressed (non-blocking)
                if msvcrt.kbhit():
                    self.regs['zf'] = 0 # key is waiting
                    # Peek key (doesn't consume) - we can just keep zf=0
                    # Wait, our kernel loops on int 16h ah=01h or does direct block read ah=00h.
                    # Our kernel actually just uses ah=00h directly, so this is a backup.
                else:
                    self.regs['zf'] = 1 # no key
            return

        # 3. INT 13h (Disk read)
        elif vector == 0x13:
            ah = (self.regs['ax'] >> 8) & 0xFF
            if ah == 0x02: # Read sectors
                sectors_count = self.regs['ax'] & 0xFF
                cylinder = (self.regs['cx'] >> 8) & 0xFF
                sector = self.regs['cx'] & 0x3F
                head = (self.regs['dx'] >> 8) & 0xFF
                drive = self.regs['dx'] & 0xFF
                
                # CHS LBA mapping:
                # LBA = (cylinder * 2 + head) * 18 + (sector - 1)
                lba = (cylinder * 2 + head) * 18 + (sector - 1)
                disk_offset = lba * 512
                
                dest_offset = self.get_phys_addr('es', self.regs['bx'])
                size = sectors_count * 512
                
                # Read from disk image buffer and copy to RAM
                src_data = self.disk_data[disk_offset:disk_offset + size]
                self.ram[dest_offset:dest_offset + len(src_data)] = src_data
                
                print(f"[DEBUG] Read LBA {lba} ({sectors_count} sectors) to RAM offset 0x{dest_offset:05X}. First 16 bytes: {src_data[:16].hex()}")
                
                # Clear Carry Flag (success)
                self.regs['cf'] = 0
                self.regs['ax'] = (0x00 << 8) | sectors_count # AH=00 (success), AL=sectors read
            elif ah == 0x03: # Write sectors
                sectors_count = self.regs['ax'] & 0xFF
                cylinder = (self.regs['cx'] >> 8) & 0xFF
                sector = self.regs['cx'] & 0x3F
                head = (self.regs['dx'] >> 8) & 0xFF
                drive = self.regs['dx'] & 0xFF
                
                # CHS LBA mapping:
                lba = (cylinder * 2 + head) * 18 + (sector - 1)
                disk_offset = lba * 512
                
                src_offset = self.get_phys_addr('es', self.regs['bx'])
                size = sectors_count * 512
                
                # Write from RAM to disk image buffer
                dest_data = self.ram[src_offset:src_offset + size]
                self.disk_data[disk_offset:disk_offset + len(dest_data)] = dest_data
                
                print(f"[DEBUG] Write LBA {lba} ({sectors_count} sectors) from RAM offset 0x{src_offset:05X}. First 16 bytes: {dest_data[:16].hex()}")
                
                # Save changes back to physical disk file
                try:
                    with open(self.img_path, 'r+b') as f:
                        f.seek(disk_offset)
                        f.write(dest_data)
                except Exception as e:
                    print(f"Error saving to disk file: {e}")
                
                # Clear Carry Flag (success)
                self.regs['cf'] = 0
                self.regs['ax'] = (0x00 << 8) | sectors_count # AH=00 (success), AL=sectors written
            elif ah == 0x08: # Get drive parameters
                # Return standard 1.44MB floppy geometry
                # CH = max cylinder = 79 (0x4F)
                # CL = max sector (18 = 0x12) | (max cylinder high 2 bits (0) << 6) = 0x12
                # DH = max head = 1 (0x01)
                # DL = number of drives (1)
                # BL = drive type (0x04 for 1.44MB floppy)
                self.regs['cf'] = 0
                self.regs['ax'] = 0
                self.regs['cx'] = (0x4F << 8) | 0x12
                self.regs['dx'] = (0x01 << 8) | 0x01
                self.regs['bx'] = 0x0004
                self.regs['di'] = 0
                self.regs['es'] = 0
            return

        # 4. INT 15h (System Services / APM Power management)
        elif vector == 0x15:
            ax = self.regs['ax']
            if ax == 0x5300: # APM Check
                self.regs['bx'] = 0x504D # "PM" signature
                self.regs['ax'] = 0x0102 # APM 1.2
                self.regs['cf'] = 0
            elif ax == 0x5301: # APM Connect
                self.regs['cf'] = 0
            elif ax == 0x5308: # Enable PM
                self.regs['cf'] = 0
            elif ax == 0x5307: # Power state
                cx = self.regs['cx']
                if cx == 0x0003: # Power off
                    print("\n[APM Power Off Command Received]")
                    print("Shutting down emulator.")
                    sys.exit(0)
            return

        # 5. INT 19h (Reboot)
        elif vector == 0x19:
            print("\n[BIOS INT 19h Reboot Command Received]")
            # Reset registers to boot values
            self.regs = {
                'ax': 0, 'bx': 0, 'cx': 0, 'dx': 0,
                'si': 0, 'di': 0, 'sp': 0x7C00, 'bp': 0,
                'ip': 0x7C00, 'cs': 0, 'ds': 0, 'es': 0, 'ss': 0,
                'zf': 0, 'cf': 0, 'sf': 0
            }
            self.halted = False
            # Reload boot sector to RAM just in case
            boot_sector = self.disk_data[:512]
            self.ram[0x7C00:0x7C00+len(boot_sector)] = boot_sector
            return

        # 6. INT 1Ah (System Time)
        elif vector == 0x1A:
            ah = (self.regs['ax'] >> 8) & 0xFF
            if ah == 0x00:
                import time
                ticks = int(time.time() * 18.206) & 0xFFFFFFFF
                self.regs['cx'] = (ticks >> 16) & 0xFFFF
                self.regs['dx'] = ticks & 0xFFFF
                self.regs['ax'] = 0  # AL = 0
            return

        print(f"\nUnimplemented interrupt vector {vector:02X} at CS:IP {self.regs['cs']:04X}:{self.regs['ip']:04X}")
        self.halted = True

def main():
    if len(sys.argv) < 2:
        print("Usage: python emu.py <disk_image.img> [--debug]")
        sys.exit(1)
        
    img_path = sys.argv[1]
    debug_mode = "--debug" in sys.argv
    
    emu = X86Emulator(img_path)
    
    # Enable Virtual Terminal Escapes for Windows (ANSI support)
    os.system("") 
    
    if debug_mode:
        print("Starting in DEBUG mode. Type 'help' for debugger commands.")
        while not emu.halted:
            cmd = input(f"\n[dbg] CS:IP={emu.regs['cs']:04X}:{emu.regs['ip']:04X} > ").strip().split()
            if not cmd:
                # Empty command repeats last step
                emu.step()
                continue
                
            dbg_cmd = cmd[0].lower()
            if dbg_cmd in ['s', 'step']:
                emu.step()
            elif dbg_cmd in ['r', 'regs']:
                emu.print_regs()
            elif dbg_cmd in ['d', 'dump']:
                if len(cmd) < 3:
                    print("Usage: dump <addr_hex> <len_dec>")
                    continue
                try:
                    addr = int(cmd[1], 16)
                    length = int(cmd[2])
                    print(f"Memory dump at {addr:05X}:")
                    for offset in range(0, length, 16):
                        line_len = min(16, length - offset)
                        chunk = emu.ram[addr+offset : addr+offset+line_len]
                        hex_str = " ".join(f"{b:02X}" for b in chunk)
                        ascii_str = "".join(chr(b) if 32 <= b <= 126 else "." for b in chunk)
                        print(f"  {addr+offset:05X}: {hex_str:<48}  |{ascii_str}|")
                except Exception as e:
                    print(f"Error parsing arguments: {e}")
            elif dbg_cmd == 'run':
                print("Resuming execution...")
                debug_mode = False
            elif dbg_cmd == 'help':
                print("Debugger Commands:")
                print("  s, step   - Execute next instruction")
                print("  r, regs   - Show CPU registers and flags")
                print("  d, dump <addr_hex> <len> - Dump memory bytes")
                print("  run       - Run program continuously")
                print("  q, quit   - Quit emulator")
            elif dbg_cmd in ['q', 'quit', 'exit']:
                sys.exit(0)
            else:
                print("Unknown debugger command. Type 'help' for help.")
    
    # Standard run loop
    while not emu.halted:
        emu.step()

if __name__ == "__main__":
    main()
