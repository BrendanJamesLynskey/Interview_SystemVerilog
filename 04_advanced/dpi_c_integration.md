# DPI-C Integration

## Overview

The Direct Programming Interface (DPI) enables calling C/C++ functions from SystemVerilog and vice versa. DPI-C is essential for testbenches that require external processing, C libraries, or hardware models not easily expressed in SystemVerilog.

## Core Concepts

### Import: Calling C Functions from SystemVerilog

C functions are declared in SystemVerilog with the `import "DPI-C"` keyword.

```systemverilog
// C function declaration in SystemVerilog
import "DPI-C" function int compute_checksum(bit [7:0] data[], int length);

// Usage in SystemVerilog
module testbench;
  bit [7:0] payload [64];
  int checksum;

  initial begin
    checksum = compute_checksum(payload, 64);
    $display("Checksum: %d", checksum);
  end
endmodule
```

### Corresponding C Function

```c
// C implementation
#include <stdio.h>

int compute_checksum(unsigned char *data, int length) {
  int sum = 0;
  for (int i = 0; i < length; i++) {
    sum += data[i];
  }
  return sum & 0xFF;
}
```

### Export: Calling SystemVerilog Tasks from C

SystemVerilog tasks can be exported for C to call.

```systemverilog
// Export task declaration
export "DPI-C" task notify_simulation;

task notify_simulation(string message);
  $display("C notification: %s", message);
endtask
```

### C Function Calling Export Task

```c
// Extern declaration in C
extern void notify_simulation(const char *message);

void process_external_data(void) {
  notify_simulation("Processing complete");
}
```

### Type Mapping

SystemVerilog and C types must be compatible or explicitly mapped.

| SystemVerilog | C Type |
|---|---|
| `bit`, `logic` | `unsigned char`, `svBit` |
| `byte` | `char` |
| `int` | `int` |
| `longint` | `long long` |
| `real` | `double` |
| `string` | `const char *` |
| Arrays | Pointers (C) |
| Classes | Not directly callable |

```systemverilog
import "DPI-C" function void process_data(
  bit [7:0] data_array[],
  int array_size,
  real timestamp
);
```

### String Handling

Strings require careful handling due to memory allocation differences.

```systemverilog
import "DPI-C" function string get_version();

initial begin
  string version = get_version();
  $display("Version: %s", version);
end
```

### C Implementation with String Return

```c
const char* get_version(void) {
  static char version[] = "1.2.3";
  return version;  // Must be statically allocated
}
```

## DPI Context

The context object provides access to simulation state and variables.

```c
#include "svdpi.h"

void access_dpi_context(void) {
  svScope scope = svGetScope();
  // Can access scope information
}
```

## Limitations and Considerations

- **Performance**: DPI calls have overhead; use for non-performance-critical paths
- **Memory Management**: C pointers to SystemVerilog data are valid only during function call
- **Type Safety**: No automatic type checking between SV and C
- **Timing**: C functions execute in zero simulation time
- **Thread Safety**: SV kernels vary in DPI thread safety guarantees

## Common Use Cases

1. **External Data Processing**: Checksums, encryption, compression
2. **System Model Integration**: Software models, CPU simulators
3. **Waveform Analysis**: Custom processing of simulation data
4. **Stimulus Generation**: Algorithmic stimulus derived from external sources
5. **Debugging Aids**: Custom logging and analysis functions

## Key Interview Topics

1. Import and export syntax
2. Type mapping between SystemVerilog and C
3. Array and string handling
4. Context and scope management
5. Performance considerations
6. Common pitfalls and debugging
7. Testbench integration patterns
8. Compilation and linking procedures

## Further Reading

- IEEE 1800-2017 Section 35: DPI-C
- SystemVerilog DPI-C implementation guide
- Tool-specific DPI documentation (VCS, ModelSim, Vivado)
