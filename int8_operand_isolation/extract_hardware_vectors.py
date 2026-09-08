import struct
import math

def bf16_to_float(hex_str):
    fp32_int = int(hex_str.strip(), 16) << 16
    return struct.unpack('>f', struct.pack('>I', fp32_int))[0]

with open('real_weights_bf16.hex', 'r') as f:
    w_bf16 = f.readlines()
with open('real_activations_bf16.hex', 'r') as f:
    a_bf16 = f.readlines()

w_floats = [bf16_to_float(w) for w in w_bf16 if w.strip()]
a_floats = [bf16_to_float(a) for a in a_bf16 if a.strip()]

# Global Activation Scale
global_max_a = max((abs(x) for x in a_floats), default=0)
global_a_scale_float = global_max_a / 127.0 if global_max_a != 0 else 0

with open('mem_weights_int8.hex', 'w') as fw, \
     open('mem_activations_int8.hex', 'w') as fa, \
     open('mem_scales.hex', 'w') as fs:

    # Chunk BOTH arrays by 16
    for i in range(0, max(len(w_floats), len(a_floats)), 16):
        w_chunk = w_floats[i:i+16]
        a_chunk = a_floats[i:i+16]
        
        if len(w_chunk) < 16: w_chunk += [0.0] * (16 - len(w_chunk))
        if len(a_chunk) < 16: a_chunk += [0.0] * (16 - len(a_chunk))
        
        max_w = max(abs(x) for x in w_chunk)
        w_scale_float = max_w / 127.0 if max_w != 0 else 0
        
        # Quantize arrays
        w_int8 = [max(-128, min(127, int(round(x / w_scale_float)))) if w_scale_float != 0 else 0 for x in w_chunk]
        a_int8 = [max(-128, min(127, int(round(x / global_a_scale_float)))) if global_a_scale_float != 0 else 0 for x in a_chunk]
        
        combined_float_scale = w_scale_float * global_a_scale_float
        if combined_float_scale == 0:
            final_scale_int, final_shift = 0, 0
        else:
            optimal_shift = math.floor(math.log2(65535 / combined_float_scale))
            final_shift = min(31, max(0, optimal_shift))
            final_scale_int = int(round(combined_float_scale * (1 << final_shift)))
        
        # Pack 128-bit strings
        hex_w = "".join([f"{w & 0xFF:02X}" for w in reversed(w_int8)])
        hex_a = "".join([f"{a & 0xFF:02X}" for a in reversed(a_int8)])
        
        fw.write(f"{hex_w}\n")
        fa.write(f"{hex_a}\n")
        fs.write(f"{final_scale_int & 0xFFFF:04X} {final_shift & 0x1F:02X}\n")

print("Hardware hex files generated successfully. 128-bit Activation Bus packing complete.")