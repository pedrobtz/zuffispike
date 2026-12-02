/* Assembles libffi's libffi/src/aarch64/sysv.S on its target only. */
#if defined(__aarch64__)
#include "../libffi/src/aarch64/sysv.S"
#elif defined(__linux__) && defined(__ELF__)
/* An empty object would otherwise ask for an executable stack. */
.section .note.GNU-stack,"",%progbits
#endif
