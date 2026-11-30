//! Lógica da calculadora executada em espaço de kernel.
//!
//! Este arquivo não usa libc, alocação, E/S nem ponto flutuante, e não guarda
//! estado global: chamadas simultâneas não interferem entre si. O código não
//! depende de o compilador inserir verificações de segurança, porque no kernel
//! não há para onde um `panic` do Zig possa desviar; todos os erros possíveis
//! são tratados explicitamente.
//!
//! Convenção de retorno das funções exportadas: 0 em caso de sucesso ou um
//! -errno, como no restante do kernel. O resultado só é escrito em caso de
//! sucesso.

const std = @import("std");
pub const abi = @import("zigcalc_abi.zig");

/// Evita arrastar o tratador de panic padrão para dentro do módulo.
pub const panic = std.debug.no_panic;

pub const Erro = error{ DivisaoPorZero, Transbordamento };

pub const Operacao = enum {
    soma,
    subtracao,
    multiplicacao,
    divisao,

    /// Identifica a operação pedida; null se o comando não for nosso.
    pub fn deComando(cmd: u32) ?Operacao {
        return switch (cmd) {
            abi.cmd_soma => .soma,
            abi.cmd_sub => .subtracao,
            abi.cmd_mult => .multiplicacao,
            abi.cmd_div => .divisao,
            else => null,
        };
    }
};

// As instruções "com overflow" devolvem o valor truncado e um bit indicador, e
// têm comportamento definido em qualquer modo de compilação.

pub fn somar(a: i32, b: i32) Erro!i32 {
    const valor, const transbordou = @addWithOverflow(a, b);
    if (transbordou != 0) return error.Transbordamento;
    return valor;
}

pub fn subtrair(a: i32, b: i32) Erro!i32 {
    const valor, const transbordou = @subWithOverflow(a, b);
    if (transbordou != 0) return error.Transbordamento;
    return valor;
}

pub fn multiplicar(a: i32, b: i32) Erro!i32 {
    const valor, const transbordou = @mulWithOverflow(a, b);
    if (transbordou != 0) return error.Transbordamento;
    return valor;
}

/// Quociente inteiro, truncado em direção a zero.
///
/// Em x86, `idiv` gera a exceção #DE nos dois casos tratados aqui; dentro do
/// kernel isso seria um oops.
pub fn dividir(a: i32, b: i32) Erro!i32 {
    if (b == 0) return error.DivisaoPorZero;
    if (a == std.math.minInt(i32) and b == -1) return error.Transbordamento;
    return @divTrunc(a, b);
}

fn paraErrno(erro: Erro) c_int {
    return switch (erro) {
        error.DivisaoPorZero => -abi.EDOM,
        error.Transbordamento => -abi.ERANGE,
    };
}

fn concluir(resposta: Erro!i32, destino: ?*i32) c_int {
    const saida = destino orelse return -abi.EFAULT;
    saida.* = resposta catch |erro| return paraErrno(erro);
    return 0;
}

// ---------------------------------------------------------------------------
// ABI C: pontos de entrada usados por zigcalc_glue.c
// ---------------------------------------------------------------------------

pub export fn zig_soma(a: i32, b: i32, resultado: ?*i32) c_int {
    return concluir(somar(a, b), resultado);
}

pub export fn zig_sub(a: i32, b: i32, resultado: ?*i32) c_int {
    return concluir(subtrair(a, b), resultado);
}

pub export fn zig_mult(a: i32, b: i32, resultado: ?*i32) c_int {
    return concluir(multiplicar(a, b), resultado);
}

pub export fn zig_div(a: i32, b: i32, resultado: ?*i32) c_int {
    return concluir(dividir(a, b), resultado);
}

/// Diz se `cmd` é um comando desta interface (0) ou não (-ENOTTY). Permite que
/// a camada C recuse o comando antes de tocar na memória do usuário.
pub export fn zig_validar_comando(cmd: c_uint) c_int {
    return if (Operacao.deComando(cmd) == null) -abi.ENOTTY else 0;
}

/// Executa a requisição já copiada para a memória do kernel.
pub export fn zig_executar(cmd: c_uint, requisicao: ?*abi.Requisicao) c_int {
    const op = Operacao.deComando(cmd) orelse return -abi.ENOTTY;
    const req = requisicao orelse return -abi.EFAULT;
    return switch (op) {
        .soma => zig_soma(req.a, req.b, &req.resultado),
        .subtracao => zig_sub(req.a, req.b, &req.resultado),
        .multiplicacao => zig_mult(req.a, req.b, &req.resultado),
        .divisao => zig_div(req.a, req.b, &req.resultado),
    };
}
