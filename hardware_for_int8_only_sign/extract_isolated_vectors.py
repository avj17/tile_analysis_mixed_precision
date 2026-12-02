import struct
import math

def bf16_to_float(hex_str):
    fp32_int = int(hex_str.strip(), 16) << 16
    return struct.unpack('>f', struct.pack('>I', fp32_int))[0]

# 1. Read the real data
with open('real_weights_bf16.hex', 'r') as f:
    w_bf16 = f.readlines()
with open('real_activations_bf16.hex', 'r') as f:
    a_bf16 = f.readlines()

w_floats = [bf16_to_float(w) for w in w_bf16 if w.strip()]
a_floats = [bf16_to_float(a) for a in a_bf16 if a.strip()]

# 2. Global Activation Scale
global_max_a = max((abs(x) for x in a_floats), default=0)
global_a_scale_float = global_max_a / 127.0 if global_max_a != 0 else 0

# 3. Process and write ONE VALUE PER LINE
with open('iso_weights.hex', 'w') as fw, open('iso_activations.hex', 'w') as fa:
    
    # Chunk by 16 just to calculate the scale accurately like the hardware does
    for i in range(0, max(len(w_floats), len(a_floats)), 16):
        w_chunk = w_floats[i:i+16]
        a_chunk = a_floats[i:i+16]
        
        if len(w_chunk) < 16: w_chunk += [0.0] * (16 - len(w_chunk))
        if len(a_chunk) < 16: a_chunk += [0.0] * (16 - len(a_chunk))
        
        max_w = max(abs(x) for x in w_chunk)
        w_scale_float = max_w / 127.0 if max_w != 0 else 0
        
        w_int8 = [max(-128, min(127, int(round(x / w_scale_float)))) if w_scale_float != 0 else 0 for x in w_chunk]
        a_int8 = [max(-128, min(127, int(round(x / global_a_scale_float)))) if global_a_scale_float != 0 else 0 for x in a_chunk]
        
        # Write exactly ONE 8-bit hex value per line
        for w in w_int8:
            fw.write(f"{w & 0xFF:02X}\n")
        for a in a_int8:
            fa.write(f"{a & 0xFF:02X}\n")

print("Isolated 8-bit hex files generated successfully (1 value per line).")