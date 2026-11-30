//! Testes das funções Zig fora do kernel (Etapa 2): `make test-zig`.

const std = @import("std");
const zc = @import("zigcalc");
const abi = zc.abi;

const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

const min = std.math.minInt(i32);
const max = std.math.maxInt(i32);

test "soma" {
    try expectEqual(30, try zc.somar(10, 20));
    try expectEqual(-30, try zc.somar(-10, -20));
    try expectEqual(-1, try zc.somar(min, max));
    try expectEqual(max, try zc.somar(max, 0));
    try expectError(error.Transbordamento, zc.somar(max, 1));
    try expectError(error.Transbordamento, zc.somar(min, -1));
}

test "subtração" {
    try expectEqual(35, try zc.subtrair(50, 15));
    try expectEqual(-5, try zc.subtrair(5, 10));
    try expectEqual(min, try zc.subtrair(min, 0));
    try expectError(error.Transbordamento, zc.subtrair(min, 1));
    try expectError(error.Transbordamento, zc.subtrair(max, -1));
    try expectError(error.Transbordamento, zc.subtrair(0, min));
}

test "multiplicação" {
    try expectEqual(56, try zc.multiplicar(7, 8));
    try expectEqual(-56, try zc.multiplicar(-7, 8));
    try expectEqual(0, try zc.multiplicar(min, 0));
    try expectEqual(2147441940, try zc.multiplicar(46341, 46340));
    try expectError(error.Transbordamento, zc.multiplicar(46341, 46341));
    try expectError(error.Transbordamento, zc.multiplicar(min, -1));
}

test "divisão" {
    try expectEqual(25, try zc.dividir(100, 4));
    try expectEqual(3, try zc.dividir(7, 2));
    try expectEqual(-3, try zc.dividir(-7, 2));
    try expectEqual(min, try zc.dividir(min, 1));
    try expectError(error.DivisaoPorZero, zc.dividir(10, 0));
    try expectError(error.DivisaoPorZero, zc.dividir(0, 0));
    try expectError(error.DivisaoPorZero, zc.dividir(min, 0));
    try expectError(error.Transbordamento, zc.dividir(min, -1));
}

test "valores de fronteira conferem com a aritmética de 64 bits" {
    const valores = [_]i32{ min, min + 1, -46341, -2, -1, 0, 1, 2, 46340, 46341, max - 1, max };
    for (valores) |a| {
        for (valores) |b| {
            const x: i64 = a;
            const y: i64 = b;
            try conferir(x + y, zc.somar(a, b));
            try conferir(x - y, zc.subtrair(a, b));
            try conferir(x * y, zc.multiplicar(a, b));
            if (b != 0) try conferir(@divTrunc(x, y), zc.dividir(a, b));
        }
    }
}

fn conferir(exato: i64, obtido: zc.Erro!i32) !void {
    if (std.math.cast(i32, exato)) |cabe| {
        try expectEqual(cabe, try obtido);
    } else {
        try expectError(error.Transbordamento, obtido);
    }
}

test "ABI C: códigos de erro, e resultado intacto em caso de falha" {
    var r: i32 = 1234;
    try expectEqual(-abi.EDOM, zc.zig_div(10, 0, &r));
    try expectEqual(-abi.ERANGE, zc.zig_soma(max, 1, &r));
    try expectEqual(1234, r);
    try expectEqual(0, zc.zig_soma(10, 20, &r));
    try expectEqual(30, r);
    try expectEqual(-abi.EFAULT, zc.zig_soma(1, 2, null));
}

test "identificação e execução dos comandos" {
    const casos = [_]struct { u32, i32, i32, i32 }{
        .{ abi.cmd_soma, 10, 20, 30 },
        .{ abi.cmd_sub, 50, 15, 35 },
        .{ abi.cmd_mult, 7, 8, 56 },
        .{ abi.cmd_div, 100, 4, 25 },
    };
    for (casos) |caso| {
        const cmd, const a, const b, const esperado = caso;
        var req: abi.Requisicao = .{ .a = a, .b = b, .resultado = 0 };
        try expectEqual(0, zc.zig_validar_comando(cmd));
        try expectEqual(0, zc.zig_executar(cmd, &req));
        try expectEqual(esperado, req.resultado);
        // Os operandos não são alterados.
        try expectEqual(a, req.a);
        try expectEqual(b, req.b);
    }
}

test "comandos desconhecidos são recusados" {
    var req: abi.Requisicao = .{ .a = 1, .b = 2, .resultado = 77 };
    // Zero; sequência 0 e 5; tamanho, tipo e direção diferentes dos nossos.
    for ([_]u32{ 0, 0xC00C5A00, 0xC00C5A05, 0xC0085A01, 0xC00C5B01, 0x400C5A01, 0xFFFFFFFF }) |cmd| {
        try expectEqual(-abi.ENOTTY, zc.zig_validar_comando(cmd));
        try expectEqual(-abi.ENOTTY, zc.zig_executar(cmd, &req));
    }
    try expectEqual(77, req.resultado);
    try expectEqual(-abi.EFAULT, zc.zig_executar(abi.cmd_soma, null));
}
