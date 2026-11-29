// SPDX-License-Identifier: MIT
// Every call into the Android driver runs between omdroid_tls_enter and omdroid_tls_leave.
// Bionic keeps its OpenGL and stack-guard slots at tpidr_el0 + 16..47, where glibc places the
// executable's own thread-local block, so the bridge swaps those words around each call.
// The wrapper preserves x0-x7 and v0-v7 for the call, forwards four stack argument slots
// (GL entry points take at most twelve arguments) and preserves x0-x1 and v0-v3 on return.
.text
.hidden mali_dispatch
.hidden mali_proc_dispatch
.hidden omdroid_tls_enter
.hidden omdroid_tls_leave

.macro wrapper name, table, index
    .type \name, %function
\name:
    stp x29, x30, [sp, #-208]!
    mov x29, sp
    stp x0, x1, [sp, #16]
    stp x2, x3, [sp, #32]
    stp x4, x5, [sp, #48]
    stp x6, x7, [sp, #64]
    stp q0, q1, [sp, #80]
    stp q2, q3, [sp, #112]
    stp q4, q5, [sp, #144]
    stp q6, q7, [sp, #176]
    bl omdroid_tls_enter
    ldp x0, x1, [x29, #16]
    ldp x2, x3, [x29, #32]
    ldp x4, x5, [x29, #48]
    ldp x6, x7, [x29, #64]
    ldp q0, q1, [x29, #80]
    ldp q2, q3, [x29, #112]
    ldp q4, q5, [x29, #144]
    ldp q6, q7, [x29, #176]
    sub sp, sp, #32
    ldp x9, x10, [x29, #208]
    stp x9, x10, [sp]
    ldp x9, x10, [x29, #224]
    stp x9, x10, [sp, #16]
    adrp x16, \table
    add x16, x16, :lo12:\table
    ldr x16, [x16, #(\index * 8)]
    blr x16
    add sp, sp, #32
    stp x0, x1, [x29, #16]
    stp q0, q1, [x29, #80]
    stp q2, q3, [x29, #112]
    bl omdroid_tls_leave
    ldp x0, x1, [x29, #16]
    ldp q0, q1, [x29, #80]
    ldp q2, q3, [x29, #112]
    ldp x29, x30, [sp], #208
    ret
    .size \name, .-\name
.endm

.set direct_index, 0
.macro direct name
    .global \name
    wrapper \name, mali_dispatch, direct_index
    .set direct_index, direct_index + 1
.endm

.set proc_index, 0
.macro proc name
    .hidden omdroid_proc_\name
    wrapper omdroid_proc_\name, mali_proc_dispatch, proc_index
    .set proc_index, proc_index + 1
.endm

#define GL_SYMBOL(name) direct name
#include "gl-symbols.h"
#undef GL_SYMBOL

#define PROC_SYMBOL(name) proc name
#include "proc-symbols.h"
#undef PROC_SYMBOL

// Wrapper addresses in table order, for eglGetProcAddress.
.section .data.rel.ro, "aw"
.balign 8
.global mali_direct_wrappers
.hidden mali_direct_wrappers
mali_direct_wrappers:
#define GL_SYMBOL(name) .quad name
#include "gl-symbols.h"
#undef GL_SYMBOL
.global mali_proc_wrappers
.hidden mali_proc_wrappers
mali_proc_wrappers:
#define PROC_SYMBOL(name) .quad omdroid_proc_##name
#include "proc-symbols.h"
#undef PROC_SYMBOL

.section .note.GNU-stack,"",%progbits
