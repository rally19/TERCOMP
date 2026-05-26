import sys
import os
import io

sys.path.append(os.path.abspath('.'))
import emu

class TracingEmulator(emu.X86Emulator):
    def step(self):
        if self.regs['cs'] == 0x0800 and self.regs['ip'] == 0x0373:
            si_addr = self.get_phys_addr('ds', self.regs['si'])
            di_addr = self.get_phys_addr('ds', self.regs['di'])
            
            str_si = []
            addr = si_addr
            while True:
                b = self.ram[addr]
                if b == 0:
                    break
                str_si.append(chr(b))
                addr += 1
            str_si = "".join(str_si)
            
            str_di = []
            addr = di_addr
            while True:
                b = self.ram[addr]
                if b == 0:
                    break
                str_di.append(chr(b))
                addr += 1
            str_di = "".join(str_di)
            
            sys.__stdout__.write(f"[strcmp trace] Comparing SI='{str_si}' (at 0x{self.regs['si']:04X}) with DI='{str_di}' (at 0x{self.regs['di']:04X})\n")
            
        super().step()

class MockMsvcrt:
    def __init__(self, input_str):
        self.input_str = input_str
        self.idx = 0
        
    def getch(self):
        if self.idx < len(self.input_str):
            char = self.input_str[self.idx]
            self.idx += 1
            return char.encode('ascii')
        else:
            return b'\r'
            
    def kbhit(self):
        return self.idx < len(self.input_str)

def run_test():
    input_sequence = "dir\rtype readme.txt\rrun hello.bin\r \rrun pong.bin\r\rwwwwsssq\rrun snake.bin\r\rq\r"
    
    mock_msvcrt = MockMsvcrt(input_sequence)
    emu.msvcrt = mock_msvcrt
    
    old_stdout = sys.stdout
    captured_output = io.StringIO()
    sys.stdout = captured_output
    
    try:
        emulator = TracingEmulator("tercomp.img")
        
        for _ in range(5000000):
            if emulator.halted:
                break
            emulator.step()
            if mock_msvcrt.idx >= len(input_sequence) and captured_output.getvalue().endswith("TERCOMP> "):
                break
    finally:
        sys.stdout = old_stdout
        
    output = captured_output.getvalue()
    print("--- Captured Output ---")
    print(output)
    print("-----------------------")
    
    # Assertions
    assert "HELLO.BIN" in output, "HELLO.BIN not found in directory listing!"
    assert "SNAKE.BIN" in output, "SNAKE.BIN not found in directory listing!"
    assert "README.TXT" in output, "README.TXT not found in directory listing!"
    assert "393" in output or "393 bytes" in output, "Incorrect size for HELLO.BIN!"
    assert "669" in output or "669 bytes" in output, "Incorrect size for README.TXT!"
    assert "WELCOME TO TERCOMP" in output, "README content not printed!"
    assert "HELLO FROM USER SPACE!" in output, "hello.bin did not run successfully!"
    assert "Exiting program. Returning to TERCOMP..." in output, "hello.bin did not exit correctly!"
    
    prompt_count = output.count("TERCOMP> ")
    print(f"Number of prompt occurrences: {prompt_count}")
    assert prompt_count >= 5, f"Prompt did not print enough times! Expected >= 5, got {prompt_count}"
    
    print("All emulator tests passed successfully!")

if __name__ == "__main__":
    run_test()
