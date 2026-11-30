# Etapa 1 — Investigação do kernel Linux

Código consultado: **Linux 6.18.65** (repositório `stable`), a versão empacotada
como `linux-lts` no Alpine 3.24. As linhas citadas valem para essa versão; podem
ser conferidas em
<https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/tree/?h=v6.18.65>.

## 1. Mapa do que foi localizado

| Item pedido | Arquivo | Símbolo (linha) |
|---|---|---|
| `struct file_operations` | `include/linux/fs.h` | 2347 |
| campo `unlocked_ioctl` | `include/linux/fs.h` | 2359 |
| campo `compat_ioctl` | `include/linux/fs.h` | 2360 |
| syscall `ioctl` | `fs/ioctl.c` | `SYSCALL_DEFINE3(ioctl, ...)` (583) |
| comandos genéricos do VFS | `fs/ioctl.c` | `do_vfs_ioctl` (492) |
| chamada do driver | `fs/ioctl.c` | `vfs_ioctl` (44) |
| número da syscall em x86-64 | `arch/x86/entry/syscalls/syscall_64.tbl` | 16 → `sys_ioctl` (28) |
| entrada da syscall | `arch/x86/entry/entry_64.S` | `entry_SYSCALL_64` (87) |
| despacho da syscall | `arch/x86/entry/syscall_64.c` | `do_syscall_64` (87), `do_syscall_x64` (53), `x64_sys_call` (35) |
| descritor → `struct file` | `fs/file.c` | `fdget` (1179), `__fget_light` (1153) |
| inode de dispositivo | `fs/inode.c` | `init_special_inode` (2571) |
| abertura genérica | `fs/open.c` | `do_dentry_open` (903) |
| abertura de dispositivo de caractere | `fs/char_dev.c` | `chrdev_open` (373), `def_chr_fops` (452) |
| busca por major/minor | `drivers/base/map.c` | `kobj_lookup` (95) |
| dispositivos *misc* | `drivers/char/misc.c` | `misc_open` (118), `misc_register` (209), `misc_deregister` (284) |
| cópia usuário → kernel | `include/linux/uaccess.h` | `copy_from_user` (205), `_inline_copy_from_user` (159) |
| cópia kernel → usuário | `include/linux/uaccess.h` | `copy_to_user` (217), `_inline_copy_to_user` (190) |
| versões fora de linha | `lib/usercopy.c` | `_copy_from_user`, `_copy_to_user` |
| cópia em x86-64 | `arch/x86/include/asm/uaccess_64.h` | `raw_copy_from_user` (139), `copy_user_generic` (119) |
| recuperação de falta de página | `arch/x86/mm/extable.c` | `fixup_exception` (299), `ex_handler_uaccess` (157) |
| codificação dos comandos | `include/uapi/asm-generic/ioctl.h` | `_IOC` (69), `_IOWR` (88) |

## 2. `struct file_operations` e `unlocked_ioctl`

`struct file_operations` é uma tabela de ponteiros de função. Cada arquivo aberto
(`struct file`) aponta para uma tabela em `f_op`, e é por ela que o VFS chama o
código específico sem saber quem o implementa. O campo relevante é:

```c
long (*unlocked_ioctl) (struct file *, unsigned int, unsigned long);
```

- recebe o arquivo aberto, o número do comando e um `unsigned long` que o driver
  interpreta (aqui, o endereço de usuário da estrutura);
- "unlocked" é herança histórica: o antigo `.ioctl` rodava sob o *Big Kernel
  Lock*; este não adquire nenhuma trava global, portanto várias chamadas podem
  executar ao mesmo tempo e a sincronização é responsabilidade do driver;
- `compat_ioctl` atende processos de 32 bits num kernel de 64 bits. Como a nossa
  estrutura só possui campos de 32 bits, o leiaute é igual nos dois casos e basta
  `compat_ptr_ioctl`, do próprio kernel;
- o campo `owner` permite contar referências ao módulo (via `fops_get`) e impede
  que ele seja descarregado enquanto houver descritores abertos.

## 3. Implementação da syscall `ioctl`

`SYSCALL_DEFINE3(ioctl, fd, cmd, arg)`, em `fs/ioctl.c`:

1. `CLASS(fd, f)(fd)` converte o descritor em `struct file` (libera sozinho ao
   sair do escopo); descritor inválido devolve `-EBADF`;
2. `security_file_ioctl` dá aos LSMs a chance de negar a operação;
3. `do_vfs_ioctl` trata os comandos comuns a qualquer arquivo (`FIOCLEX`,
   `FIONBIO`, `FIFREEZE`, ...) e devolve `-ENOIOCTLCMD` quando não reconhece;
4. nesse caso, `vfs_ioctl` chama `filp->f_op->unlocked_ioctl(...)`. Se o ponteiro
   for nulo, ou se o driver devolver `-ENOIOCTLCMD`, o resultado é `-ENOTTY`.

