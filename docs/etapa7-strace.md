cat > docs/etapa7-strace.md <<'EOF'
# Etapa 7 — Investigação utilizando strace

Comando executado (saída completa em `docs/evidencias/strace.txt`):

```text
strace -e trace=openat,ioctl,close ./build/zigcalc soma 10 20
```

## 1. O que o strace mostra

| Item pedido | Na saída | Significado |
|---|---|---|
| Abertura do dispositivo | `openat(AT_FDCWD, "/dev/zigcalc", O_RDWR\|O_CLOEXEC)` | o cliente abre o nó de dispositivo para leitura e escrita |
| Descritor de arquivo | `= 3` | 0, 1 e 2 já são stdin, stdout e stderr; o primeiro livre é o 3 |
| Chamada `ioctl` | `ioctl(3, ..., 0x7ffe...)` | o terceiro argumento é o endereço da `struct zigcalc_requisicao` na pilha do cliente, em espaço de usuário |
| Comando enviado | `_IOC(_IOC_READ\|_IOC_WRITE, 0x5a, 0x1, 0xc)` | é `ZIGCALC_IOC_SOMA` = `0xC00C5A01` |
| Valor retornado | `= 0` | sucesso; o resultado foi escrito pelo kernel na estrutura do usuário |
| Fechamento | `close(3) = 0` | o descritor é liberado |

Decodificação do comando `0xC00C5A01` (`include/uapi/asm-generic/ioctl.h`):

| Bits | Valor | Campo |
|---|---|---|
| 31–30 | `11` | direção: `_IOC_READ \| _IOC_WRITE` (é um `_IOWR`) |
| 29–16 | `0x00C` = 12 | tamanho: `sizeof(struct zigcalc_requisicao)` (3 × `int32_t`) |
| 15–8 | `0x5A` = `'Z'` | tipo (número mágico do driver) |
| 7–0 | `0x01` | número do comando: soma |

## 2. Por que aparece `ioctl` e não `zig_soma`?

O strace usa `ptrace(2)` para interromper o processo na entrada e na saída de
cada **chamada de sistema**, ou seja, apenas nas transições entre espaço de
usuário e espaço de kernel. Ele não enxerga o que acontece dentro do kernel.

`zig_soma` não é uma chamada de sistema: não tem número na tabela de syscalls
(`arch/x86/entry/syscalls/syscall_64.tbl`), e um processo não pode chamá-la
diretamente. É uma função comum, exportada pelo código Zig com ABI C e ligada
dentro de `zigcalc.ko`. Ela é chamada por outra função do kernel depois que a
transição de privilégio já aconteceu. A única syscall envolvida é a
`ioctl` (número 16 em x86-64), que já existe no Linux.

## 3. Como a execução chega à função Zig

```text
cliente (anel 3)  ioctl(3, 0xC00C5A01, &req)  → instrução syscall, rax = 16
──────────────── fronteira usuário / kernel ────────────────
entry_SYSCALL_64        arch/x86/entry/entry_64.S
do_syscall_64           arch/x86/entry/syscall_64.c
__x64_sys_ioctl         fs/ioctl.c: SYSCALL_DEFINE3(ioctl, ...)
  fd 3 → struct file    a tabela f_op foi instalada no open por misc_open
do_vfs_ioctl            não é um comando genérico → -ENOIOCTLCMD
vfs_ioctl               filp->f_op->unlocked_ioctl(filp, cmd, arg)
zigcalc_ioctl (C)       zig_validar_comando, copy_from_user
zig_executar (Zig)      identifica a operação e chama zig_soma
zig_soma (Zig)          @addWithOverflow; grava req.resultado = 30
zigcalc_ioctl (C)       copy_to_user; return 0
──────────────── retorno ao espaço de usuário ────────────────
cliente                 ioctl devolve 0; lê req.resultado e imprime "Resultado: 30"
```

Tudo entre as duas linhas tracejadas acontece numa única chamada de sistema.
Por isso o strace mostra apenas uma linha `ioctl` e o seu valor de retorno.
