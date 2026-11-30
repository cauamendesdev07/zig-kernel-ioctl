const std = @import("std");
const abi = @import("abi");
const linux = std.os.linux;

const comando_invalido: u32 = abi.cmd_div + 1;

pub fn main(init: std.process.Init.Minimal) u8 {
    _ = init;
    const flags: linux.O = .{ .ACCMODE = .RDWR, .CLOEXEC = true };
    const aberto = linux.openat(linux.AT.FDCWD, "/dev/zigcalc", flags, 0);
    if (linux.errno(aberto) != .SUCCESS) {
        escrever("Erro: não foi possível abrir /dev/zigcalc\n");
        return 1;
    }
    const fd: linux.fd_t = @intCast(aberto);
    defer _ = linux.close(fd);

    var req: abi.Requisicao = .{ .a = 1, .b = 2, .resultado = 0 };
    const erro = linux.errno(linux.ioctl(fd, comando_invalido, @intFromPtr(&req)));
    if (erro == .NOTTY) {
        escrever("ENOTTY\n");
        return 0;
    }
    if (erro == .SUCCESS) {
        escrever("Erro: o comando inválido foi aceito\n");
    } else {
        escrever("Erro: errno diferente de ENOTTY\n");
    }
    return 1;
}

fn escrever(texto: []const u8) void {
    _ = linux.write(linux.STDOUT_FILENO, texto.ptr, texto.len);
}
