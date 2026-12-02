import os

def generate_precision_files(input_file, prefix):
    if not os.path.exists(input_file):
        print(f"Error: {input_file} not found. Skipping...")
        return

    with open(input_file, 'r') as f:
        lines = f.readlines()

    # Open 4 output files for the 4 precision levels
    f8 = open(f"{prefix}_int8.hex", 'w')
    f6 = open(f"{prefix}_int6.hex", 'w')
    f4 = open(f"{prefix}_int4.hex", 'w')
    f2 = open(f"{prefix}_int2.hex", 'w')

    valid_count = 0
    for line in lines:
        line = line.strip()
        if not line: 
            continue
            
        try:
            # Parse the 16-bit hex value
            val16 = int(line, 16)
            
            # Slice the raw toggling bits for each precision
            val8 = val16 & 0xFF  # Bottom 8 bits
            val6 = val16 & 0x3F  # Bottom 6 bits
            val4 = val16 & 0x0F  # Bottom 4 bits
            val2 = val16 & 0x03  # Bottom 2 bits
            
            # Write out as 2-digit hex (e.g., '0f', '3a')
            f8.write(f"{val8:02x}\n")
            f6.write(f"{val6:02x}\n")
            f4.write(f"{val4:02x}\n")
            f2.write(f"{val2:02x}\n")
            
            valid_count += 1
        except ValueError:
            # Ignores non-hex text headers automatically
            pass

    f8.close()
    f6.close()
    f4.close()
    f2.close()
    print(f"Successfully generated 8, 6, 4, and 2-bit files for {prefix}! ({valid_count} values)")

# Generate the 8 files needed for the testbench
generate_precision_files("real_weights.hex", "real_weights")
generate_precision_files("real_activations.hex", "real_activations")