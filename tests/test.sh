cd "$(dirname "$0")/.." || exit 1

MODULO=build/zigcalc.ko
CLIENTE=build/zigcalc
INVALIDO=build/ioctl_invalido
if [ "$(id -u)" -eq 0 ]; then ROOT=""; else ROOT=doas; fi

passou=0
falhou=0
ok()    { passou=$((passou + 1)); echo "PASSOU  $1"; }
falha() { falhou=$((falhou + 1)); echo "FALHOU  $1"; }

espera() {
    desc=$1; esperado=$2; shift 2
    obtido=$("$@" 2>&1)
    if [ "$obtido" = "$esperado" ]; then ok "$desc"; else falha "$desc (obtido: $obtido)"; fi
}

for f in "$MODULO" "$CLIENTE"; do
    [ -f "$f" ] || { echo "$f não encontrado: rode make antes" >&2; exit 1; }
done

echo "== Preparação"
zig build-exe -O ReleaseSafe -fstrip -femit-bin="$INVALIDO" \
    --dep abi -Mroot=tests/ioctl_invalido.zig -Mabi=kernel/zigcalc_abi.zig || exit 1
if lsmod | grep -q '^zigcalc '; then $ROOT rmmod zigcalc; fi
echo "zigcalc-test: inicio" | $ROOT tee /dev/kmsg > /dev/null

echo "== Carregamento"
if $ROOT insmod "$MODULO"; then ok "carregamento do módulo"; else falha "carregamento do módulo"; exit 1; fi
if lsmod | grep -q '^zigcalc '; then ok "consulta com lsmod"; else falha "consulta com lsmod"; fi
modinfo "$MODULO"
sleep 1
ls -l /dev/zigcalc
if [ -c /dev/zigcalc ]; then ok "/dev/zigcalc disponível"; else falha "/dev/zigcalc disponível"; fi

echo "== Operações"
espera "soma"          "Resultado: 30" "$CLIENTE" soma 10 20
espera "subtração"     "Resultado: 35" "$CLIENTE" sub 50 15
espera "multiplicação" "Resultado: 56" "$CLIENTE" mult 7 8
espera "divisão"       "Resultado: 25" "$CLIENTE" div 100 4

echo "== Erros"
espera "divisão por zero"       "Erro: divisão por zero"           "$CLIENTE" div 10 0
espera "comando desconhecido"   "ENOTTY"                           "$INVALIDO"
espera "transbordamento (soma)" "Erro: transbordamento aritmético" "$CLIENTE" soma 2147483647 1
espera "transbordamento (sub)"  "Erro: transbordamento aritmético" "$CLIENTE" sub -2147483648 1
espera "transbordamento (mult)" "Erro: transbordamento aritmético" "$CLIENTE" mult 65536 65536
espera "transbordamento (div)"  "Erro: transbordamento aritmético" "$CLIENTE" div -2147483648 -1

echo "== Execução simultânea (100 clientes)"
erros=$(mktemp)
i=1
while [ "$i" -le 100 ]; do
    (
        r=$("$CLIENTE" soma "$i" "$i" 2>&1)
        [ "$r" = "Resultado: $((i * 2))" ] || echo "$i: $r" >> "$erros"
    ) &
    i=$((i + 1))
done
wait
if [ -s "$erros" ]; then falha "execução simultânea de clientes"; cat "$erros"; else ok "execução simultânea de clientes"; fi
rm -f "$erros"

echo "== Descarregamento"
$ROOT rmmod zigcalc
sleep 1
if ! lsmod | grep -q '^zigcalc ' && [ ! -e /dev/zigcalc ]; then
    ok "descarregamento do módulo"
else
    falha "descarregamento do módulo"
fi

echo "== Mensagens do kernel"
log=$($ROOT dmesg | sed -n '/zigcalc-test: inicio/,$p')
echo "$log"
if echo "$log" | grep -qE 'Oops|BUG|WARNING|Call Trace'; then falha "dmesg sem falhas"; else ok "dmesg sem falhas"; fi

echo
echo "Total: $passou passaram, $falhou falharam"
[ "$falhou" -eq 0 ]
