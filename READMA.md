# Jack Language to Hack Assembly Compiler (Nand to Tetris)

A complete, from-scratch compiler developed as part of the Nand to Tetris courses. It translates high-level **Jack** (an object-oriented language) into **Hack Assembly** architecture, targeting a 16-bit virtual computer system.

## 🚀 Overview & Architecture
The compiler pipeline was built incrementally and comprises the following core components, organized by project stages:
* **Lexer / Tokenizer (`exe0`, `exe1`):** Parses raw characters and handles character streams into valid language tokens.
* **Parser (`exe2`):** Constructs a structured Abstract Syntax Tree (AST) while enforcing strict language grammar rules.
* **VM Code Generation (`compilerToVM`):** Translates the high-level program structure into intermediate stack-based Virtual Machine instructions.
* **Full Compiler Chain (`exe4`):** Integrates the full pipeline to output optimized Hack Assembly code.
* **Custom Application (`game`):** A functional project/game written in Jack to demonstrate the compiler's capabilities in real-time execution.

## 🧠 Technical Highlight: The Choice of Raku
To complete this intensive compiler architecture under a tight academic schedule, I independently mastered and utilized **Raku (Perl 6)**. Leveraging Raku's robust built-in text-processing capabilities and advanced regex engine allowed for powerful grammar definitions, showcasing high technical autonomy and rapid self-learning of unfamiliar environments.