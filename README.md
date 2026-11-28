# Interview_SystemVerilog

[![SystemVerilog](https://img.shields.io/badge/SystemVerilog-HDL%2FVerification-informational)](https://github.com/topics/systemverilog)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

## Overview

Interview_SystemVerilog is a comprehensive study repository for SystemVerilog interview preparation. It covers design fundamentals, advanced verification techniques, Universal Verification Methodology (UVM), and constrained random verification. This repository is designed as a self-paced learning resource combining conceptual documentation with practical coding challenges.

## Topics Covered

- **Design Features**: Data types, enumerations, interfaces, modports, procedural blocks, packages, and type definitions
- **Verification Features**: Object-oriented programming, randomisation, constraints, functional coverage, and assertions
- **UVM Framework**: Architecture, sequences, drivers, monitors, scoreboards, factory patterns, and configuration
- **Advanced Techniques**: Virtual interfaces, parameterised classes, DPI-C integration, and advanced constraint patterns
- **Assessment**: Self-assessment quizzes covering design, verification, and UVM fundamentals

## Table of Contents

1. [Design Features](./01_design_features/)
   - Data Types and Enumerations
   - Interfaces and Modports
   - Always Blocks (FF, Combinational, Latch)
   - Packages and Type Definitions
   - Coding Challenges

2. [Verification Features](./02_verification_features/)
   - Classes and Object-Oriented Programming
   - Randomisation and Constraints
   - Functional Coverage
   - Assertions and SystemVerilog Assertions (SVA)
   - Coding Challenges

3. [UVM Framework](./03_uvm/)
   - UVM Architecture and Component Hierarchy
   - Sequences and Drivers
   - Scoreboards and Checkers
   - Factory Pattern and Configuration Database
   - Coding Challenges

4. [Advanced Topics](./04_advanced/)
   - Virtual Interfaces
   - Parameterised Classes
   - DPI-C Integration
   - Advanced Constraint Patterns

5. [Quizzes](./05_quizzes/)
   - Design Quiz
   - Verification Quiz
   - UVM Quiz

## How to Use

This repository is structured for self-directed learning with the following suggested approach:

1. **Read the Conceptual Material**: Start with the markdown files in each section to understand the fundamental concepts. Each file explains key principles and provides code examples.

2. **Study Code Examples**: Review the provided code examples within each section. Pay attention to syntax, design patterns, and best practices.

3. **Work Through Challenges**: Complete the coding challenges in each section to apply what you've learned. These challenges are designed to reinforce understanding and build practical skills.

4. **Self-Assess with Quizzes**: Use the quizzes in the `05_quizzes/` directory to test your knowledge across all topic areas. Review areas where you're less confident.

5. **Iterative Learning**: Revisit sections as needed. SystemVerilog is a complex language, and iterative review strengthens mastery.

### Recommended Learning Path

- **Beginners**: Follow the directory order (01 → 05). Spend extra time on design features and verification fundamentals.
- **Intermediate**: Focus on verification features and UVM if you have design experience. Reference design features as needed.
- **Advanced**: Dive into advanced topics and UVM patterns. Challenge yourself with complex constraint scenarios.

## Repository Structure

```
Interview_SystemVerilog/
├── 01_design_features/           # HDL design fundamentals
│   ├── *.md                       # Conceptual documentation
│   └── coding_challenges/         # Practical design exercises
├── 02_verification_features/      # Verification methodology
│   ├── *.md                       # Conceptual documentation
│   └── coding_challenges/         # Practical verification exercises
├── 03_uvm/                        # UVM framework deep-dive
│   ├── *.md                       # Conceptual documentation
│   └── coding_challenges/         # Practical UVM exercises
├── 04_advanced/                   # Advanced topics
│   └── *.md                       # Advanced concept documentation
├── 05_quizzes/                    # Self-assessment quizzes
│   └── *.md                       # Quiz questions and answers
├── README.md                      # This file
├── LICENSE                        # MIT License
└── .gitignore                     # Git ignore rules
```

## Related Repositories

- **[Verification Bridge: cocotb, Verilator and Golden Models](https://brendanjameslynskey.github.io/SimEng_05_Verification_Bridge_cocotb/)** — constrained-random stimulus, functional coverage crosses and a seeded bug on a SystemVerilog NTT core; code in [RTL_CoSim_NTT](https://github.com/BrendanJamesLynskey/RTL_CoSim_NTT) ([Simulation Engineering Toolkit](https://github.com/BrendanJamesLynskey/SimEng_Hub_Toolkit))
- Worked example: how the BRV32P core is checked: [lockstep against a reference model, directed tests and formal work](https://github.com/BrendanJamesLynskey/RISCV_RV32IMC_5stage/blob/main/README.md#verification-status)

## Contributing

Contributions are welcome. Please ensure:

1. **Content Quality**: Documentation should be clear, technically accurate, and suitable for interview preparation.
2. **Code Style**: SystemVerilog code should follow IEEE 1800-2017 standards and industry best practices.
3. **Commit Messages**: Use descriptive commit messages that explain the purpose of changes.
4. **Testing**: Verify code examples compile and simulate correctly before submission.
5. **Documentation**: Update relevant markdown files if you add or modify challenges.

To contribute:
- Fork the repository
- Create a feature branch (`git checkout -b feature/your-contribution`)
- Commit your changes with clear messages
- Push to your fork and submit a pull request

## Requirements

To work with the code examples in this repository, you will need:

- A SystemVerilog compiler and simulator (e.g., VCS, ModelSim, Vivado, or an open-source alternative like Icarus Verilog with SystemVerilog extensions)
- Basic familiarity with command-line tools and Makefiles (optional but recommended)
- UVM library (for 03_uvm/ examples)

## License

This repository is licensed under the MIT License. See [LICENSE](./LICENSE) for details.

## Contact

For questions, suggestions, or corrections, please open an issue or contact the repository maintainer.

---

**Note**: This repository is designed for educational purposes and interview preparation. While the content reflects current industry practices, always verify concepts with official IEEE standards and your specific tool documentation.
