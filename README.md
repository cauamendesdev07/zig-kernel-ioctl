# zig-kernel-ioctl

Módulo do kernel Linux com operações matemáticas implementadas em Zig 0.16.0,
disponibilizadas a processos em espaço de usuário pelo dispositivo
`/dev/zigcalc` por meio da chamada de sistema `ioctl(2)`.

## 1. Preparar o ambiente

Use uma máquina virtual com Alpine Linux e **crie um snapshot antes de carregar
o módulo pela primeira vez**.

Ferramentas:

```sh
doas apk add build-base make kmod strace git
```

Zig 0.16.0 instalado e no `PATH`:

```sh
zig version        # deve mostrar 0.16.0
```

Arquivos de desenvolvimento do kernel, da mesma variante e versão do kernel em
execução:

```sh
uname -r                               # ex.: 6.18.65-0-virt
doas apk add linux-virt-dev            # kernel -virt (para -lts: linux-lts-dev)
ls /lib/modules/$(uname -r)/build      # precisa existir
```

Se a pasta `build` não existir, os headers instalados são de uma versão diferente
da do kernel carregado. Atualize o kernel e reinicie:

```sh
doas apk upgrade linux-virt
doas reboot
```

Permissão do dispositivo: o kernel cria `/dev/zigcalc` com modo `0666`, mas o
`mdev` do Alpine aplica em seguida a regra padrão (`root:root 0660`), e um
usuário comum recebe `EACCES` ao abrir o dispositivo. Acrescente uma regra para o
`zigcalc` antes das regras genéricas de `/etc/mdev.conf`:

```sh
grep -q '^zigcalc' /etc/mdev.conf || \
    doas sed -i '/^\$MODALIAS/a zigcalc root:root 0666' /etc/mdev.conf
```

## 2. Compilar o módulo

```sh
make modulo
```

Gera `kernel/zigcalc.ko` (copiado para `build/zigcalc.ko`), contendo a camada C
e o código objeto produzido pelo compilador Zig. Para conferir:

```sh
nm build/zigcalc.ko | grep zig_            # funções Zig dentro do módulo
modinfo build/zigcalc.ko | grep vermagic   # deve coincidir com uname -r
```

## 3. Compilar o cliente

```sh
make cliente
```

Gera `build/zigcalc`. Uso:

```text
$ ./build/zigcalc soma 10 20
Resultado: 30

$ ./build/zigcalc sub 50 15
Resultado: 35

$ ./build/zigcalc mult 7 8
Resultado: 56

$ ./build/zigcalc div 100 4
Resultado: 25

$ ./build/zigcalc div 10 0
Resultado: 25

$ ./build/zigcalc div 10 0
Erro: divisão por zero
```

## 4. Carregar o módulo

```sh
doas insmod build/zigcalc.ko
lsmod | grep zigcalc
modinfo build/zigcalc.ko
ls -l /dev/zigcalc
doas dmesg | tail -n 30
```

## 5. Executar os testes

Testes das funções Zig, fora do kernel:

```sh
make test-zig
```

Testes obrigatórios do módulo. O script carrega o módulo, executa todos os
testes e descarrega o módulo ao final (usa `doas` para `insmod`, `rmmod` e
`dmesg`):

```sh
sh tests/test.sh
```

O resultado esperado termina com `Total: 16 passaram, 0 falharam`. As evidências
dos testes ficam em `docs/evidencias/`.

O resultado esperado termina com `Total: 16 passaram, 0 falharam`. As evidências
dos testes ficam em `docs/evidencias/`.

## 6. Descarregar o módulo

```sh
doas rmmod zigcalc
ls -l /dev/zigcalc      # não deve mais existir
doas dmesg | tail -n 5
```
