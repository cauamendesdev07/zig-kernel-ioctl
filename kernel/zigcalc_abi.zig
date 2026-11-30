//! Interface binária de /dev/zigcalc, usada pelo módulo e pelo cliente.
//!
//! É o espelho, em Zig, de zigcalc_ioctl.h. Os dois arquivos fixam por asserção
//! o tamanho, os deslocamentos e os números dos comandos: se um deles mudar sem
//! o outro, a compilação falha.

/// Equivalente a `struct zigcalc_requisicao`.
pub const Requisicao = extern struct {
    a: i32,
    b: i32,
    resultado: i32,
};

pub const magic: u8 = 'Z';

/// Equivalente ao _IOWR() de include/uapi/asm-generic/ioctl.h.
fn iowr(comptime tipo: u8, comptime nr: u8, comptime T: type) u32 {
    const escrita: u32 = 1;
    const leitura: u32 = 2;
    return ((leitura | escrita) << 30) |
        (@as(u32, @sizeOf(T)) << 16) |
        (@as(u32, tipo) << 8) |
        @as(u32, nr);
}

pub const cmd_soma = iowr(magic, 1, Requisicao);
pub const cmd_sub = iowr(magic, 2, Requisicao);
pub const cmd_mult = iowr(magic, 3, Requisicao);
pub const cmd_div = iowr(magic, 4, Requisicao);

/// Valores de errno previstos no contrato da interface.
pub const EFAULT: c_int = 14;
pub const ENOTTY: c_int = 25;
pub const EDOM: c_int = 33;
pub const ERANGE: c_int = 34;

comptime {
    const assert = @import("std").debug.assert;
    assert(@sizeOf(Requisicao) == 12);
    assert(@offsetOf(Requisicao, "a") == 0);
    assert(@offsetOf(Requisicao, "b") == 4);
    assert(@offsetOf(Requisicao, "resultado") == 8);
    assert(cmd_soma == 0xC00C5A01);
    assert(cmd_sub == 0xC00C5A02);
    assert(cmd_mult == 0xC00C5A03);
    assert(cmd_div == 0xC00C5A04);
}