Por isso um comando desconhecido deve resultar em `-ENOTTY`, e por isso um driver
deve usar números próprios: um comando que coincidisse com um dos genéricos seria
consumido por `do_vfs_ioctl` e nunca chegaria a ele.

O número do comando codifica direção, tamanho, tipo e sequência
(`include/uapi/asm-generic/ioctl.h`): bits 0–7 sequência, 8–15 tipo, 16–29
tamanho, 30–31 direção. Escolhemos o tipo `'Z'` com sequências 1 a 4; em
`Documentation/userspace-api/ioctl/ioctl-number.rst`, `'Z'` só consta para 14–15.

## 4. Como o manipulador do dispositivo é encontrado

A ligação é feita no `open`, não a cada `ioctl`:

```text
openat("/dev/zigcalc")
  └─ do_dentry_open            f->f_op = fops_get(inode->i_fop)
       │                       (def_chr_fops, posto por init_special_inode)
       └─ chrdev_open          kobj_lookup(cdev_map, inode->i_rdev)
            │                  → cdev do major 10 (misc)
            │                  replace_fops(filp, misc_fops)
            └─ misc_open       percorre misc_list comparando o minor
                               replace_fops(file, zigcalc_fops)

ioctl(fd, cmd, arg)
  └─ fdget(fd) → struct file → f_op->unlocked_ioctl  (= zigcalc_ioctl)
```

1. O nó `/dev/zigcalc` não contém código: seu inode guarda o tipo (caractere) e o
   par major/minor em `i_rdev`. `init_special_inode` associa a todo dispositivo
   de caractere a tabela genérica `def_chr_fops`.
2. `chrdev_open` usa o par major/minor para achar o `cdev` registrado e troca a
   tabela do arquivo.
3. O major 10 pertence ao subsistema *misc*, que faz uma segunda busca, pelo
   minor, e instala a tabela do nosso módulo.
4. Depois disso, o `ioctl` só precisa seguir `file->f_op`.

A troca com `fops_get` incrementa o uso do módulo dono da tabela, o que garante
que o código continue carregado enquanto o descritor existir.

**Decisão de projeto:** usamos `misc_register` em vez de `alloc_chrdev_region` +
`cdev_add` + `class_create` + `device_create`. Ele reserva um minor dinâmico e
chama `device_create_with_groups`, o que faz o `devtmpfs` criar o nó em `/dev`
automaticamente, com menos caminhos de erro a desfazer.

## 5. Transferência entre espaço de usuário e de kernel

`copy_from_user` e `copy_to_user` devolvem **quantos bytes não foram copiados**
(zero é sucesso), e cabe ao driver traduzir isso em `-EFAULT`.

| Função | Responsabilidade |
|---|---|
| `copy_from_user` / `copy_to_user` | conferem, com `check_copy_size`, se o tamanho cabe no objeto do kernel |
| `_inline_copy_from_user` | `might_fault`; limita o endereço à faixa de usuário (`mask_user_address` ou `access_ok` + `barrier_nospec`); zera o que não foi copiado, para não expor lixo da pilha |
| `_inline_copy_to_user` | `might_fault`, `access_ok` e a cópia |
| `copy_user_generic` | `stac` / cópia / `clac`: libera o SMAP apenas durante a cópia |
| `_ASM_EXTABLE_UA` + `fixup_exception` | se a instrução de cópia falhar, o tratador de falta desvia para o endereço de correção em vez de causar um *oops* |

Um ponteiro de usuário não pode ser desreferenciado diretamente porque:

- pode apontar para memória do kernel, transformando o driver em primitiva de
  leitura/escrita arbitrária;
- pode não estar mapeado ou estar em *swap*; fora de uma instrução com entrada na
  tabela de exceções, a falta seria um *oops*;
- outra thread pode alterar o conteúdo entre a validação e o uso (TOCTOU), por
  isso o driver copia uma única vez e só trabalha com a cópia;
- em CPUs com SMAP, o acesso direto já gera uma exceção.

## 6. Caminho completo de uma operação

```text
cliente: syscall (rax = 16)
 → entry_SYSCALL_64      swapgs, troca de CR3 e de pilha, monta pt_regs
 → do_syscall_64 → do_syscall_x64 → x64_sys_call → __x64_sys_ioctl
 → do_vfs_ioctl          comando não genérico: -ENOIOCTLCMD
 → vfs_ioctl             f_op->unlocked_ioctl
 → zigcalc_ioctl (C)     copy_from_user
 → zig_executar (Zig)    a operação
 → zigcalc_ioctl (C)     copy_to_user
 → retorno               valor em rax; a libc/cliente traduz -errno
```

A função Zig não aparece como syscall: é uma chamada de função comum dentro do
kernel, feita depois que a transição de privilégio já ocorreu.
