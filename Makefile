# zig-kernel-ioctl
#
#   make            módulo
#   make modulo     kernel/zigcalc.ko, copiado para build/zigcalc.ko
#   make test-zig   testes das funções Zig, fora do kernel
#   make clean      apaga os artefatos do Kbuild e o build/zigcalc.ko

KDIR ?= /lib/modules/$(shell uname -r)/build
ZIG ?= zig
ZIG_VERSAO := 0.16.0

.PHONY: all modulo test-zig verifica-zig clean

all: modulo

verifica-zig:
	@v=$$($(ZIG) version) && [ "$$v" = "$(ZIG_VERSAO)" ] || \
		{ echo "Zig $(ZIG_VERSAO) é necessário (encontrado: $${v:-nenhum})" >&2; exit 1; }

modulo: verifica-zig
	$(MAKE) -C $(KDIR) M=$(CURDIR)/kernel ZIG=$(ZIG) modules
	@mkdir -p build
	cp kernel/zigcalc.ko build/

test-zig: verifica-zig
	$(ZIG) test --dep zigcalc -Mroot=tests/zigcalc_test.zig -Mzigcalc=kernel/zigcalc.zig

clean:
	-$(MAKE) -C $(KDIR) M=$(CURDIR)/kernel clean
	rm -f build/zigcalc.ko
