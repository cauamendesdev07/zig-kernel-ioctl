# zig-kernel-ioctl
#
#   make            módulo e cliente
#   make modulo     kernel/zigcalc.ko, copiado para build/zigcalc.ko
#   make cliente    build/zigcalc
#   make test-zig   testes das funções Zig, fora do kernel
#   make clean      apaga os artefatos do Kbuild e os binários de build/

KDIR ?= /lib/modules/$(shell uname -r)/build
ZIG ?= zig
ZIG_VERSAO := 0.16.0

.PHONY: all modulo cliente test-zig verifica-zig clean

all: modulo cliente

verifica-zig:
	@v=$$($(ZIG) version) && [ "$$v" = "$(ZIG_VERSAO)" ] || \
		{ echo "Zig $(ZIG_VERSAO) é necessário (encontrado: $${v:-nenhum})" >&2; exit 1; }

modulo: verifica-zig
	$(MAKE) -C $(KDIR) M=$(CURDIR)/kernel ZIG=$(ZIG) modules
	@mkdir -p build
	cp kernel/zigcalc.ko build/

cliente: verifica-zig
	@mkdir -p build
	$(ZIG) build-exe -O ReleaseSafe -fstrip -femit-bin=build/zigcalc \
		--dep abi -Mroot=client/main.zig -Mabi=kernel/zigcalc_abi.zig

test-zig: verifica-zig
	$(ZIG) test --dep zigcalc -Mroot=tests/zigcalc_test.zig -Mzigcalc=kernel/zigcalc.zig

clean:
	-$(MAKE) -C $(KDIR) M=$(CURDIR)/kernel clean
	rm -f build/zigcalc build/zigcalc.ko
