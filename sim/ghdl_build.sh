#!/bin/sh
# GHDL build of the whole design + testbenches (run from the project root).
#   sh sim/ghdl_build.sh [top ...]     default: tb_atari_boot
set -e
# GHDL: in PATH, or set GHDL_HOME to its installation directory
[ -n "$GHDL_HOME" ] && export PATH="$GHDL_HOME/bin:$PATH"
W=${GHDL_W:-build/ghdl}
F="--std=08 -fsynopsys -frelaxed -Wno-shared --workdir=$W/work -P$W/unisim"
mkdir -p $W/work $W/unisim
if [ ! -f $W/unisim/unisim-obj08.cf ] || [ sim/unisim_stub/unisim_stub.vhd -nt $W/unisim/unisim-obj08.cf ]; then
  rm -f $W/unisim/*.cf
  ghdl -a --std=08 -fsynopsys -frelaxed --workdir=$W/unisim --work=unisim sim/unisim_stub/unisim_stub.vhd
fi
rm -f $W/work/work-obj08.cf
ghdl -i $F rtl/platform/*.vhd rtl/osd/*.vhd rtl/top/*.vhd rtl/sioemu/*.vhd* \
  rtl/components/*.vhd* rtl/a8core/*.vhd* rtl/a8core/pokeymax/*.vhd* rtl/a8core/pokeymax/*/*.vhd* sim/*.vhd
for t in ${@:-tb_atari_boot}; do
  ghdl -m $F $t
done
