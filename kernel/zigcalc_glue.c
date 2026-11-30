// SPDX-License-Identifier: GPL-2.0
/*
 * Camada mínima de integração do zigcalc com o kernel.
 *
 * Registra o dispositivo, recebe o ioctl e transfere os dados entre os espaços
 * de endereçamento. A identificação da operação, a validação e os cálculos
 * ficam em zigcalc.zig.
 */
#define pr_fmt(fmt) KBUILD_MODNAME ": " fmt

#include <linux/compat.h>
#include <linux/errno.h>
#include <linux/fs.h>
#include <linux/init.h>
#include <linux/miscdevice.h>
#include <linux/module.h>
#include <linux/sched.h>
#include <linux/uaccess.h>

#include "zigcalc_ioctl.h"

/* Exportadas por zigcalc.zig com a ABI C. */
int zig_validar_comando(unsigned int cmd);
int zig_executar(unsigned int cmd, struct zigcalc_requisicao *req);

/* Códigos de erro repetidos em zigcalc_abi.zig. */
static_assert(EFAULT == 14);
static_assert(ENOTTY == 25);
static_assert(EDOM == 33);
static_assert(ERANGE == 34);

static long zigcalc_ioctl(struct file *file, unsigned int cmd, unsigned long arg)
{
	void __user *usuario = (void __user *)arg;
	struct zigcalc_requisicao req;
	int ret;

	/* Um comando que não é nosso é recusado antes de ler memória do usuário. */
	ret = zig_validar_comando(cmd);
	if (ret)
		goto falha;

	if (copy_from_user(&req, usuario, sizeof(req))) {
		ret = -EFAULT;
		goto falha;
	}

	/* req vive na pilha desta chamada: não há estado compartilhado a travar. */
	ret = zig_executar(cmd, &req);
	if (ret)
		goto falha;

	if (copy_to_user(usuario, &req, sizeof(req))) {
		ret = -EFAULT;
		goto falha;
	}

	return 0;

falha:
	/* Provocável por qualquer processo; o limite evita inundar o log. */
	pr_warn_ratelimited("pid %d: comando 0x%08x recusado (erro %d)\n",
			    task_pid_nr(current), cmd, ret);
	return ret;
}

static const struct file_operations zigcalc_fops = {
	.owner		= THIS_MODULE,
	.unlocked_ioctl	= zigcalc_ioctl,
	/* A estrutura tem o mesmo leiaute em processos de 32 bits. */
	.compat_ioctl	= compat_ptr_ioctl,
	.llseek		= noop_llseek,
};

static struct miscdevice zigcalc_dev = {
	.minor	= MISC_DYNAMIC_MINOR,
	.name	= "zigcalc",
	.fops	= &zigcalc_fops,
	.mode	= 0666,	/* só faz contas: não exige privilégio */
};

static int __init zigcalc_init(void)
{
	int ret = misc_register(&zigcalc_dev);

	if (ret) {
		pr_err("falha ao registrar o dispositivo (erro %d)\n", ret);
		return ret;
	}

	pr_info("carregado; /dev/zigcalc em %d:%d\n", MISC_MAJOR, zigcalc_dev.minor);
	return 0;
}

static void __exit zigcalc_exit(void)
{
	misc_deregister(&zigcalc_dev);
	pr_info("descarregado\n");
}

module_init(zigcalc_init);
module_exit(zigcalc_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("Gabriel Frasão");
MODULE_DESCRIPTION("Calculadora em Zig acessada por ioctl(2)");
MODULE_VERSION("1.0");
