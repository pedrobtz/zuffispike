/* Assembles libffi's libffi/src/x86/unix64.S on its target only. */
#if defined(__x86_64__) && !defined(_WIN64)
#include "../libffi/src/x86/unix64.S"
#elif defined(__linux__) && defined(__ELF__)
/* An empty object would otherwise ask for an executable stack. */
.section .note.GNU-stack,"",%progbits
#endif
