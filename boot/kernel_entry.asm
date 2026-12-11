[bits 64]
%include "macros.inc"

global _start
global keyboard_isr
global timer_isr
global syscall_isr
global user_test
global user_test_end
global start_first_process

extern kernel_main
extern keyboard_handler
extern scheluder
extern syscall_handler

section .text
_start:
	call kernel_main
	jmp $

keyboard_isr:
	pushall
	call keyboard_handler
	popall
	iretq

timer_isr:
	pushall
	call scheluder
	popall
	iretq

syscall_isr:
	pushall

	mov rdi, rsp
	call syscall_handler

	popall
	iretq

start_first_process:
;	mov cr3, rsi
;	mov rsp, rdi
	mov word[0xb8000], 0x0f41
	mov word[0xb8002], 0x0f42
	popall
	iretq

user_test:
	mov word [0xb8000], 0x0f41
	mov word [0xb8002], 0x0f42
	mov word [0xb8004], 0x0f43
	mov word [0xb8006], 0x0f44
	jmp user_test
user_test_end:
