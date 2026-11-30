/* SPDX-License-Identifier: GPL-2.0 */
/*
 * Interface de /dev/zigcalc.
 *
 * Espelhada em zigcalc_abi.zig, usado pelo lado Zig do módulo e pelo cliente.
 * As asserções no fim do arquivo impedem que os dois divirjam.
 */
#ifndef ZIGCALC_IOCTL_H
#define ZIGCALC_IOCTL_H

#include <linux/ioctl.h>
#include <linux/types.h>

struct zigcalc_requisicao {
	__s32 a;		/* primeiro operando */
	__s32 b;		/* segundo operando */
	__s32 resultado;	/* preenchido pelo kernel em caso de sucesso */
};

/* 'Z' 01-04: sem conflito em Documentation/userspace-api/ioctl/ioctl-number.rst */
#define ZIGCALC_IOC_MAGIC 'Z'

#define ZIGCALC_IOC_SOMA _IOWR(ZIGCALC_IOC_MAGIC, 1, struct zigcalc_requisicao)
#define ZIGCALC_IOC_SUB  _IOWR(ZIGCALC_IOC_MAGIC, 2, struct zigcalc_requisicao)
#define ZIGCALC_IOC_MULT _IOWR(ZIGCALC_IOC_MAGIC, 3, struct zigcalc_requisicao)
#define ZIGCALC_IOC_DIV  _IOWR(ZIGCALC_IOC_MAGIC, 4, struct zigcalc_requisicao)

_Static_assert(sizeof(struct zigcalc_requisicao) == 12, "tamanho da ABI");
_Static_assert(__builtin_offsetof(struct zigcalc_requisicao, a) == 0, "ABI: a");
_Static_assert(__builtin_offsetof(struct zigcalc_requisicao, b) == 4, "ABI: b");
_Static_assert(__builtin_offsetof(struct zigcalc_requisicao, resultado) == 8,
	       "ABI: resultado");
_Static_assert(ZIGCALC_IOC_SOMA == 0xC00C5A01, "ABI: soma");
_Static_assert(ZIGCALC_IOC_SUB == 0xC00C5A02, "ABI: sub");
_Static_assert(ZIGCALC_IOC_MULT == 0xC00C5A03, "ABI: mult");
_Static_assert(ZIGCALC_IOC_DIV == 0xC00C5A04, "ABI: div");

#endif /* ZIGCALC_IOCTL_H */
