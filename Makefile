# zig-kernel-ioctl
#
#   make test-zig   testes das funções Zig, fora do kernel

ZIG ?= zig
ZIG_VERSAO := 0.16.0

.PHONY: all test-zig verifica-zig

all: test-zig

verifica-zig:
	@v=$$($(ZIG) version) && [ "$$v" = "$(ZIG_VERSAO)" ] || \
		{ echo "Zig $(ZIG_VERSAO) é necessário (encontrado: $${v:-nenhum})" >&2; exit 1; }

test-zig: verifica-zig
	$(ZIG) test --dep zigcalc -Mroot=tests/zigcalc_test.zig -Mzigcalc=kernel/zigcalc.zig
