//! Cliente de /dev/zigcalc.
//!
//! Só interpreta os argumentos, conversa com o dispositivo e apresenta a
//! resposta. Nenhuma operação matemática é feita aqui: quem calcula é o módulo
//! do kernel.

const std = @import("std");
const abi = @import("abi");
const linux = std.os.linux;

const dispositivo = "/dev/zigcalc";

/// Códigos de saída do processo.
const saida_erro = 1;
const saida_uso = 2;

const uso =
    \\Uso: zigcalc <soma|sub|mult|div> <a> <b>
    \\Operandos: inteiros com sinal de 32 bits.
    \\
;

const operacoes = std.StaticStringMap(u32).initComptime(.{
    .{ "soma", abi.cmd_soma },
    .{ "sub", abi.cmd_sub },
    .{ "mult", abi.cmd_mult },
    .{ "div", abi.cmd_div },
});

pub fn main(init: std.process.Init.Minimal) u8 {
    var args = init.args.iterate();
    _ = args.skip(); // nome do programa

    const nome = args.next() orelse return erroDeUso("", .{});
    const texto_a = args.next() orelse return erroDeUso("", .{});
    const texto_b = args.next() orelse return erroDeUso("", .{});
    if (args.next() != null) return erroDeUso("", .{});

    const cmd = operacoes.get(nome) orelse
        return erroDeUso("Erro: operação desconhecida: {s}\n", .{nome});
    const a = std.fmt.parseInt(i32, texto_a, 10) catch
        return erroDeUso("Erro: operando inválido: {s}\n", .{texto_a});
    const b = std.fmt.parseInt(i32, texto_b, 10) catch
        return erroDeUso("Erro: operando inválido: {s}\n", .{texto_b});

    return executar(cmd, a, b);
}

fn executar(cmd: u32, a: i32, b: i32) u8 {
    const aberto = linux.openat(linux.AT.FDCWD, dispositivo, .{ .ACCMODE = .RDWR, .CLOEXEC = true }, 0);
    switch (linux.errno(aberto)) {
        .SUCCESS => {},
        .NOENT, .NXIO, .NODEV => return falhar("Erro: {s} não existe; o módulo está carregado?\n", .{dispositivo}),
        .ACCES, .PERM => return falhar("Erro: sem permissão para abrir {s}\n", .{dispositivo}),
        else => |e| return falhar("Erro: não foi possível abrir {s} (errno {d})\n", .{ dispositivo, @intFromEnum(e) }),
    }
    const fd: linux.fd_t = @intCast(aberto);
    defer _ = linux.close(fd);

    var req: abi.Requisicao = .{ .a = a, .b = b, .resultado = 0 };
    return switch (linux.errno(linux.ioctl(fd, cmd, @intFromPtr(&req)))) {
        .SUCCESS => {
            imprimir(linux.STDOUT_FILENO, "Resultado: {d}\n", .{req.resultado});
            return 0;
        },
        .DOM => falhar("Erro: divisão por zero\n", .{}),
        .RANGE => falhar("Erro: transbordamento aritmético\n", .{}),
        .NOTTY => falhar("Erro: comando não reconhecido pelo dispositivo\n", .{}),
        .FAULT => falhar("Erro: endereço de memória inválido\n", .{}),
        else => |e| falhar("Erro: falha no ioctl (errno {d})\n", .{@intFromEnum(e)}),
    };
}

fn falhar(comptime formato: []const u8, argumentos: anytype) u8 {
    imprimir(linux.STDERR_FILENO, formato, argumentos);
    return saida_erro;
}

fn erroDeUso(comptime formato: []const u8, argumentos: anytype) u8 {
    imprimir(linux.STDERR_FILENO, formato ++ uso, argumentos);
    return saida_uso;
}

fn imprimir(fd: linux.fd_t, comptime formato: []const u8, argumentos: anytype) void {
    var buffer: [512]u8 = undefined;
    // Só argumentos muito longos, ecoados numa mensagem de erro, não cabem.
    const texto = std.fmt.bufPrint(&buffer, formato, argumentos) catch
        "Erro: argumento inválido\n";
    _ = linux.write(fd, texto.ptr, texto.len);
}
